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

  test('savings and later departments preserve the basket across layouts', () {
    final parser = ReceiptParser();
    for (final header in ['', 'NORTH MARKET\nWELCOME\n']) {
      for (final saving in [
        '** TOTAL NON-COUPON SAVINGS 2.00 **',
        'SAVINGS TOTAL 2.00',
        'Total Discounts 2.00',
      ]) {
        for (final name in ['MILK', 'ZXQ HARVEST']) {
          for (final amount in ['3.75', '18.15']) {
            final raw =
                '$header$saving\n$name $amount\nPRODUCE\n'
                'BANANAS 2.25\nTOTAL 6.00\nAPPLES 0.99';
            expect(
              parser.parse(raw).items.any((i) => i.price != null),
              isFalse,
            );
            final items = parser.parse(raw, model: model).items;
            expect(items.map((i) => i.price), [double.parse(amount), 2.25]);
            expect(items.every((i) => !i.quantityKnown), isTrue);
          }
        }
      }
    }
  });

  test('checkout amounts cannot be reopened by savings text', () {
    for (final footer in [
      'TOTAL 3.00 SAVINGS 1.00',
      'TOTAL AFTER SAVINGS 3.00',
      'GRAND TOTAL 3.00',
      'SUBTOTAL 3.00',
      'AMOUNT DUE 3.00',
    ]) {
      final items = ReceiptParser()
          .parse('MILK 3.00\n$footer\nCORN 1.99', model: model)
          .items;
      expect(items.map((i) => i.price), [3.00], reason: footer);
    }
  });

  test(
    'a priced adjustment can be reviewed without changing product prices',
    () {
      const raw = 'MILK 4.00\nZXQ COUPON 0.50\nPEARS 2.00\nTOTAL 5.50';
      final items = ReceiptParser().parse(raw, model: model).items;
      expect(items.map((i) => i.price), [4.00, 0.50, 2.00]);
      expect(items.map((i) => i.included), [true, false, true]);
      expect(items[1].copyWith(included: true).included, isTrue);
    },
  );

  test('a one-decimal column needs independent checkout evidence', () {
    final parser = ReceiptParser();
    const raw = 'MILK 1.2\nPEARS 2.3\nTOTAL 3.5';
    final items = parser.parse(raw, model: model).items;
    expect(items.map((i) => i.price), [1.20, 2.30]);
    expect(items.every((i) => !i.quantityKnown), isTrue);
    for (final uncertain in [
      'MILK 1.2\nTOTAL 1.2',
      'MILK 1.2\nPEARS 2.3\nTOTAL 3.6',
      'MILK 1.2\nPEARS 2.3\nCHANGE DUE 3.5',
      'MILK 1.2\nPEARS 2.3\nTOTAL DISCOUNT 3.5',
      'MILK 1.2\nPEARS 2.3 kg\nTOTAL 3.5',
      'MILK 1.2\nPEARS @ 2.3\nTOTAL 3.5',
    ]) {
      final read = parser.parse(uncertain, model: model).items;
      expect(read.any((i) => i.price == 1.20), isFalse, reason: uncertain);
    }
  });

  test('an offer naming a real food stays separate from the purchase', () {
    const raw =
        'EGGS 4.00\nBOGO EGGS -2.00\n2 FOR 4.00\n'
        'REG: 4.50 ADVERTISED 2/4.00\nPAPER BAG 0.10\n'
        'MILK 3.40\nTOTAL 5.50';
    final items = ReceiptParser().parse(raw, model: model).items;
    expect(items.where((i) => i.included).map((i) => i.price), [4.00, 3.40]);
    final offer = items.firstWhere((i) => i.rawName.contains('BOGO'));
    expect(offer.included, isFalse);
    expect(offer.copyWith(included: true).included, isTrue);
    expect(items.first.quantityKnown, isFalse);
  });

  test('household charges do not turn into food after a layout shift', () {
    for (final prefix in ['', 'CORNER MARKET\nWELCOME\nGROCERY\n']) {
      for (final line in [
        'DIESEL 28.00',
        'LIP BALM 1.95',
        'LAUNDRY POWDER 7.50',
        'TARE CODE 3 0.00',
        'CRV 0.05',
        'REUSABLE BAG 0.19',
      ]) {
        final items = ReceiptParser()
            .parse(
              '${prefix}MILK 1.50\n$line\nCARROTS 0.75\nTOTAL 9.00',
              model: model,
            )
            .items;
        expect(
          items.where((i) => i.included && i.isFood).map((i) => i.price),
          [1.50, .75],
          reason: line,
        );
      }
    }
  });

  test('packaging words and offers inside a product preserve its price', () {
    for (final name in [
      'BAG OF APPLES',
      'POTATOES BAG',
      'PEPPERS 2 FOR 4.00',
      'TEA BAGS',
      'CHICKEN FOR TWO',
      'FUEL PROTEIN BAR',
    ]) {
      final read = ReceiptParser().parse(
        'MILK 1.25\n$name 3.50\nTOTAL 4.75',
        model: model,
      );
      expect(read.items.last.included, isTrue, reason: name);
      expect(read.items.last.price, 3.50, reason: name);
    }
  });

  test('only standalone identifiers and credits are left for review', () {
    const basket =
        'MILK 1.50\nCODE: 123456789\n'
        'APPLE -0.20 1.80\nSAVING 0.20\n'
        '2@ 2 FOR 4.00 4.00F\nRETURN BREAD -1.50 F\n'
        '123456789 TOMATOES 2.25\nTOTAL 4.05';
    final items = ReceiptParser().parse(basket, model: model).items;
    final selected = items.where((i) => i.included && i.isFood);
    expect(selected.map((i) => i.price), [1.50, 1.80, 2.25]);
    expect(
      items.any((i) => !i.included && i.rawName.contains('RETURN')),
      isTrue,
    );
  });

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
