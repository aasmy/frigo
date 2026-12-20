import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mlkit_barcode_scanning/google_mlkit_barcode_scanning.dart';
import 'package:image_picker/image_picker.dart';

import 'camera_access.dart';

/// One canonical key for UPC-A and its zero-prefixed EAN-13 representation.
String? productCode(String? value) {
  if (value == null ||
      !RegExp(r'^(?:\d{8}|\d{12}|\d{13})$').hasMatch(value) ||
      value == '0' * value.length) {
    return null;
  }
  var sum = 0;
  for (var i = 0; i < value.length; i++) {
    sum += (value.codeUnitAt(value.length - 1 - i) - 48) * (i.isEven ? 1 : 3);
  }
  if (sum % 10 != 0) return null;
  return value.length == 12 ? '0$value' : value;
}

enum BarcodeProblem { unreadable, multiple }

String singleProductCode(Iterable<String?> values) {
  final codes = values.map(productCode).whereType<String>().toSet();
  if (codes.isEmpty) throw BarcodeProblem.unreadable;
  if (codes.length != 1) throw BarcodeProblem.multiple;
  return codes.single;
}

typedef BarcodeReader = Future<String?> Function();

final barcodeReaderProvider = Provider<BarcodeReader?>((ref) {
  if (kIsWeb ||
      (defaultTargetPlatform != TargetPlatform.android &&
          defaultTargetPlatform != TargetPlatform.iOS)) {
    return null;
  }
  return () async {
    await requireCamera();
    final photo = await ImagePicker().pickImage(
      source: ImageSource.camera,
      maxWidth: 1920,
      maxHeight: 1920,
      requestFullMetadata: false,
    );
    if (photo == null) return null;
    final scanner = BarcodeScanner(
      formats: const [
        BarcodeFormat.ean8,
        BarcodeFormat.ean13,
        BarcodeFormat.upca,
      ],
    );
    try {
      final matches = await scanner.processImage(
        InputImage.fromFilePath(photo.path),
      );
      return singleProductCode(matches.map((m) => m.rawValue));
    } finally {
      await scanner.close();
    }
  };
});
