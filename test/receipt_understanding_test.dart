import 'package:flutter_test/flutter_test.dart';

import 'package:pantry_ai/core/models/enums.dart';
import 'package:pantry_ai/core/models/receipt_item.dart';
import 'package:pantry_ai/core/models/user_preferences.dart';
import 'package:pantry_ai/core/services/ai/ai_service.dart';
import 'package:pantry_ai/core/services/ai/mock_ai_service.dart';
import 'package:pantry_ai/core/services/ai/receipt_parser.dart';
import 'package:pantry_ai/core/services/ai/text_normalizer.dart';
import 'package:pantry_ai/core/services/ocr/mock_ocr_service.dart';
import 'package:pantry_ai/core/services/recipes/ingredients.dart';
import 'package:pantry_ai/core/services/recipes/recipe_diet.dart';

void main() {
  final ai = MockAiService(latency: Duration.zero);

  ReceiptItem? pick(List<ReceiptItem> items, String contains) {
    for (final i in items) {
      if (i.normalizedName.toLowerCase().contains(contains.toLowerCase())) {
        return i;
      }
    }
    return null;
  }

  test('store and date fragments stay out of unpriced groceries', () {
    final year = DateTime.now().year - 1;
    final read = ReceiptParser().parse([
      'GREEN MARKET',
      'ORGANIC MILK 1L',
      'DEC 19 $year',
      'EGGS 12 CT',
      'CHICKEN BREAST 500G',
      'CARROTS 1KG',
      'OLIVE OIL 500ML',
      'CANNED TUNA',
      'BROWN RICE 2KG',
      'SUBTOTAL',
    ].join('\n'));
    expect(read.merchant, 'Green Market');
    expect(read.date, DateTime(year, 12, 19));
    expect(read.items, hasLength(7));
    expect(read.items.first.normalizedName, 'Milk');
    expect(read.items.last.normalizedName, 'Brown Rice');
  });

  test('Spanish date headers work without dropping first product rows', () {
    final year = DateTime.now().year - 1;
    final read = ReceiptParser().parse(
      'MERCADO CENTRAL\n7 de abril de $year\nLECHE\nHUEVOS\nTOTAL',
    );
    expect(read.merchant, 'Mercado Central');
    expect(read.date, DateTime(year, 4, 7));
    expect(read.items, hasLength(2));
    final plain = ReceiptParser().parse('APPLES\nMILK\nEGGS');
    expect(plain.items, hasLength(3));
    final priced = ReceiptParser().parse('MARKET TOMATOES 1.25\nTOTAL');
    expect(priced.items.single.price, 1.25);
  });

  test('a repeated item keeps its own count and receipt price', () async {
    final read = await ai.parseReceipt(ocrText: [
      'GROCERY',
      'APPLES 1.50',
      'CARROTS 2.50',
      'APPLES 1.25',
      '3 @ 1.25 3.75',
      'TOTAL 7.75',
    ].join('\n'));
    final rows = read.receipt.items;
    expect(rows.map((r) => r.normalizedName), ['Apples', 'Carrots', 'Apples']);
    expect(rows.map((r) => r.quantity), [1, 1, 3]);
    expect(rows.map((r) => r.price), [1.50, 2.50, 3.75]);
    expect(read.receipt.total, 7.75);
    expect(rows.first.id, isNot(rows.last.id));
  });

  test('unit rates are multiplied only without a printed total', () async {
    final read = await ai.parseReceipt(ocrText: [
      'GROCERY',
      'MANGO',
      '3 @ 1.25',
      'MANGO',
      '2 @ 1.25 2.40',
      'TOTAL 6.15',
    ].join('\n'));
    expect(read.receipt.items.map((r) => r.price), [3.75, 2.40]);
    expect(read.receipt.total, closeTo(6.15, 0.001));
  });

  test('split totals beat rate math before and after a detail line', () async {
    final read = await ai.parseReceipt(ocrText: [
      'GROCERY',
      'APPLES 3.00',
      '3 @ 1.25',
      'PEARS 1.25',
      '3 @ 1.25',
      'CHICKEN 0.50 kg @ 4.00/kg',
      '1.75',
      'CARROTS 0.50 KG',
      '1.80',
      'MANGO',
      '3 @ 1.25',
      '3.20',
      'TOTAL 13.50',
    ].join('\n'));
    final rows = read.receipt.items;
    expect(rows.map((r) => r.price), [3.00, 3.75, 1.75, 1.80, 3.20]);
    expect(read.receipt.total, closeTo(13.50, 0.001));
  });

  test('an extra price never replaces a printed total', () async {
    final read = await ai.parseReceipt(ocrText: [
      'GROCERY',
      'APPLES 3 @ 1.25 3.00',
      '4.00',
      'TOTAL 3.00',
    ].join('\n'));
    expect(read.receipt.items.single.price, 3.00);
  });

  test('payment terms only skip payment lines', () async {
    final read = await ai.parseReceipt(ocrText: [
      'GROCERY',
      'CASHEW MILK 1L 4.00',
      'POTATO CHIPS 2.00',
      'TORTILLA CHIPS 3.00',
      'CHIP READ',
      'CHIP 1234',
      'CASH 9.00',
      'TOTAL 9.00',
    ].join('\n'));
    final rows = read.receipt.items;
    expect(rows.map((r) => r.normalizedName),
        ['Cashew Milk', 'Potato Chips', 'Tortilla Chips']);
    expect(rows.first.category, FoodCategory.drinks);
    expect(rows.last.category, FoodCategory.snacks);
    expect(read.receipt.total, 9);
  });

  test('a receipt price alone supplies no amount', () {
    final rows = ReceiptParser().parse([
      'GROCERY',
      'TOMATOES 2.89',
      'BANANAS 1.75',
      'ORANGES 3.50',
      '0.500 kg @ 7.00',
      'PEARS 2 @ 1.50 3.00',
      'MILK 1L 4.50',
    ].join('\n')).items;
    expect(rows.map((row) => row.quantityKnown), [false, false, true, true, true]);
    expect(rows[2].quantityLabel, '500 g');
    expect(rows.first.quantityLabel, 'Amount unknown');
    final saved = ReceiptItem.fromJson(rows.first.toJson());
    expect(saved.copyWith(included: false).quantityKnown, isFalse);
    expect(saved.copyWith(quantity: 1).quantityKnown, isTrue);
    expect(ReceiptItem.fromJson(rows.last.toJson()).quantityKnown, isTrue);
  });

  test('counts stay in packages when no weight or volume is printed', () async {
    final read = await ai.parseReceipt(ocrText: [
      'GROCERY',
      '2 BUTTER 8.00',
      'MILK 3 @ 2.00 6.00',
      '(4) GREEK YOGURT 12.00',
      'GROUND BEEF 6.00',
      '2% MILK 3.50',
    ].join('\n'));
    final rows = read.receipt.items;
    expect(rows.map((r) => r.quantity), [2, 3, 4, 1, 1]);
    expect(rows.map((r) => r.quantityKnown), [true, true, true, false, false]);
    expect(rows.every((r) => r.unit == 'package'), isTrue);
  });

  test('a count multiplies the size of each measured package', () async {
    final read = await ai.parseReceipt(ocrText: [
      'GROCERY',
      '2 BUTTER 250G 8.00',
      'MILK 125ML 2 @ 1.00 2.00',
      'YOGURT 150G',
      '3 @ 2.00 6.00',
      '(2) CHICKEN 500G 12.00',
      '2 L MILK 4.00',
    ].join('\n'));
    final rows = read.receipt.items;
    expect(rows.map((r) => r.quantity), [500, 0.25, 450, 1000, 2]);
    expect(rows.map((r) => r.unit), ['g', 'L', 'g', 'g', 'L']);
  });

  test('partial subtotals count zero and include non-food purchases', () async {
    final read = await ai.parseReceipt(ocrText: 'GROCERY\nMILK 2.00\nSOAP 1.00\nTOTAL 3.00');
    final receipt = read.receipt;
    expect(receipt.total, 3);
    expect(receipt.pricedItemCount, 2);
    expect(receipt.hasPartialTotal, isFalse);
    final cleared = receipt.items.first.copyWith(price: null);
    final free = receipt.items.last.copyWith(price: 0);
    final partial = receipt.copyWith(items: [cleared, free]);
    expect(partial.total, 0);
    expect(partial.hasPartialTotal, isTrue);
    final missing = receipt.copyWith(items: [cleared]);
    expect(missing.total, isNull);
    expect(missing.hasPartialTotal, isFalse);
  });

  test('seasonings keep their variety and stay separate from peppers', () async {
    final read = await ai.parseReceipt(ocrText: [
      'GROCERY',
      'SALT 1.00',
      'SEA SALT 2.00',
      'TABLE SALT 2.50',
      'PEPPER 1.00',
      'BLACK PEPPER 2.00',
      'BELL PEPPER 1.00',
      'GREEN PEPPER 2.00',
    ].join('\n'));
    final rows = read.receipt.items;
    expect(rows.map((r) => r.normalizedName), [
      'Salt', 'Sea Salt', 'Table Salt', 'Pepper', 'Black Pepper',
      'Bell Pepper', 'Green Pepper',
    ]);
    expect(rows.take(5).every((r) => r.category == FoodCategory.pantry), isTrue);
    expect(rows.skip(5).every((r) => r.category == FoodCategory.produce), isTrue);
    expect(shoppingKey('Sal marina'), 'sea salt');
    expect(recipeStock(['ملح البحر']), contains('salt'));
    expect(recipeStock(['Bell Pepper']), isNot(contains('pepper')));
  });

  test('citrus juices keep their volumes and never supply whole fruit', () async {
    final read = await ai.parseReceipt(ocrText: [
      'GROCERY',
      'LEMON JUICE 1L 2.00',
      'LME JCE 250ML 1.50',
      'ZUMO DE LIMÓN 2.00',
      'عصير برتقال 3.50',
      'LEMON 1.00',
    ].join('\n'));
    final rows = read.receipt.items;
    expect(rows.map((r) => r.normalizedName), [
      'Lemon Juice', 'Lime Juice', 'Zumo de limón', 'عصير برتقال', 'Lemon',
    ]);
    expect(rows.take(4).every((r) => r.category == FoodCategory.drinks), isTrue);
    expect(rows[1].quantity, 0.25);
    expect(rows[1].unit, 'L');
    expect(rows[2].unit, 'bottle');
    expect(rows.last.category, FoodCategory.produce);
    final juices = recipeStock(rows.take(4).map((r) => r.normalizedName));
    expect(juices, {'lemon juice', 'lime juice', 'orange juice'});
  });

  test('salmon keeps the cut or preparation printed on the receipt', () async {
    final read = await ai.parseReceipt(ocrText: [
      'GROCERY',
      'SALMON 500G 7.00',
      'SALMON STEAK 1KG 14.00',
      'SALMON FILLET 7.50',
      'SMOKED SALMON 80G 3.50',
      'FILETE DE SALMÓN 7.50',
      'سلمون مدخن 3.50',
    ].join('\n'));
    final rows = read.receipt.items;
    expect(rows.map((r) => r.normalizedName), [
      'Salmon', 'Salmon Steak', 'Salmon Fillet', 'Smoked Salmon',
      'Salmon Fillet', 'سلمون مدخن',
    ]);
    expect(rows.every((r) => r.effectiveStorage == StorageLocation.fridge), isTrue);
  });

  test('word order separates a chocolate bar from a milk drink', () async {
    final read = await ai.parseReceipt(ocrText: [
      'GROCERY',
      'MILK CHOCOLATE 2.50',
      'CHOCOLATE MILK 1L 2.25',
      'CHOCOLATE 1.75',
      'WHITE CHOCOLATE 100G 1.50',
      'DARK CHOCOLATE 1.50',
    ].join('\n'));
    final rows = read.receipt.items;
    expect(rows.map((r) => r.normalizedName), [
      'Milk Chocolate', 'Chocolate Milk', 'Chocolate',
      'White Chocolate', 'Dark Chocolate',
    ]);
    expect(rows.map((r) => r.unit), ['bar', 'L', 'bar', 'g', 'bar']);
    expect(rows.first.effectiveStorage, StorageLocation.pantry);
    expect(rows[1].effectiveStorage, StorageLocation.fridge);
    for (final row in rows.take(2)) {
      final estimate = await ai.estimateShelfLife(
        productName: row.normalizedName,
        category: row.category,
        storage: row.effectiveStorage,
        purchaseDate: DateTime(2026, 12, 19),
        opened: true,
      );
      expect(estimate.estimatedDays, row.unit == 'bar' ? 200 : 5);
    }
  });

  test('the nut in a spread survives scanning and recipe exclusions', () async {
    final read = await ai.parseReceipt(ocrText: [
      'GROCERY',
      'ALMOND BUTTER 4.50',
      'CASHEW BUTTER 3.50',
      'MANTEQUILLA DE MANÍ 4.00',
      'زبدة اللوز 4.00',
      'MANTEQUILLA DE ANACARDOS 4.00',
      'HONEY ALMOND BUTTER 4.00',
      'BUTTER 250G 2.50',
    ].join('\n'));
    final rows = read.receipt.items;
    expect(rows.map((r) => r.normalizedName), [
      'Almond Butter', 'Cashew Butter', 'Mantequilla de maní',
      'زبدة اللوز', 'Mantequilla de anacardos', 'Honey Almond Butter', 'Butter',
    ]);
    const nuts = ['اللوز', 'anacardos', 'peanut', 'almond', 'cashew'];
    for (final (index, nut) in nuts.indexed) {
      final row = rows[index];
      expect(row.unit, 'jar');
      expect(row.category, FoodCategory.pantry);
      expect(RecipeDiet.allows(row.normalizedName, diet: DietPreference.vegan), isTrue);
      expect(RecipeDiet.allows(row.normalizedName,
          diet: DietPreference.none, exclude: [nut]), isFalse);
    }
    expect(RecipeDiet.allows(rows[5].normalizedName, diet: DietPreference.vegan), isFalse);
    expect(rows.last.category, FoodCategory.dairy);
  });

  test('plain bread never implies whole wheat', () async {
    final read = await ai.parseReceipt(ocrText: [
      'GROCERY',
      'BREAD 2.50',
      'WHEAT BREAD 3.25',
      'WHL WHT BRD 3.50',
      'WHITE BREAD 2.00',
      '2 WW BREAD 5.00',
    ].join('\n'));
    final rows = read.receipt.items;
    expect(rows.map((r) => r.normalizedName), [
      'Bread', 'Wheat Bread', 'Whole Wheat Bread', 'White Bread',
      'Whole Wheat Bread',
    ]);
    expect(rows.every((r) => r.category == FoodCategory.bakery), isTrue);
    expect(rows.last.quantity, 2);
    expect(rows.last.unit, 'loaf');
  });

  test('beans retain their type, container and full brand phrases', () async {
    final read = await ai.parseReceipt(ocrText: [
      'GROCERY',
      'BEANS 2.00',
      'BLACK BEANS 500G 2.50',
      'KIDNEY BEANS 2.00',
      'CND PINTO BEANS 1.00',
      'GREEN BEANS 2.50',
      'COFFEE BEANS 7.00',
      'BLACK DIAMOND CHEDDAR 4.00',
      'ENTER PIN 1234',
    ].join('\n'));
    final rows = read.receipt.items;
    expect(rows.map((r) => r.normalizedName), [
      'Beans', 'Black Beans', 'Kidney Beans', 'Pinto Beans',
      'Green Beans', 'Coffee', 'Cheddar Cheese',
    ]);
    expect(rows.take(4).map((r) => r.unit), ['package', 'g', 'package', 'can']);
    expect(rows[1].brand, isNull);
    expect(rows[4].category, FoodCategory.produce);
    expect(rows.last.brand, 'Black Diamond');
  });

  test('stock and broth keep the printed source without guessing chicken', () async {
    final read = await ai.parseReceipt(ocrText: [
      'GROCERY',
      'VEGETABLE STOCK 1L 2.99',
      'VEG BRTH 3.00',
      'BEEF BROTH 3.00',
      'BF STOCK 1.75',
      'CHICKEN STOCK 1.99',
      'CHKN BRTH 2.49',
      'BROTH 1.25',
      'STOCK 1.50',
    ].join('\n'));
    final rows = read.receipt.items;
    expect(rows.map((r) => r.normalizedName), [
      'Vegetable Stock', 'Vegetable Broth', 'Beef Broth', 'Beef Stock',
      'Chicken Stock', 'Chicken Broth', 'Broth', 'Stock',
    ]);
    expect(rows.every((r) => r.category == FoodCategory.pantry), isTrue);
    expect(rows.first.unit, 'L');
  });

  test('plain staples stay generic unless the receipt names a variety', () async {
    final read = await ai.parseReceipt(ocrText: [
      'GROCERY',
      'RICE 1KG 2.99',
      'JSMN RICE 1KG 3.99',
      'BROWN RICE 500G 2.99',
      'EGGS 12CT 2.50',
      'EGGS LG 12PK 3.00',
      'PASTA 1KG 2.00',
      'PENNE 500G 1.50',
      'PASTA SAUCE 3.00',
    ].join('\n'));
    final rows = read.receipt.items;
    expect(rows.map((r) => r.normalizedName), [
      'Rice', 'Jasmine Rice', 'Brown Rice', 'Eggs', 'Large Eggs',
      'Pasta', 'Penne Pasta', 'Pasta Sauce',
    ]);
    expect(rows[3].quantity, 12);
    expect(rows[3].category, FoodCategory.dairy);
    expect(rows.first.category, FoodCategory.grains);
  });

  test('a leading zero in a named oil preserves its identity and bottle size', () async {
    const text = 'SUNNY HILL MARKET\nOLIVE 0IL 500ML 9.95\nTOTAL 9.95';
    final receipt = (await ai.parseReceipt(ocrText: text)).receipt;
    expect(receipt.items.single.normalizedName, 'Olive Oil');
    expect(receipt.items.single.quantity, 0.5);
    expect(receipt.items.single.unit, 'L');
    expect(receipt.items.single.price, 9.95);
    expect(receipt.rawOcrText, text);
    const code = 'ITEM 0IL A0IL OLIVE 0IL8 0.1L';
    expect(ReceiptTextTools.preprocessOcr(code), code);
  });

  test('unpriced interface text cannot become default groceries', () async {
    await expectLater(
      ai.parseReceipt(ocrText: 'RECEIPT SCAN\nFrigo\nLay it flat in good light and fit the whole\n'
          'before saving.\nTake photo\nChoose from library\nTry a sample receipt'),
      throwsA(isA<NoGroceriesException>()),
    );
    final groceries = await ai.parseReceipt(ocrText: 'SUNNY HILL MARKET\nMILK 1L\nBANANAS\nTOTAL');
    expect(groceries.receipt.items, hasLength(2));
    final priced = await ai.parseReceipt(ocrText: 'SUNNY HILL MARKET\nQUINOA TRICOLOUR 3.89\nTOTAL 3.89');
    expect(priced.receipt.items.single.price, 3.89);
    final measured = await ai.parseReceipt(
      ocrText: 'SUNNY HILL MARKET\nQUINOA TRICOLOUR 350G\nTOTAL',
    );
    expect(measured.receipt.items.single.quantity, 350);
  });

  test('slashed and round zeros are repaired only inside measured sizes', () {
    final read = ReceiptParser().parse([
      'GREEN MARKET',
      'OLIVE OIL 5ØOML 9.95',
      'MILK 5OOML 2.00',
      'RICE 2 x 5ø0g 3.50',
      'COCOA 5OZ 4.00',
      'TOTAL 19.45',
    ].join('\n'));
    expect(read.items.take(3).map((i) => i.quantity), [0.5, 0.5, 1000]);
    expect(read.items.take(3).map((i) => i.unit), ['L', 'L', 'g']);
    expect(read.items.last.quantity, 142);
    expect(read.items.last.unit, 'g');
    expect(read.items.map((i) => i.price), [9.95, 2, 3.50, 4]);
    const label = 'BØNNER OIL A5ØOML 5ØO 2.50';
    expect(ReceiptTextTools.preprocessOcr(label), label);
  });

  test('pack multipliers work before or after a size without changing price', () async {
    final read = await ai.parseReceipt(ocrText: [
      'GROCERY',
      'RICE 2 x 500G 3.25',
      'RICE 500Gx2 3.25',
      'LECHE 3×250ML 1.89',
      '2 x 0.5L MILK 2.90',
      'EGGS 2X6CT 2.75',
      'PORK 2 x 250G @ 8.00/kg',
    ].join('\n'));
    final rows = read.receipt.items;
    expect(rows.map((r) => r.quantity), [1000, 1000, 0.75, 1, 12, 500]);
    expect(rows.map((r) => r.unit), ['g', 'g', 'L', 'L', 'piece', 'g']);
    expect(rows.map((r) => r.price), [3.25, 3.25, 1.89, 2.90, 2.75, 4]);
    expect(rows[2].normalizedName, 'Leche');
  });

  test('inline and separate rates use the purchased amount', () async {
    final read = await ai.parseReceipt(ocrText: [
      'GROCERY',
      'APPLES 3 @ 1.25',
      'CARROTS',
      r'0.275 kg @ $6.59/kg',
      'GROUND BEEF 250G @ 8.00/kg',
      'BANANAS',
      '1.5lbs @ 2.00/lb',
      'MANGO 2 @ 1.75/ea',
    ].join('\n'));
    final rows = read.receipt.items;
    expect(rows.map((r) => r.price), [3.75, 1.81, 2, 3, 3.50]);
    expect(read.receipt.total, closeTo(14.06, 0.001));
  });

  test('printed totals win over rate calculations and loose rates are skipped', () async {
    final read = await ai.parseReceipt(ocrText: [
      'GROCERY',
      'APPLES 3 @ 1.25 3.00',
      'GROUND BEEF 250G @ 8.00/kg 1.75',
      'CARROTS',
      '0.750 kg Net @ 6.59/kg 4.50',
      'BANANAS @ 1.99/lb',
    ].join('\n'));
    expect(read.receipt.items.map((r) => r.price), [3, 1.75, 4.50, null]);
    expect(read.receipt.total, 9.25);
  });

  test('the printed weight controls the unit even with a different rate', () async {
    final read = await ai.parseReceipt(ocrText: [
      'GROCERY',
      'GROUND BEEF 500G @ 0.02 10.00',
      'PORK 250G @ 8.00/kg 2.00',
      'CHICKEN 0,75kg 4.75',
      'BANANAS 2lbs @ 2.00/lb 4.00',
      'MILK 125ML 1.00',
    ].join('\n'));
    final rows = read.receipt.items;
    expect(rows.map((r) => r.unit), ['g', 'g', 'kg', 'g', 'L']);
    expect(rows.map((r) => r.quantity), [500, 250, 0.75, 907, 0.125]);
    expect(rows[1].normalizedName, 'Pork');
    expect(rows[1].rawName, 'PORK 250G');
    expect(rows[2].rawName, 'CHICKEN 0.75kg');
  });

  test('scale readings retain gram precision and never become prices', () async {
    final read = await ai.parseReceipt(ocrText: [
      'GROCERY',
      'APPLES',
      '1.234 kg',
      'GROUND BEEF 0.50 kg',
      'CARROTS 1.255kg @ 2.00/kg 2.51',
    ].join('\n'));
    final rows = read.receipt.items;
    expect(rows.map((r) => r.quantity), [1.234, 0.50, 1.255]);
    expect(rows.map((r) => r.price), [null, null, 2.51]);
  });

  test('milk only gets the variety printed on its own line', () async {
    final read = await ai.parseReceipt(ocrText: [
      'GROCERY',
      'MILK 1L 1.50',
      'MLK 2% 4L 4.99',
      '1% MILK 1L 1.80',
      'WHOLE MILK 1L 1.99',
      'SKIM MILK 1L 1.60',
    ].join('\n'));
    expect(read.receipt.items.map((r) => r.normalizedName),
        ['Milk', '2% Milk', '1% Milk', 'Whole Milk', 'Skim Milk']);
  });

  test('generic poultry stays distinct from specific cuts', () async {
    final read = await ai.parseReceipt(ocrText: [
      'GROCERY',
      'CHICKEN 500G 4.50',
      'CHKN BRST 6.00',
      'CHICKEN THIGHS 5.00',
      'BONELESS CHICKEN THIGHS 6.50',
      'TURKEY 500G 6.50',
      'GROUND TURKEY 5.40',
    ].join('\n'));
    final rows = read.receipt.items;
    expect(rows.map((r) => r.normalizedName), [
      'Chicken', 'Chicken Breast', 'Chicken Thighs',
      'Boneless Chicken Thighs', 'Turkey', 'Ground Turkey',
    ]);
    expect(rows.every((r) => r.category == FoodCategory.meat), isTrue);
    expect(rows.every((r) => r.effectiveStorage == StorageLocation.fridge), isTrue);
  });

  test('use explicit receipt currencies without guessing from the language', () async {
    for (final (item, total, currency) in [
      ('LECHE 1,60 €', 'TOTAL 1,60', 'EUR'),
      ('LECHE 1,60', 'TOTAL 1,60', 'USD'),
      ('MILK £1.60', 'TOTAL 1.60', 'GBP'),
      (r'MILK CAD$1.60', r'TOTAL $1.60', 'CAD'),
      (r'MILK $1.60', 'TOTAL MXN 1.60', 'MXN'),
      ('حليب ١٫٦٠ ر.س', 'المجموع ١٫٦٠', 'SAR'),
      ('حليب ١٫٦٠', 'الإجمالي: ١٫٦٠ د.إ', 'AED'),
    ]) {
      final read = await ai.parseReceipt(ocrText: 'GROCERY\n$item\n$total');
      expect(read.receipt.currency, currency, reason: item);
      expect(read.receipt.items.single.price, 1.60, reason: item);
      expect(read.receipt.items.single.category, FoodCategory.dairy);
    }
  });

  test('currency marks do not interrupt detached prices or rate math', () async {
    final read = await ai.parseReceipt(ocrText: [
      'GROCERY',
      'LECHE',
      '€1,50',
      'APPLES 2 @ €1,25',
      'TOTAL EUR 4,00',
      'CREDIT USD 4.50',
    ].join('\n'));
    expect(read.receipt.currency, 'EUR');
    expect(read.receipt.items.map((i) => i.price), [1.50, 2.50]);
  });

  test('Spanish grocery names retain accents, quantities and storage', () async {
    final read = await ai.parseReceipt(ocrText: [
      'GROCERY',
      'LECHE ENTERA 1L 1,60 €',
      'PECHUGA DE POLLO 500G 4,00 €',
      'HUEVOS 12CT 3,00 €',
      'ESPINACAS 125G 2,50 €',
      'TOMATES 1,90 €',
      'PLÁTANOS 2,00 €',
    ].join('\n'));
    final rows = read.receipt.items;
    expect(rows.map((r) => r.normalizedName), [
      'Leche entera', 'Pechuga de pollo', 'Huevos', 'Espinacas',
      'Tomates', 'Plátanos',
    ]);
    expect(rows.map((r) => r.quantity), [1, 500, 12, 125, 1, 1]);
    expect(rows.map((r) => r.unit), ['L', 'g', 'piece', 'g', 'piece', 'bunch']);
    expect(rows[1].category, FoodCategory.meat);
    expect(rows[2].category, FoodCategory.dairy);
    expect(rows.take(4).every((r) => r.effectiveStorage == StorageLocation.fridge), isTrue);
    expect(rows.skip(4).every((r) => r.effectiveStorage == StorageLocation.counter), isTrue);
  });

  test('known Arabic products keep their names and numeric prices', () async {
    final read = await ai.parseReceipt(ocrText: [
      'متجر المدينة',
      'حَلِيب ٣٫٥٠',
      'لحم بقري ٩٫٠٠',
      'ضريبة ١٫٠٠',
      'حليب الشوفان ٢L ۴٫۵۰',
      'الإجمالي: ١٨٫٠٠',
      'APPLES 4.00',
    ].join('\n'));
    final rows = read.receipt.items;
    expect(rows.map((r) => r.normalizedName),
        ['حَلِيب', 'لحم بقري', 'حليب الشوفان']);
    expect(rows.map((r) => r.price), [3.50, 9, 4.50]);
    expect(rows.map((r) => r.category),
        [FoodCategory.dairy, FoodCategory.meat, FoodCategory.drinks]);
    expect(rows.every((r) => r.effectiveStorage == StorageLocation.fridge), isTrue);
    expect(rows.last.quantity, 2);
    expect(rows.last.unit, 'L');
  });

  test('Arabic weights never overwrite preceding groceries', () async {
    final read = await ai.parseReceipt(ocrText: [
      'GROCERY',
      'APPLES 2.00',
      'لحم مفروم ٥٠٠g ٥٫٠٠',
      'حليب',
      '٣٫٥٠',
      'المجموع ١٠٫٥٠',
    ].join('\n'));
    final rows = read.receipt.items;
    expect(rows.first.quantity, 1);
    expect(rows[1].quantity, 500);
    expect(rows[1].unit, 'g');
    expect(rows.last.price, 3.50);
    expect(read.receipt.total, 10.50);
  });

  test('Walmart receipt: messy abbreviations become real foods', () async {
    final ocr = MockOcrService(latency: Duration.zero)..useSample(0);
    final (:receipt, hosted: _) =
        await ai.parseReceipt(ocrText: (await ocr.extractText()).rawText);

    expect(receipt.merchant, 'Walmart');
    expect(pick(receipt.items, 'banana')?.normalizedName, 'Bananas');
    expect(pick(receipt.items, 'milk')?.normalizedName, '2% Milk');
    expect(pick(receipt.items, 'avocado')?.normalizedName, 'Avocado');
    expect(pick(receipt.items, 'chicken')?.category, FoodCategory.meat);
    expect(pick(receipt.items, 'egg')?.normalizedName, 'Large Eggs');
    expect(pick(receipt.items, 'ground beef')?.normalizedName, 'Ground Beef');
    expect(pick(receipt.items, 'spinach')?.normalizedName, 'Baby Spinach');
    expect(pick(receipt.items, 'onion')?.normalizedName, 'Yellow Onions');

    // The store banner line is not treated as a grocery.
    expect(pick(receipt.items, 'walmart'), isNull);
    // Non-food stays non-food.
    expect(pick(receipt.items, 'soap')?.isFood, isFalse);

    final avocado =
        receipt.items.firstWhere((i) => i.normalizedName == 'Avocado');
    expect(avocado.quantity, 3);
    final milk = receipt.items.firstWhere((i) => i.normalizedName == '2% Milk');
    expect(milk.quantity, 4);
    expect(milk.unit, 'L');
  });

  test('Costco receipt: item codes + brands stripped', () async {
    final ocr = MockOcrService(latency: Duration.zero)..useSample(1);
    final (:receipt, hosted: _) =
        await ai.parseReceipt(ocrText: (await ocr.extractText()).rawText);

    expect(receipt.merchant, 'Costco');
    expect(pick(receipt.items, 'spring mix')?.normalizedName, 'Spring Mix');
    expect(pick(receipt.items, 'rotisserie')?.normalizedName, 'Rotisserie Chicken');
    expect(pick(receipt.items, 'olive oil')?.normalizedName, 'Olive Oil');
    expect(pick(receipt.items, 'olive oil')?.brand, 'Kirkland Signature');
    expect(pick(receipt.items, 'greek yogurt')?.normalizedName, 'Greek Yogurt');
    expect(pick(receipt.items, 'salmon')?.normalizedName, 'Salmon Fillet');
    expect(pick(receipt.items, 'rice')?.normalizedName, 'Jasmine Rice');
    expect(pick(receipt.items, 'towel')?.isFood, isFalse);
    // Store address line "#128 SEATTLE" is dropped.
    expect(pick(receipt.items, 'seattle'), isNull);

    final rice =
        receipt.items.firstWhere((i) => i.normalizedName == 'Jasmine Rice');
    expect(rice.unit, 'kg');
    expect(rice.quantity, greaterThan(10));
  });

  test('Save-On receipt: fuzzy matching survives dropped letters', () async {
    final ocr = MockOcrService(latency: Duration.zero)..useSample(2);
    final (:receipt, hosted: _) =
        await ai.parseReceipt(ocrText: (await ocr.extractText()).rawText);

    expect(pick(receipt.items, 'wheat bread')?.normalizedName, 'Whole Wheat Bread');
    expect(pick(receipt.items, 'butter')?.normalizedName, 'Butter');
    expect(pick(receipt.items, 'carrot')?.normalizedName, 'Carrots');
    expect(pick(receipt.items, 'apple')?.normalizedName, 'Apples');
    expect(pick(receipt.items, 'thigh')?.category, FoodCategory.meat);
    expect(pick(receipt.items, 'cheddar')?.normalizedName, 'Cheddar Cheese');
    expect(pick(receipt.items, 'penne')?.normalizedName, 'Penne Pasta');
    expect(pick(receipt.items, 'crushed')?.normalizedName, 'Crushed Tomatoes');
    expect(pick(receipt.items, 'garlic')?.normalizedName, 'Garlic');
    expect(pick(receipt.items, 'dish soap')?.isFood, isFalse);
  });

  test('normalizeName recognises a single messy token', () async {
    final r = await ai.normalizeName('CHKN BRST BNLS FAM PK');
    expect(r.normalizedName, 'Chicken Breast');
    expect(r.category, FoodCategory.meat);
    expect(r.confidence, greaterThan(0.7));
  });

  test('unknown item still classified as food with a clean name', () async {
    final r = await ai.normalizeName('QUINOA TRICOLOUR');
    expect(r.normalizedName.toLowerCase(), contains('quinoa'));
    expect(r.category, isNot(FoodCategory.other));
  });

  test('Superstore receipt: PLU codes, weight lines, footer all handled', () async {
    final raw = [
      'REAL CANADIAN',
      'SUPERSTORE',
      'RCSS 1518 METROTOWN',
      '4700 KINGSWAY AVE.',
      '',
      '27-PRODUCE',
      '06038387100 CORN BICOLOR      MRJ      6.00',
      '4053 LEMON                    MRJ      1.25',
      '4166 ONIONS SWEET             MRJ',
      '0.275 kg @ \$6.59/kg                    1.81',
      '(3)4959 MANGO RED             MRJ',
      '3 @ \$2.00                              6.00',
      '62930704011 MINI YLW POTATO   MRJ      6.00',
      '94664 TOV GH RED ORG          MRJ',
      '0.750 kg Gross',
      '-0.010 kg Tare =',
      '0.740 kg Net @ \$11.00/kg               8.14',
      'SUBTOTAL                              30.20',
      'TOTAL                                 30.20',
      'Account: MASTERCARD           CAD\$ 30.20',
      'Card Number: ***********7476 P',
      'DateTime: 26/08/29 20:57:59',
      'Ref. #: 132787',
      'Auth #: 04032Z',
      'A0000000041010 0000008001',
      'Retain this copy for statement',
      'validation',
      '*** CUSTOMER COPY ***',
    ].join('\n');

    final (:receipt, hosted: _) = await ai.parseReceipt(ocrText: raw);

    expect(receipt.merchant, 'Real Canadian Superstore');
    expect(receipt.currency, 'CAD');
    expect(receipt.purchaseDate.year, 2026);
    expect(receipt.purchaseDate.month, 8);
    expect(receipt.purchaseDate.day, 29);

    // Exactly the 6 real groceries — no footer / payment junk.
    expect(receipt.items.length, 6);
    final names = receipt.items.map((i) => i.normalizedName).toSet();
    expect(names, containsAll(<String>['Lemon', 'Yellow Onions', 'Mango']));
    expect(names.any((n) => n.contains('Corn')), isTrue);
    expect(names.any((n) => n.contains('Potato')), isTrue);
    expect(names.any((n) => n.contains('Tomato')), isTrue);

    // Footer words never leak in as items.
    for (final bad in ['Card', 'Ref', 'Auth', 'Cad', 'Validation', 'Kingsway',
        'Kg', 'Tare', 'Gross', 'Mrj']) {
      expect(pick(receipt.items, bad), isNull, reason: '"$bad" leaked as an item');
    }

    // Weight continuation attached to the onions, not the lemon.
    final onions =
        receipt.items.firstWhere((i) => i.normalizedName == 'Yellow Onions');
    expect(onions.quantity, 275);
    expect(onions.unit, 'g');
    expect(onions.price, closeTo(1.81, 0.001));

    final mango = receipt.items.firstWhere((i) => i.normalizedName == 'Mango');
    expect(mango.quantity, 3);
  });

  test('handles messy OCR: split price lines + digit/letter confusion', () async {
    final messy = [
      'FRESHCO',
      '2891 MAIN ST',
      '',
      'BNN ORG',
      'l.28',
      'CHKN BRST BNLS',
      '    l2.93',
      'MLK 2%  4L',
      '6.49',
      'DOVE SOAP',
      '7.99',
      'EGGS LG l2PK',
      '4.79',
    ].join('\n');

    final (:receipt, hosted: _) = await ai.parseReceipt(ocrText: messy);
    final names = receipt.items.map((i) => i.normalizedName).toList();
    expect(names, contains('Bananas'));
    expect(names, contains('Chicken Breast'));
    expect(names, contains('2% Milk'));
    expect(names, contains('Large Eggs'));
    expect(pick(receipt.items, 'soap')?.isFood, isFalse);

    // The wrapped, garbled "l2.93" price was repaired and attached to chicken.
    final chicken =
        receipt.items.firstWhere((i) => i.normalizedName == 'Chicken Breast');
    expect(chicken.price, closeTo(12.93, 0.001));
  });
}
