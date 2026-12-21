import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/core/services/ai/receipt_parser.dart';

void main() {
  final parser = ReceiptParser();

  test('a repeated letter error needs a verified scale reading', () {
    for (final (label, expected) in [
      ('BANHNHS', 'Bananas'),
      ('ZUCCHXNX', 'Zucchini'),
      ('BANHNYS', 'Banhnys'),
    ]) {
      final item = parser
          .parse(
            'WALMART\n$label 123456781234\n0.725 kg @ 2.00 /kg 1.45 D\nTOTAL 1.45',
          )
          .items
          .single;
      expect(item.normalizedName.toLowerCase(), expected.toLowerCase());
      expect(item.rawName, label);
      expect(item.isLowConfidence, isTrue);
      expect(item.quantity, 725);
    }
    final plain = parser.parse('WALMART\nBANHNHS 1.45 D\nTOTAL 1.45');
    expect(plain.items.single.normalizedName, isNot('Bananas'));
  });

  test('a damaged unit after the slash still requires matching cents', () {
    for (final extended in ['2.85', '7.50']) {
      final item = parser
          .parse(
            'WALMART\nSOUP 543210987611\n1.000 mi @ 2.85 /n! $extended D\nTOTAL $extended',
          )
          .items
          .single;
      expect(item.quantityKnown, isFalse);
      expect(item.price, extended == '2.85' ? 2.85 : null);
    }
  });

  test('an omitted rate marker requires both EA and an exact amount', () {
    for (final cost in ['9.50', '9.59']) {
      final items = parser
          .parse('RCSS\n21155555555 EGGS MRJ\n2 4.75 ea $cost\nTOTAL $cost')
          .items
          .where((item) => item.included);
      expect(items.single.price, cost == '9.50' ? 9.50 : null);
      expect(items.single.quantityKnown, cost == '9.50');
    }
  });

  test('a split recycling charge cannot take over the previous offer', () {
    final read = parser.parse(
      'RCSS\n55511111111 COCONUT WATER MRJ\n2.75 Int 3, 3.50 ga\n'
      '3 @ 2.75 ea 8.25\nRECYCL ING FEE\n330.05 unreadable 0.15\n'
      'DEPOS!T 1\nTOTAL 8.40',
    );
    final item = read.items.where((item) => item.included).single;
    expect(item.quantity, 3);
    expect(item.price, 8.25);
  });

  test('distorted scale rows require balanced cents and matching units', () {
    for (final (units, cost, weight) in [
      ('kg', '1.25', true),
      ('ks', '1.25', false),
      ('kg', '8.75', false),
    ]) {
      final item = parser
          .parse(
            'WALMART\nPEARS 12121212121\n0.625 $units @ 2.00 /kgink$cost D\nTOTAL $cost',
          )
          .items
          .single;
      expect(item.quantityKnown, weight);
      if (weight) expect(item.quantity, 625);
      expect(item.price, cost == '1.25' ? 1.25 : null);
    }
  });

  test('uncertain volume and gram rows never invent a package size', () {
    for (final unit in ['gr', 'ml']) {
      final read = parser.parse(
        'WALMART\nCORN 198756433221\n1.000 $unit @ 5.20 /$unit 5.20 D\nTOTAL 5.20',
      );
      expect(read.items.single.price, 5.20);
      expect(read.items.single.quantityKnown, isFalse);
    }
  });

  test('a damaged subtotal ends the basket and a discount stays unchecked', () {
    for (final subtotal in ['SU3T01AL 4.20', 'TOTRL 4 20']) {
      final read = parser.parse(
        'Walmart\nORANGES 4.20 D\nMULTI 10\n$subtotal\nGIFT BAL 99.00',
      );
      expect(read.items.where((i) => i.included).single.price, 4.20);
    }
  });

  test('product abbreviations survive without promoting tax or code rows', () {
    final product = parser.parse('RCSS\n11122233344 NATURAL PB MRJ 8.75');
    expect(product.items.single.rawName, endsWith('PB'));
    final other = parser.parse(
      'MILK 2.20\n213321 2 X 1.10 VO\nCode: 87610812345\nTOTAL 2.20',
    );
    expect(other.items.single.price, 2.20);
  });

  test('a price joined to an identifier stays unknown', () {
    for (final name in ['BULK PEARS', 'CORN', 'BAGELS']) {
      for (final join in ['', ' ']) {
        final read = parser.parse(
          'Walmart\n$name${join}0013984673213.99 D\nTOTAL 3.99',
        );
        expect(read.items.single.price, isNull);
        expect(read.items.single.quantityKnown, isFalse);
      }
    }
  });

  test('a broken scale reading cannot set a three digit weight', () {
    final items = parser
        .parse(
          'WALMART\nPEARS 018234672102\n0515 kg @ 2.14 /kg 1.10 D\nTOTAL 1.10',
        )
        .items;
    expect(items.single.price, 1.10);
    expect(items.single.quantityKnown, isFalse);
  });

  test('cropped price columns work without a store banner', () {
    final read = parser.parse(
      '21-GROCERY\n11223344556 SALSA MRJ\n4. 99 lmt 4, 5.99 ea\n'
      '2@ 4. 99 ea 9.98\n12345678901 LB MAG CIT HRJ 3.50\nTOTAL 13.48',
    );
    expect(read.items.map((v) => v.price), [9.98, 3.50]);
    expect(read.items.first.quantity, 2);
    expect(read.items.last.quantityKnown, isFalse);
    expect(read.merchant, isNot('Real Canadian Superstore'));
  });

  test('combine split offers only when both totals match the count', () {
    for (final count in [2, 3]) {
      final items = parser
          .parse(
            'SUPERSTORE\n($count)12345678901 WHITE CHEDDAR HRJ\n'
            '5.25 lmt 1, 6.75 ea\n1@ 5.25 ea 5.25\n1@ 6.75 ea 6.75\n'
            'TOTAL 12.00',
          )
          .items;
      expect(items.single.quantity, count);
      expect(items.single.price, count == 2 ? 12.00 : null);
    }
  });

  test('a Walmart barcode cannot multiply a price or imply a weight', () {
    for (final sku in ['856021031712', '50962109001', '1234567890123']) {
      for (final mark in ['@', ' /', 'G', '+']) {
        final result = parser.parse(
          'WAL-MART\nCOQUITLAM, BC\nOAT BRAN $sku$mark 4.87 D\nTOTAL 4.87',
        );
        expect(result.currency, 'CAD');
        final row = result.items.single;
        expect(row.price, 4.87);
        expect(row.quantityKnown, isFalse);
        expect(row.rawName, isNot(contains(sku)));
      }
    }
  });

  test('keep real sizes and priced counts beside product codes', () {
    final result = parser.parse(
      'Walmart\nMILK 2L 098765432101 4.00 D\n'
      'LIMES 142536474512 3 @ 0.50 1.50 F\nTOTAL 5.50',
    );
    expect(result.items.first.quantity, 2);
    expect(result.items.first.unit, 'L');
    expect(result.items.last.quantity, 3);
    expect(result.items.last.price, 1.50);
  });

  test(
    'a priced scale row belongs to the first product before a priced item',
    () {
      final items = parser
          .parse(
            'WAL MART\nBANANAS 012345678901\n0. 405 kg @ 1.50 /kg 0.61 D\n'
            'EGGS 012345678902 4.29 D\nTOTAL 4.90',
          )
          .items;
      expect(items.map((v) => v.price), [.61, 4.29]);
      expect(items.first.quantity, 405);
      expect(items.first.unit, 'g');
      expect(items.last.quantityKnown, isFalse);
    },
  );

  test('ambiguous volume text carries a printed price only', () {
    final items = parser
        .parse(
          'WALMART\nBEET BORSCHT 078945612345\n'
          '1.000 ml @ 2.27 /mi 2.27 D\n'
          'HUMMUS GARL 615980920120 3.99 D\nSUBTOTAL 6.26',
        )
        .items;
    expect(items.map((v) => v.price), [2.27, 3.99]);
    expect(items.every((v) => !v.quantityKnown), isTrue);
    expect(items.first.normalizedName.toLowerCase(), contains('borscht'));
    expect(items.last.normalizedName.toLowerCase(), contains('hummus'));
  });

  test('Canadian location cues never override printed currency', () {
    for (final (header, expected) in [
      ('Walmart\nPORTLAND, OR', 'USD'),
      ('WALMART\nM4B 1B3', 'CAD'),
      ('WALMART\nWINNIPEG, MB\nUSD 3.45', 'USD'),
      ('REAL CANADIAN\nSUPERSTORE', 'CAD'),
      ('RCSS\nUSD 3.45', 'USD'),
    ]) {
      final parsed = parser.parse('$header\nLIMES 3.45\nTOTAL 3.45');
      expect(parsed.currency, expected, reason: header);
    }
  });

  test(
    'Superstore offer terms keep quantity and extended price with the food',
    () {
      for (final note in [
        '3.25 lmt 4, 4.99 ea',
        '4.99 ea or 2/6.50',
        '3.25 1nt 4, 4.99 smudged terms',
      ]) {
        final items = parser
            .parse(
              'REAL CANADIAN\nSUPERSTORE\n21-GROCERY\n'
              '54098888881 PC COCONUT WATER MRJ\n$note\n'
              '2 @ 3.25 ea 6.50\n35-DELI\n'
              '22212222333 HAM HRJ 4.50\nTOTAL 11.00',
            )
            .items;
        expect(items.map((v) => v.price), [6.50, 4.50]);
        expect(items.first.quantityKnown, isTrue);
        expect(items.first.quantity, 2);
        expect(items.first.rawName, isNot(contains('MRJ')));
      }
    },
  );

  test('unreadable rate fragments cannot set an unrelated amount', () {
    final items = parser
        .parse(
          'RCSS\n(3)23456123456 BAGEL MRJ\n'
          '3 @ 2.99 smudged words 8.97\n'
          '85858585858 HUMMUS HRJ\n2 @ 4.99 washed out 0.01\n'
          '35-DELI\n2 @ 2.00 4.00\nTOTAL 18.95',
        )
        .items
        .where((v) => v.included)
        .toList();
    expect(items, hasLength(2));
    expect(items.first.price, 8.97);
    expect(items.first.quantity, 3);
    expect(items.last.price, isNull);
    expect(items.last.quantityKnown, isFalse);
  });

  test('health products remain reviewable and the next department resets', () {
    final items = parser
        .parse(
          'RCSS\n38-HOME HEALTH\n11223344556 SALMON OIL HRJ 9.00\n'
          '31-MEATS\n22113344556 SALMON HRJ 7.00\nTOTAL 16.00',
        )
        .items;
    expect(items.map((v) => v.included), [false, true]);
    expect(items.first.copyWith(included: true).included, isTrue);
  });
}
