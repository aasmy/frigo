import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/receipt.dart';
import '../../../core/models/receipt_item.dart';
import '../../../core/providers/service_providers.dart';
import '../../../core/repositories/inventory_repository.dart';
import '../../../core/repositories/entitlement_repository.dart';
import '../../../core/repositories/receipt_repository.dart';
import '../../../core/utils/haptics.dart';
import '../../../core/services/ai/ai_service.dart';
import '../../../core/services/ocr/ocr_service.dart';
import '../../../core/services/receipt_photos.dart';
import '../../../core/services/scan_metrics.dart';
import 'receipt_picker.dart';

export 'receipt_picker.dart';

sealed class ScanState {
  const ScanState();
}

class ScanIdle extends ScanState {
  const ScanIdle();
}

enum ScanStep {
  opening(.15),
  reading(.4),
  finding(.7),
  saving(.9);

  const ScanStep(this.progress);
  final double progress;
}

class ScanProcessing extends ScanState {
  const ScanProcessing(this.step);
  final ScanStep step;
}

class ScanReview extends ScanState {
  const ScanReview({
    required this.draft,
    this.edited = false,
    required this.hosted,
    required this.fellBack,
  });
  final bool hosted;
  final bool fellBack;
  final Receipt draft;
  final bool edited;

  // Once discarded, corrections and hosted results cannot be recovered.
  bool get needsDiscardCheck => edited || hosted;

  ScanReview copyWith({Receipt? draft}) => ScanReview(
    draft: draft ?? this.draft,
    edited: true,
    hosted: hosted,
    fellBack: fellBack,
  );
}

/// On-device scanning remains available after the monthly limit.
class ScanQuotaExhausted extends ScanState {
  const ScanQuotaExhausted();
}

enum ScanIssue { camera, gallery, unreadable, noFood, photo, phoneOnly, failed }

class ScanError extends ScanState {
  const ScanError(this.issue, {this.canRetry = true, this.newPhoto});
  final ScanIssue issue;
  final bool canRetry;
  final ScanSource? newPhoto;
}

class ScanComplete extends ScanState {
  const ScanComplete({required this.review, required this.addedIds});
  final ScanReview review;
  final Set<String> addedIds;
  int get addedCount => addedIds.length;
  String get merchant => review.draft.merchant;
}

/// Drives Scan → Processing → Confirmation → Kitchen.
class ScanController extends Notifier<ScanState> {
  ScanSource? _source;
  String? _path;
  int _generation = 0;
  bool _localOnly = false;

  @override
  ScanState build() {
    ref.onDispose(() => _generation++);
    // A new month unlocks the picker without reopening the camera on resume.
    ref.listen(entitlementProvider.select((e) => e.periodStart), (_, _) {
      if (state is ScanQuotaExhausted) _clear();
    });
    return const ScanIdle();
  }

  void _report(ScanOutcome outcome, [ScanReview? review]) {
    final source = _source;
    if (source == null || source == ScanSource.demo) return;
    ref.read(scanReporterProvider)((
      camera: source == ScanSource.camera,
      outcome: outcome,
      reader: switch (review) {
        null => ScanReader.none,
        ScanReview(hosted: true) => ScanReader.hosted,
        ScanReview(fellBack: true) => ScanReader.fallback,
        _ => ScanReader.local,
      },
      edited: review?.edited ?? false,
    ));
  }

  Future<void> start(ScanSource source) {
    if (state is ScanProcessing) return Future.value();
    if (state is ScanReview || state is ScanComplete) reset();
    _source = source;
    _localOnly = source == ScanSource.demo;
    _path = null;
    return retry();
  }

  Future<void> readLocally() {
    _localOnly = true;
    return retry();
  }

  /// A restart must never initiate a hosted request or consume allowance.
  Future<void> resumePick(RecoveredReceipt pick) {
    if (state is! ScanIdle) return Future.value();
    _source = pick.source;
    _path = pick.path;
    return readLocally();
  }

  Future<void> retry() async {
    final source = _source;
    final current = state;
    if (source == null ||
        current is ScanProcessing ||
        (current is ScanReview && current.edited)) {
      return;
    }
    if (current is ScanReview) _report(ScanOutcome.retried, current);
    final demo = source == ScanSource.demo;
    final client = _localOnly ? null : ref.read(llmClientProvider);
    if (client != null && !ref.read(entitlementProvider).rolled().canAiScan) {
      _report(ScanOutcome.quota);
      state = const ScanQuotaExhausted();
      return;
    }

    final generation = ++_generation;
    // Retaking a blurry receipt is different from retrying a temporary
    // read error. Preserve local-only recovery mode in both cases.
    if (current is ScanError && current.newPhoto != null) _path = null;
    state = const ScanProcessing(ScanStep.opening);
    if (!demo && _path == null) {
      try {
        final picked = await ref.read(receiptPickerProvider)(source);
        if (generation != _generation) return;
        if (picked == null) {
          _report(ScanOutcome.cancelled);
          _clear();
          return;
        }
        _path = picked;
      } catch (_) {
        if (generation != _generation) return;
        _report(ScanOutcome.pickerError);
        state = ScanError(
          source == ScanSource.camera ? ScanIssue.camera : ScanIssue.gallery,
        );
        return;
      }
    }

    try {
      state = const ScanProcessing(ScanStep.reading);
      final ocr = await ref
          .read(ocrServiceProvider)
          .extractText(imagePath: _path);
      if (generation != _generation) return;
      if (!ocr.looksUsable && client?.supportsVision != true) {
        _report(ScanOutcome.unreadable);
        state = ScanError(ScanIssue.unreadable, newPhoto: demo ? null : source);
        return;
      }

      state = const ScanProcessing(ScanStep.finding);
      final ai = ref.read(client == null ? localAiProvider : aiServiceProvider);
      final read = await ai.parseReceipt(
        ocrText: ocr.rawText,
        alignedText: ocr.alignedText,
        imagePath: _path,
      );
      if (generation != _generation) return;
      if (read.hosted) {
        ref.read(entitlementProvider.notifier).consumeAiScan();
      }
      state = ScanReview(
        draft: read.receipt,
        hosted: read.hosted,
        fellBack: client != null && !read.hosted,
      );
    } on OcrException catch (e) {
      if (generation != _generation) return;
      _report(ScanOutcome.readError);
      state = ScanError(
        e.requiresPhone ? ScanIssue.phoneOnly : ScanIssue.photo,
        canRetry: !e.requiresPhone,
      );
    } on AiException catch (e) {
      if (generation == _generation) {
        _report(ScanOutcome.readError);
        state = ScanError(
          e is NoGroceriesException ? ScanIssue.noFood : ScanIssue.unreadable,
          canRetry: e.recoverable,
          newPhoto: !demo && (client == null || e is NoGroceriesException)
              ? source
              : null,
        );
      }
    } catch (_) {
      if (generation != _generation) return;
      _report(ScanOutcome.readError);
      state = const ScanError(ScanIssue.failed);
    }
  }

  void addItem(ReceiptItem item) {
    final s = state;
    if (s is! ScanReview || s.draft.items.any((row) => row.id == item.id)) {
      return;
    }
    state = s.copyWith(
      draft: s.draft.copyWith(items: [...s.draft.items, item]),
    );
  }

  void updateItem(ReceiptItem updated) {
    final s = state;
    if (s is! ScanReview) return;
    final items = s.draft.items
        .map((i) => i.id == updated.id ? updated : i)
        .toList();
    state = s.copyWith(draft: s.draft.copyWith(items: items));
  }

  void selectGroceries(bool selected) {
    final review = state;
    if (review is! ScanReview) return;
    final items = review.draft.items;
    if (!items.any((item) => item.isFood && item.included != selected)) return;
    state = review.copyWith(
      draft: review.draft.copyWith(
        items: [
          for (final item in items)
            if (item.isFood && item.included != selected)
              item.copyWith(included: selected)
            else
              item,
        ],
      ),
    );
  }

  void setPurchaseDate(DateTime date) {
    final s = state;
    if (s is! ScanReview || date.isAfter(DateTime.now())) return;
    state = s.copyWith(
      draft: s.draft.copyWith(
        purchaseDate: DateTime(date.year, date.month, date.day),
      ),
    );
  }

  void setMerchant(String value) {
    final s = state;
    if (s is! ScanReview) return;
    state = s.copyWith(draft: s.draft.copyWith(merchant: value));
  }

  Future<void> confirm() async {
    final s = state;
    if (s is! ScanReview) return;
    final draft = s.draft;
    if (!draft.items.any((row) => row.isFood && row.included)) return;

    state = const ScanProcessing(ScanStep.saving);

    final generation = _generation;
    final receipts = ref.read(receiptsProvider.notifier);
    final photos = ref.read(receiptPhotosProvider);
    final path = await photos.keep(draft.imagePath);
    if (generation != _generation) {
      await photos.remove(path);
      return;
    }
    final added = await ref
        .read(inventoryProvider.notifier)
        .addFromReceipt(draft);
    receipts.save(draft.copyWith(imagePath: path));
    if (generation != _generation) return;

    Haptics.success();
    state = ScanComplete(review: s, addedIds: added);
  }

  void undoImport() {
    final saved = state;
    if (saved is! ScanComplete) return;
    final draft = saved.review.draft;
    ref.read(inventoryProvider.notifier).undoImport(draft.id, saved.addedIds);
    ref.read(receiptsProvider.notifier).delete(draft.id);
    state = saved.review;
  }

  void reset() {
    final current = state;
    // Wait until the success screen closes so a correction counts only once.
    if (current is ScanComplete) _report(ScanOutcome.saved, current.review);
    if (current is ScanReview) _report(ScanOutcome.discarded, current);
    if (current is ScanProcessing) _report(ScanOutcome.interrupted);
    _clear();
  }

  void _clear() {
    _generation++;
    _source = null;
    _path = null;
    state = const ScanIdle();
  }
}

final scanControllerProvider = NotifierProvider<ScanController, ScanState>(
  ScanController.new,
);
