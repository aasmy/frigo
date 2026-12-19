import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/core/services/ai/receipt_parser.dart';
import 'package:pantry_ai/core/services/ocr/receipt_rows.dart';

ReceiptLine line(String text, double x, double y, [double slope = 0]) => (
  text: text,
  box: Rect.fromCenter(center: Offset(x, y + x * slope), width: 80, height: 20),
  slope: slope,
);

void main() {
  test(
    'separate price column aligns with each product before the subtotal',
    () {
      final aligned = receiptRows([
        line('GREEN MARKET', 250, 10),
        line('ORGANIC MILK 1L', 70, 100),
        line('EGGS 12 CT', 70, 140),
        line('CHICKEN BREAST 500G', 70, 180),
        line('CARROTS 1KG', 70, 220),
        line('OLIVE OIL 500ML', 70, 260),
        line('CANNED TUNA', 70, 300),
        line('BROWN RICE 2KG', 70, 340),
        line('SUBTOTAL', 70, 400),
        line('4.90', 520, 98),
        line('3.10', 520, 146),
        line('7.50', 520, 177),
        line('2.00', 520, 220),
        line('9.95', 520, 264),
        line('1.50', 520, 300),
        line('6.00', 520, 339),
        line('34.95', 520, 400),
      ]);
      final read = ReceiptParser().parse(aligned!);
      expect(read.items.map((i) => i.price), [4.9, 3.1, 7.5, 2, 9.95, 1.5, 6]);
    },
  );

  test('tilt and a missing price do not shift the following row', () {
    for (final tilt in [.1, -.1]) {
      expect(
        receiptRows([
          line('BREAD', 50, 100, tilt),
          line('EGGS', 50, 130, tilt),
          line('MILK', 50, 160, tilt),
          line('3.00', 450, 160, tilt),
          line('1.00', 450, 100, tilt),
        ]),
        'BREAD 1.00\nEGGS\nMILK 3.00',
      );
    }
  });

  test('empty geometry keeps the original reading order available', () {
    expect(
      receiptRows([
        line('milk', 45, 20),
        (text: 'eggs', box: Rect.zero, slope: 0.0),
      ]),
      isNull,
    );
  });
}
