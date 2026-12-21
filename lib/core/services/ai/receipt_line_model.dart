import 'dart:convert';
import 'dart:typed_data';

import 'receipt_layout.dart';

/// Optional offline review aid. The payload contains only feature indices,
/// thresholds and signed integer leaves. A missing or invalid payload leaves
/// the ordinary parser in charge.
class ReceiptLineModel {
  ReceiptLineModel._(this._data, this.reviewCutoff);

  static final bundled = decode(
    const String.fromEnvironment('FRIGO_RECEIPT_ROWS'),
  );

  static const _depth = 4;
  static const _treeSize = 2 * _depth + (1 << _depth);
  static const _header = 5;
  final ByteData _data;
  final int reviewCutoff;

  static ReceiptLineModel? decode(String encoded) {
    if (encoded.isEmpty || encoded.length > 3200) return null;
    final Uint8List bytes;
    try {
      bytes = base64Decode(encoded);
    } on FormatException {
      return null;
    }
    if (bytes.length < _header + 4 ||
        bytes[0] != 1 ||
        bytes[1] != ReceiptLayout.width ||
        bytes[2] == 0 ||
        bytes[2] > 96 ||
        bytes.length != _header + bytes[2] * _treeSize + 4) {
      return null;
    }
    final data = ByteData.sublistView(bytes);
    final cutoff = data.getInt16(3, Endian.little);
    if (cutoff >= 0) return null;
    final end = bytes.length - 4;
    var crc = 0xffffffff;
    for (var i = 0; i < end; i++) {
      crc ^= bytes[i];
      for (var bit = 0; bit < 8; bit++) {
        crc = (crc >>> 1) ^ (crc.isOdd ? 0xedb88320 : 0);
      }
    }
    if ((crc ^ 0xffffffff).toUnsigned(32) !=
        data.getUint32(end, Endian.little)) {
      return null;
    }
    for (var start = _header; start < end; start += _treeSize) {
      for (var k = start; k < start + 2 * _depth; k += 2) {
        if (bytes[k] >= ReceiptLayout.width || bytes[k + 1] > 126) return null;
      }
    }
    return ReceiptLineModel._(data, cutoff);
  }

  /// Fixed-point evidence for an item row. This is not a calibrated probability.
  int score(ReceiptLayout layout, int index) {
    final x = layout.features(index);
    var total = 0;
    for (
      var start = _header;
      start < _data.lengthInBytes - 4;
      start += _treeSize
    ) {
      var leaf = 0;
      for (var k = start; k < start + 2 * _depth; k += 2) {
        final right = x[_data.getUint8(k)] > _data.getUint8(k + 1);
        leaf = leaf * 2 + (right ? 1 : 0);
      }
      total += _data.getInt8(start + 2 * _depth + leaf);
    }
    return total;
  }
}
