import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/config/app_config.dart';
import '../../../core/models/receipt.dart';
import '../../../core/models/receipt_item.dart';
import '../../../core/providers/service_providers.dart';
import '../../../core/repositories/inventory_repository.dart';
import '../../../core/repositories/entitlement_repository.dart';
import '../../../core/repositories/receipt_repository.dart';
import '../../../core/utils/haptics.dart';
import '../../../core/services/ai/ai_service.dart';
import '../../../core/services/ocr/ocr_service.dart';
import '../../../core/services/scan_metrics.dart';

enum ScanSource { camera, gallery, demo }

typedef ReceiptPicker = Future<String?> Function(ScanSource source);

final receiptPickerProvider = Provider<ReceiptPicker>((ref) {
  final picker = ImagePicker();
  return (source) async {
    final image = await picker.pickImage(
      source: source == ScanSource.camera
          ? ImageSource.camera
          : ImageSource.gallery,
      maxWidth: AppConfig.receiptMaxDimension.toDouble(),
      maxHeight: AppConfig.receiptMaxDimension.toDouble(),
      imageQuality: AppConfig.receiptJpegQuality,
    );
    return image?.path;
  };
});

sealed class ScanState {
  const ScanState();
}

class ScanIdle extends ScanState {
  const ScanIdle();
}

class ScanProcessing extends ScanState {
  const ScanProcessing({required this.message, required this.progress});
  final String message;
  final double progress; // 0..1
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

class ScanError extends ScanState {
  const ScanError({required this.message, this.canRetry = true});
  final String message;
  final bool canRetry;
}

class ScanComplete extends ScanState {
  const ScanComplete({required this.addedCount, required this.merchant});
  final int addedCount;
  final String merchant;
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
    if (state is ScanReview) reset();
    _source = source;
    _localOnly = source == ScanSource.demo;
    _path = null;
    return retry();
  }

  Future<void> readLocally() {
    _localOnly = true;
    return retry();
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
    state = const ScanProcessing(message: 'Opening receipt…', progress: 0.15);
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
          message: source == ScanSource.camera
              ? "Couldn't open the camera. Check camera access or choose a photo."
              : "Couldn't open your photo library. Check photo access and try again.",
        );
        return;
      }
    }

    try {
      state = const ScanProcessing(message: 'Reading items…', progress: 0.4);
      final ocr = await ref
          .read(ocrServiceProvider)
          .extractText(imagePath: _path);
      if (generation != _generation) return;
      if (!ocr.looksUsable && client?.supportsVision != true) {
        _report(ScanOutcome.unreadable);
        state = const ScanError(
          message: "We couldn't read enough of this receipt.",
        );
        return;
      }

      state = const ScanProcessing(message: 'Finding food…', progress: 0.7);
      final ai = ref.read(client == null ? localAiProvider : aiServiceProvider);
      final read = await ai.parseReceipt(
        ocrText: ocr.rawText,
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
      state = ScanError(message: e.message);
    } on AiException catch (e) {
      if (generation == _generation) {
        _report(ScanOutcome.readError);
        state = ScanError(message: e.message, canRetry: e.recoverable);
      }
    } catch (_) {
      if (generation != _generation) return;
      _report(ScanOutcome.readError);
      state = const ScanError(
        message: "Couldn't read this receipt. Try a clearer photo.",
      );
    }
  }

  void updateItem(ReceiptItem updated) {
    final s = state;
    if (s is! ScanReview) return;
    final items = s.draft.items
        .map((i) => i.id == updated.id ? updated : i)
        .toList();
    state = s.copyWith(draft: s.draft.copyWith(items: items));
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

    state = const ScanProcessing(
      message: 'Adding to your kitchen…',
      progress: 0.9,
    );

    final generation = _generation;
    final receipts = ref.read(receiptsProvider.notifier);
    final added = await ref
        .read(inventoryProvider.notifier)
        .addFromReceipt(draft);
    receipts.save(draft);
    if (generation != _generation) return;

    _report(ScanOutcome.saved, s);
    Haptics.success();
    state = ScanComplete(addedCount: added, merchant: draft.merchant);
  }

  void reset() {
    final current = state;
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
