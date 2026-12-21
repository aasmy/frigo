import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/core/services/ai/receipt_layout.dart';
import 'package:pantry_ai/core/services/ai/receipt_line_model.dart';
import 'package:pantry_ai/core/services/ai/receipt_parser.dart';

void main() {
  // Four artificial trees. Every split asks if there is a printed price.
  const fixture =
      'ASIEgP4KAAoACgAKAJycnJycnJycZGRkZGRkZGQKAAoACgAKAJycnJycnJycZGRkZGRkZGQKAAoACgAKAJycnJycnJycZGRkZGRkZGQKAAoACgAKAJycnJycnJycZGRkZGRkZGSHEPXg';
  final model = ReceiptLineModel.decode(fixture)!;

  test('row layout and signed leaves agree on a single printed amount', () {
    final layout = ReceiptLayout(['WELCOME', 'CARROTS 2.19', 'TOTAL']);
    expect(layout.features(1), hasLength(ReceiptLayout.width));
    expect(model.reviewCutoff, -384);
    expect(model.score(layout, 0), -400);
    expect(model.score(layout, 1), 400);
    expect(model.score(layout, 2), -400);
    expect(
      ReceiptLayout(['ORANGES 8.00']).features(0),
      ReceiptLayout(['BANANAS 1.25']).features(0),
    );
  });

  test('missing, damaged and incompatible payloads use ordinary parsing', () {
    final damaged = base64Decode(fixture);
    damaged[9] ^= 1;
    for (final invalid in [
      '',
      '%%',
      'AAAA',
      'A' * 3201,
      base64Encode(damaged),
    ]) {
      expect(ReceiptLineModel.decode(invalid), isNull);
    }
  });

  test('recovery stops at a real total and ignores multiple price columns', () {
    const raw =
        'FOOD MARKET\nQTY ITEM TOTAL\nBANANAS 1.25\nMILK 2.00 4.00\n'
        'CARROTS 3.50\nTOTAL 8.75\nAPPLES 3.00';
    final parser = ReceiptParser();
    expect(parser.parse(raw).items, isEmpty);
    final rows = parser.parse(raw, model: model).items;
    expect(rows.map((i) => i.price), [1.25, 3.50]);
    expect(rows.every((i) => !i.quantityKnown), isTrue);
    expect(
      parser.parse('ITEM TOTAL 2.00\nBANANAS 1.25', model: model).items,
      isEmpty,
    );
    expect(
      parser
          .parse('ITEM TOTAL\nSubtota I 2.00\nBANANAS 1.25', model: model)
          .items,
      isEmpty,
    );
  });

  test(
    'ambiguous lines remain editable and a continuation protects its item',
    () {
      const raw =
          'FOOD MARKET\nMILK 3.25\nZXQ UNKNOWN\nZXQ HARVEST\n'
          '0.450 kg @ 2.00/kg 0.90\nBANANAS\nTOTAL';
      final parser = ReceiptParser();
      final baseline = parser.parse(raw).items;
      final items = parser.parse(raw, model: model).items;
      expect(items.map((i) => i.rawName), baseline.map((i) => i.rawName));
      expect(items.map((i) => i.included), [true, false, true, true]);
      expect(items[1].copyWith(included: true).included, isTrue);
      expect(items[2].price, .90);
      expect(items[2].quantityKnown, isTrue);
      expect(items.last.quantityKnown, isFalse);
    },
  );

  test('mixed script and excessive row count bypass experimental scoring', () {
    for (final prefix in ['متجر', List.filled(515, 'HEADER').join('\n')]) {
      final read = ReceiptParser().parse(
        '$prefix\nITEM TOTAL\nMILK 2.15',
        model: model,
      );
      expect(read.items.any((i) => i.price == 2.15), isFalse);
    }
  });
}
