import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/config/app_config.dart';
import '../../../core/providers/service_providers.dart';
import '../../../core/services/camera_access.dart';
import '../../../core/services/local_store.dart';

enum ScanSource { camera, gallery, demo }

typedef ReceiptPicker = Future<String?> Function(ScanSource source);
typedef RecoveredReceipt = ({ScanSource source, String path});

final receiptPickerProvider = Provider<ReceiptPicker>((ref) {
  final recovery = ref.watch(receiptRecoveryProvider);
  return (source) {
    Future<String?> pick() async {
      if (source == ScanSource.camera) await requireCamera();
      final image = await ImagePicker().pickImage(
        source: source == ScanSource.camera
            ? ImageSource.camera
            : ImageSource.gallery,
        maxWidth: AppConfig.receiptMaxDimension.toDouble(),
        maxHeight: AppConfig.receiptMaxDimension.toDouble(),
        imageQuality: AppConfig.receiptJpegQuality,
        requestFullMetadata: false,
      );
      return image?.path;
    }

    return recovery == null ? pick() : recovery.pick(source, pick);
  };
});

final receiptRecoveryProvider = Provider<ReceiptRecovery?>((ref) {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
  return ReceiptRecovery(ref.watch(localStoreProvider), () async {
    final result = await ImagePicker().retrieveLostData();
    final files = result.files;
    return files != null && files.length == 1 ? files.single.path : null;
  });
});

/// The system picker also serves barcodes. Mark only receipt requests, and
/// store no image data or file paths while another activity is in front.
class ReceiptRecovery {
  ReceiptRecovery(this.store, this.retrieve);
  final LocalStore store;
  final Future<String?> Function() retrieve;
  bool get pending => store.pendingReceipt != null;

  Future<void> _mark(String? source) async {
    try {
      await store.setPendingReceipt(source);
    } catch (_) {
      // Recovery is optional. Keep the picker usable if storage is full.
    }
  }

  Future<String?> pick(
    ScanSource source,
    Future<String?> Function() open,
  ) async {
    await _mark(source.name);
    try {
      return await open();
    } finally {
      await _mark(null);
    }
  }

  Future<RecoveredReceipt?> take() async {
    try {
      final source = store.pendingReceipt;
      if (source == null) return null;
      await store.setPendingReceipt(null);
      if (source != 'camera' && source != 'gallery') return null;
      // The picker copies the result on a background thread after resume.
      final path = await _waitForPhoto().timeout(const Duration(seconds: 10));
      if (path == null || path.isEmpty) return null;
      return (source: ScanSource.values.byName(source), path: path);
    } catch (_) {
      // A lost or cancelled intent must not prevent a normal launch.
      return null;
    }
  }

  Future<String?> _waitForPhoto() async {
    for (final delay in [100, 250, 500, 1000]) {
      final path = await retrieve();
      if (path != null) return path;
      await Future<void>.delayed(Duration(milliseconds: delay));
    }
    return retrieve();
  }
}
