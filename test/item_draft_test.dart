import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/l10n/strings.dart';
import 'package:pantry_ai/core/models/enums.dart';
import 'package:pantry_ai/core/models/inventory_item.dart';
import 'package:pantry_ai/core/services/ai/mock_ai_service.dart';
import 'package:pantry_ai/core/services/expiration/expiration_estimator.dart';
import 'package:pantry_ai/core/services/notifications/notification_service.dart';
import 'package:pantry_ai/core/utils/formatting.dart';
import 'package:pantry_ai/features/inventory/item_draft.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('line totals keep zero distinct from clearing a price', () {
    expect(ItemDraft.linePrice('0', 2), 0);
    expect(ItemDraft.linePrice(' 2,49 ', 2), 2.49);
    expect(ItemDraft.linePrice('٢٫٤٩', 2), 2.49);
    expect(ItemDraft.linePrice('۳.۱۲۵', 3), 3.125);
    expect(ItemDraft.linePrice('2.5', 0), isNull);
    for (final input in ['', '-1', '1,234', '2.345', 'NaN', '1..2']) {
      expect(ItemDraft.linePrice(input, 2), isNull, reason: input);
    }
  });
  test('freezer edits check the prior date before replacing the estimate', () {
    final today = DateTime(2027, 1, 1, 23);
    final yesterday = DateTime(2026, 12, 31);
    final milk = InventoryItem(
      id: 'milk',
      name: 'Milk',
      category: FoodCategory.dairy,
      quantity: 1,
      unit: 'L',
      storageLocation: StorageLocation.fridge,
      purchaseDate: DateTime(2026, 12, 24),
      estimatedExpirationDate: yesterday,
    );
    final draft = ItemDraft(milk);
    expect(draft.pastDateBeforeFreezing(today, null), isNull);
    draft.chosenStorage = StorageLocation.freezer;
    expect(draft.pastDateBeforeFreezing(today, null), yesterday);
    expect(draft.pastDateBeforeFreezing(today, DateTime(2027, 1, 1)), isNull);
    expect(draft.pastDateBeforeFreezing(today, DateTime(2027, 1, 2)), isNull);
    final frozen = ItemDraft(
      milk.copyWith(storageLocation: StorageLocation.freezer),
    );
    expect(frozen.pastDateBeforeFreezing(today, yesterday), isNull);
    final added = ItemDraft(null)..chosenStorage = StorageLocation.freezer;
    expect(added.pastDateBeforeFreezing(today, yesterday), yesterday);
    expect(added.pastDateBeforeFreezing(today, null), isNull);
  });

  test('remaining quantity allows finishing or keeping the whole batch', () {
    expect(ItemDraft.remaining('3,75', 4), 3.75);
    expect(ItemDraft.remaining('٣٫٧٥', 4), 3.75);
    expect(ItemDraft.remaining('۰', 4), 0);
    expect(ItemDraft.remaining('4', 4), 4);
    expect(ItemDraft.amount('0'), isNull);
  });

  test('remaining quantity cannot increase stock or go negative', () {
    for (final invalid in ['4.01', '-1', '٥', 'NaN', '', '.', '1,2,3']) {
      expect(ItemDraft.remaining(invalid, 4), isNull);
    }
  });

  test(
    'mixed storage reminders count all items and preserve original names',
    () async {
      final food = InventoryItem(
        id: 'a',
        name: 'Baby Spinach',
        category: FoodCategory.produce,
        quantity: 1,
        unit: 'bag',
        storageLocation: StorageLocation.fridge,
        purchaseDate: DateTime.now(),
        manualStatus: FreshnessStatus.useSoon,
      );
      for (final lang in ['en', 'ar', 'es']) {
        final strings = await AppLocalizations.delegate.load(Locale(lang));
        final copy = NotificationCopy(strings);
        expect(copy.expirySummary([food]), contains('Baby Spinach'));
        expect(copy.expirySummary([food, food]), strings.fridgeReminder(2));
        expect(
          copy.expirySummary([
            food,
            food,
            food.copyWith(storageLocation: StorageLocation.counter),
          ]),
          strings.kitchenReminder(3),
        );
        expect(copy.cookIdea([]), strings.dinnerReminder);
        expect(copy.cookIdea([food]), contains('Baby Spinach'));
      }
    },
  );
  test(
    'frozen and past-estimate food stays out of use-soon reminders',
    () async {
      final copy = NotificationCopy(
        await AppLocalizations.delegate.load(const Locale('en')),
      );
      final now = DateTime.now();
      final food = InventoryItem(
        id: 'b',
        name: 'Spinach',
        category: FoodCategory.produce,
        quantity: 1,
        unit: 'bag',
        storageLocation: StorageLocation.fridge,
        purchaseDate: now,
        estimatedExpirationDate: now,
      );
      final excluded = [
        food.copyWith(storageLocation: StorageLocation.freezer),
        food.copyWith(
          estimatedExpirationDate: now.subtract(const Duration(days: 2)),
        ),
      ];
      expect(copy.expirySummary(excluded), isNull);
      expect(copy.cookIdea(excluded), isNot(contains('Spinach')));
      expect(copy.expirySummary([food]), contains('Spinach'));
    },
  );
  test(
    'a replacement name drops stale suggestions without rewriting the label',
    () {
      final draft = ItemDraft(null)..rename('  Baby spinach  ');
      expect(draft.name, 'Baby spinach');
      expect(draft.category, FoodCategory.produce);
      expect(draft.storage, StorageLocation.fridge);
      draft.rename('Za');
      expect(draft.category, FoodCategory.other);
      expect(draft.storage, StorageLocation.pantry);
      expect(draft.unit, 'piece');
    },
  );
  test('translated groceries retain the typed name and the same defaults', () {
    final start = DateTime(2026, 1, 1);
    for (final names in [
      ['Milk', 'Leche', 'حَلِيب'],
      ['Chicken Breast', 'Pechuga de pollo', 'صدر دجاج'],
      ['Rice', 'Arroz', 'رز'],
      ['Spinach', 'Espinacas', 'سبانخ'],
      ['Salmon', 'Salmón', 'سلمون'],
      ['Bread', 'Pan', 'خبز'],
      ['Eggs', 'Huevos', 'بيض'],
      ['Avocado', 'Aguacate', 'أفوكادو'],
      ['Greek Yogurt', 'Yogur griego', 'زبادي يوناني'],
      ['Cheese', 'Queso', 'جبن'],
      ['Black Pepper', 'Pimienta', 'فلفل أسود'],
    ]) {
      final original = ItemDraft(null)..rename(names.first);
      expect(original.category, isNot(FoodCategory.other), reason: names.first);
      for (final name in names.skip(1)) {
        final draft = ItemDraft(null)..rename(name);
        expect(draft.name, name);
        expect(draft.category, original.category, reason: name);
        expect(draft.unit, original.unit, reason: name);
        expect(draft.storage, original.storage, reason: name);
        expect(draft.estimate(start), original.estimate(start), reason: name);
      }
    }
  });

  test('local receipt estimates use the same lookup after a rename', () async {
    final service = MockAiService(latency: Duration.zero);
    for (final label in ['Greek Yogurt', 'Yogur griego', 'زبادي يوناني']) {
      final estimate = await service.estimateShelfLife(
        productName: label,
        category: FoodCategory.dairy,
        purchaseDate: DateTime(2026),
        storage: StorageLocation.fridge,
      );
      expect(estimate.estimatedDays, 14, reason: label);
    }
    for (final name in ['Milk', 'حليب', 'Leche entera']) {
      final estimate = await service.estimateShelfLife(
        productName: name,
        category: FoodCategory.dairy,
        purchaseDate: DateTime(2026),
        storage: StorageLocation.fridge,
        opened: true,
      );
      expect(estimate.estimatedDays, 5, reason: name);
    }
  });

  test(
    'fresh eggplant and kale have matching produce estimates on both paths',
    () async {
      final start = DateTime(2026, 12, 19);
      final service = MockAiService(latency: Duration.zero);
      for (final (days, names) in [
        (
          3,
          ['Eggplant', 'Eggplants', 'Fresh aubergine', 'Berenjena', 'باذنجان'],
        ),
        (4, ['Kale', 'Baby kale', 'Col rizada', 'كرنب أجعد']),
      ]) {
        for (final name in names) {
          final draft = ItemDraft(null)..rename(name);
          expect(draft.category, FoodCategory.produce, reason: name);
          expect(draft.storage, StorageLocation.fridge, reason: name);
          expect(
            draft.estimate(start),
            DateTime(2026, 12, 19 + days),
            reason: name,
          );
          final scan = await service.estimateShelfLife(
            productName: name,
            category: draft.category,
            purchaseDate: start,
            storage: draft.storage,
          );
          expect(scan.estimatedDays, days, reason: name);
        }
      }
    },
  );
  test('egg estimates stay with eggs and sale labels do not become kale', () {
    final date = DateTime(2026, 12, 1);
    for (final name in ['Large eggs', 'Egg', 'بيض', 'Huevos']) {
      expect(
        (ItemDraft(null)..rename(name)).estimate(date),
        DateTime(2026, 12, 29),
      );
    }
    expect(
      (ItemDraft(null)..rename('Sale')).category,
      isNot(FoodCategory.produce),
    );
  });
  test('produce suggestions agree on manual and receipt entry', () async {
    final service = MockAiService(latency: Duration.zero);
    final date = DateTime(2026, 12, 19);
    for (final name in [
      'Baby Spinach',
      'Espinacas',
      'سبانخ',
      'Bananas',
      'Tomatoes',
      'Apples',
      'Avocado',
      'Carrots',
      'Garlic',
    ]) {
      final draft = ItemDraft(null)..rename(name);
      expect(draft.category, FoodCategory.produce, reason: name);
      final scan = await service.estimateShelfLife(
        productName: name,
        category: draft.category,
        purchaseDate: date,
        storage: draft.storage,
      );
      expect(
        draft.estimate(date),
        DateTime(2026, 12, 19 + scan.estimatedDays),
        reason: name,
      );
    }
    expect(
      (ItemDraft(null)..rename('Espinacas')).estimate(date),
      DateTime(2026, 12, 23),
    );
  });

  test('cooked rice is chilled and flagged today across entry paths', () async {
    final service = MockAiService(latency: Duration.zero);
    final date = DateTime(2026, 12, 19, 20);
    for (final name in [
      'Cooked rice',
      'Leftover brown rice',
      'Steamed rice',
      'Arroz cocido',
      'Arroz integral hervido',
      'أرز مطبوخ',
      'رز بسمتي مسلوق',
      'بقايا الأرز',
    ]) {
      final draft = ItemDraft(null)..rename(name);
      expect(draft.storage, StorageLocation.fridge, reason: name);
      expect(draft.unit, 'cup');
      expect(draft.estimate(date), DateTime(2026, 12, 19));
      for (final storage in [
        StorageLocation.fridge,
        StorageLocation.pantry,
        StorageLocation.counter,
      ]) {
        final scan = await service.estimateShelfLife(
          productName: name,
          category: draft.category,
          purchaseDate: date,
          storage: storage,
        );
        expect(scan.estimatedDays, 0, reason: name);
      }
    }
    for (final name in [
      'Uncooked rice',
      'Brown rice',
      'Rice',
      'Basmati rice',
    ]) {
      final dry = ItemDraft(null)..rename(name);
      expect(dry.storage, StorageLocation.pantry, reason: name);
      expect(dry.unit, 'kg');
    }
    final result = await service.parseReceipt(
      ocrText: 'GROCERY\nCOOKED RICE 3.49\nBROWN RICE 5.99\nTOTAL 9.48',
    );
    expect(result.receipt.items.map((i) => i.effectiveStorage), [
      StorageLocation.fridge,
      StorageLocation.pantry,
    ]);
  });

  test('plant drinks retain their source and never default to dairy', () async {
    final service = MockAiService(latency: Duration.zero);
    final today = DateTime(2026, 12, 19);
    for (final name in [
      'Oat milk',
      'Oatmilk',
      'SOY MILK',
      'Almond milk',
      'Rice milk',
      'Bebida de avena',
      'Leche de almendras',
      'حليب اللوز',
      'حليب الشوفان',
      'حليب الصويا',
    ]) {
      final item = ItemDraft(null)..rename(name);
      expect(item.category, FoodCategory.drinks, reason: name);
      expect(item.storage, StorageLocation.fridge);
      expect(item.unit, 'L');
      final scan = await service.estimateShelfLife(
        productName: name,
        category: item.category,
        purchaseDate: today,
        storage: item.storage,
      );
      expect(scan.estimatedDays, 7);
      expect(item.estimate(today), DateTime(2026, 12, 26));
      item.chosenStorage = StorageLocation.pantry;
      expect(item.estimate(today), today);
    }
    final read = await service.parseReceipt(
      ocrText:
          'GROCERY\nOAT MLK 2.50\nSOY MILK 3.00\nALMOND MILK 4.99\nTOTAL 10.49',
    );
    expect(read.receipt.items.map((i) => i.normalizedName), [
      'Oat Milk',
      'Soy Milk',
      'Almond Milk',
    ]);
    expect(
      read.receipt.items.every((i) => i.category == FoodCategory.drinks),
      isTrue,
    );
    expect((ItemDraft(null)..rename('Milk')).category, FoodCategory.dairy);
    expect((ItemDraft(null)..rename('Oats')).category, FoodCategory.grains);
  });

  test(
    'ground meat gets chilled defaults without inventing a species',
    () async {
      final service = MockAiService(latency: Duration.zero);
      final now = DateTime(2026, 12, 30);
      for (final name in [
        'Ground meat',
        'Minced beef',
        'Ground lamb',
        'Carne molida',
        'Carne picada de ternera',
        'لحم مفروم',
        'لَحْم بَقَري مَفْروم',
        'لحمة مفرومة',
        'دجاج مفروم',
      ]) {
        final draft = ItemDraft(null)..rename(name);
        expect(draft.name, name);
        expect(draft.category, FoodCategory.meat, reason: name);
        expect(draft.storage, StorageLocation.fridge, reason: name);
        expect(draft.estimate(now), DateTime(2027));
        final scan = await service.estimateShelfLife(
          productName: name,
          category: draft.category,
          storage: draft.storage,
          purchaseDate: now,
        );
        expect(scan.estimatedDays, 2);
        draft.chosenStorage = StorageLocation.pantry;
        expect(draft.estimate(now), isNull);
      }
      final receipt = await service.parseReceipt(
        ocrText: 'GROCERY\nCARNE MOLIDA 3.50\nMINCED BEEF 4.50\nTOTAL 8.00',
      );
      expect(receipt.receipt.items.map((r) => r.normalizedName), [
        'Ground Meat',
        'Ground Beef',
      ]);
      expect(
        (ItemDraft(null)..rename('Ground coffee')).category,
        isNot(FoodCategory.meat),
      );
    },
  );

  test('room temperature meat has no automatic date, even on edit', () async {
    final service = MockAiService(latency: Duration.zero);
    final now = DateTime(2026, 12, 19);
    for (final name in ['Chicken thighs', 'Pechuga de pollo', 'سلمون']) {
      final draft = ItemDraft(null)..rename(name);
      final old = InventoryItem(
        id: 'cold',
        name: name,
        category: draft.category,
        storageLocation: StorageLocation.fridge,
        quantity: 1,
        unit: draft.unit,
        purchaseDate: now,
        estimatedExpirationDate: draft.estimate(now),
      );
      expect(old.trackedDate, isNotNull);
      for (final location in [
        StorageLocation.pantry,
        StorageLocation.counter,
      ]) {
        final edit = ItemDraft(old)..chosenStorage = location;
        expect(edit.unchilledMeat, isTrue, reason: name);
        expect(edit.estimate(now), isNull);
        final moved = old.copyWith(
          storageLocation: location,
          estimatedExpirationDate: edit.estimate(now),
        );
        expect(InventoryItem.fromJson(moved.toJson()).trackedDate, isNull);
        expect(old.copyWith(quantity: 2).trackedDate, old.trackedDate);
        expect(
          (await service.estimateShelfLife(
            productName: name,
            category: draft.category,
            purchaseDate: now,
            storage: location,
          )).estimatedDays,
          0,
        );
      }
    }
    expect((ItemDraft(null)..rename('Canned tuna')).estimate(now), isNull);
    expect((ItemDraft(null)..rename('Rice')).estimate(now), isNotNull);
  });

  test(
    'chilled meat uses the same dates for receipts and manual entry',
    () async {
      final service = MockAiService(latency: Duration.zero);
      final start = DateTime(2026, 12, 30);
      for (final (name, days) in [
        ('Boneless Chicken Thighs', 2),
        ('Chicken Drumsticks', 2),
        ('Whole Chicken', 2),
        ('Breakfast Sausage', 2),
        ('Sliced Ham', 3),
        ('Rotisserie Chicken', 3),
        ('Bacon', 7),
        ('Beef Steak', 4),
        ('Pork Chops', 3),
        ('Bacon wrapped chicken', 2),
      ]) {
        final food = ItemDraft(null)..rename(name);
        expect(food.category, FoodCategory.meat, reason: name);
        expect(food.storage, StorageLocation.fridge, reason: name);
        expect(
          food.estimate(start),
          DateTime(2026, 12, 30 + days),
          reason: name,
        );
        final scanned = await service.estimateShelfLife(
          productName: name,
          category: food.category,
          storage: food.storage,
          purchaseDate: start,
        );
        expect(scanned.estimatedDays, days, reason: name);
      }
    },
  );

  test(
    'whole cuts and generic meat keep distinct names and cold defaults',
    () async {
      final service = MockAiService(latency: Duration.zero);
      final start = DateTime(2026, 12, 19);
      for (final (label, days) in [
        ('Carne de res', 2),
        ('لَحْم بَقَري', 2),
        ('لحم عجل', 2),
        ('Filete de ternera', 4),
        ('Filete de res', 4),
        ('ستيك بقري', 4),
        ('Carne de cerdo', 2),
        ('Cordero', 2),
        ('لحم ضأن', 2),
        ('Meat', 2),
      ]) {
        final item = ItemDraft(null)..rename(label);
        expect(item.name, label);
        expect(item.storage, StorageLocation.fridge, reason: label);
        expect(item.unit, 'package', reason: label);
        expect(
          item.estimate(start),
          DateTime(2026, 12, 19 + days),
          reason: label,
        );
        final scan = await service.estimateShelfLife(
          productName: label,
          category: item.category,
          storage: item.storage,
          purchaseDate: start,
        );
        expect(scan.estimatedDays, days);
      }
      final receipt = await service.parseReceipt(
        ocrText:
            'GROCERY\nCARNE DE RES 4.90\nFILETE DE TERNERA 5.10\nGROUND BEEF 7.00\nROUND 0.01\nTOTAL 17.01',
      );
      expect(receipt.receipt.items.map((i) => i.normalizedName), [
        'Beef',
        'Veal Steak',
        'Ground Beef',
      ]);
    },
  );

  test('small measurement units need a known amount', () {
    for (final name in [
      'Butter',
      'Mantequilla',
      'زبدة',
      'Yogur griego',
      'Sour cream',
      'Spaghetti',
      'Rolled oats',
      'Heavy cream',
    ]) {
      final item = ItemDraft(null)..rename(name);
      expect(item.unit, 'package', reason: name);
      item.chosenUnit = 'g';
      expect(item.unit, 'g');
    }
    final original = InventoryItem(
      id: 'cream',
      name: 'Cream',
      category: FoodCategory.dairy,
      quantity: 250,
      unit: 'mL',
      storageLocation: StorageLocation.fridge,
      purchaseDate: DateTime(2026),
    );
    final edit = ItemDraft(original)..rename('Heavy cream');
    expect(edit.unit, 'mL');
    edit.rename('Greek yogurt');
    expect(edit.unit, 'package');
    final weighed = ItemDraft(original.copyWith(unit: 'g'))..rename('Butter');
    expect(weighed.unit, 'g');
    expect((ItemDraft(null)..rename('Milk')).unit, 'L');
  });

  test('coconut milk drinks and cans stay distinct from dairy', () async {
    final now = DateTime(2026, 12, 19);
    for (final name in ['Coconut Milk', 'Leche de coco', 'حليب جوز الهند']) {
      final drink = ItemDraft(null)..rename(name);
      expect(drink.category, FoodCategory.drinks, reason: name);
      expect(drink.storage, StorageLocation.fridge);
      expect(drink.unit, 'L');
      expect(drink.estimate(now), DateTime(2026, 12, 26));
    }
    for (final name in [
      'Canned Coconut Milk',
      'Leche de coco en lata',
      'حليب جوز الهند المعلب',
    ]) {
      final can = ItemDraft(null)..rename(name);
      expect(can.category, FoodCategory.pantry, reason: name);
      expect(can.unit, 'can');
      expect(can.estimate(now), isNull);
    }
    final result = await MockAiService(latency: Duration.zero).parseReceipt(
      ocrText:
          'GROCERY\nCOCONUT MILK 1L 4.00\nCANNED COCONUT MILK 2.50\nTOTAL 6.50',
    );
    expect(result.receipt.items.map((row) => row.normalizedName), [
      'Coconut Milk',
      'Canned Coconut Milk',
    ]);
    expect(result.receipt.items.map((row) => row.unit), ['L', 'can']);
  });

  test(
    'protein cans use the printed date and keep storage directions',
    () async {
      final service = MockAiService(latency: Duration.zero);
      for (final name in [
        'Canned Salmon',
        'Salmón en lata',
        'سلمون معلب',
        'Canned Chicken',
        'Pollo en conserva',
        'دجاج معلب',
        'Canned Tuna',
      ]) {
        final draft = ItemDraft(null)..rename(name);
        expect(draft.unit, 'can', reason: name);
        expect(draft.storage, StorageLocation.pantry, reason: name);
        expect(draft.estimate(DateTime(2026)), isNull, reason: name);
      }
      final cold = ItemDraft(null)..rename('Canned salmon keep refrigerated');
      expect(cold.storage, StorageLocation.fridge);
      final result = await service.parseReceipt(
        ocrText: [
          'GROCERY',
          'CANNED SALMON KEEP REFRIGERATED 4.00',
          'CANNED CHICKEN 3.00',
          'SALMÓN EN LATA 4.00',
          'دجاج معلب 3.00',
          'FRESH SALMON 500G 7.00',
        ].join('\n'),
      );
      final rows = result.receipt.items;
      expect(rows.map((row) => row.normalizedName), [
        'Canned Salmon',
        'Canned Chicken',
        'Canned Salmon',
        'دجاج معلب',
        'Salmon',
      ]);
      expect(rows.first.effectiveStorage, StorageLocation.fridge);
      expect(rows[1].effectiveStorage, StorageLocation.pantry);
      expect(rows.take(4).every((row) => row.unit == 'can'), isTrue);
      expect(rows.last.category, FoodCategory.meat);
    },
  );

  test('fresh fish and explicitly canned tuna get distinct storage', () async {
    final service = MockAiService(latency: Duration.zero);
    final start = DateTime(2026, 12, 19);
    for (final name in [
      'Fish',
      'Fresh tuna',
      'Tuna steak',
      'Cod',
      'Pescado fresco',
      'Atún fresco',
      'Filete de pescado',
      'سمك',
      'سمك طازج',
      'تونة طازجة',
    ]) {
      final food = ItemDraft(null)..rename(name);
      expect(food.storage, StorageLocation.fridge, reason: name);
      expect(food.category, FoodCategory.meat, reason: name);
      expect(food.estimate(start), DateTime(2026, 12, 21));
      expect(food.unit, isNot('can'));
      final scan = await service.estimateShelfLife(
        productName: name,
        category: food.category,
        storage: food.storage,
        purchaseDate: start,
      );
      expect(scan.estimatedDays, 2);
    }
    for (final name in ['Canned Tuna', 'Atún en lata', 'تونة معلبة']) {
      final canned = ItemDraft(null)..rename(name);
      expect(canned.storage, StorageLocation.pantry, reason: name);
      expect(canned.unit, 'can');
    }
    final result = await service.parseReceipt(
      ocrText: 'GROCERY\nATÚN FRESCO 4.00\nCANNED TUNA 2.50\nTOTAL 6.50',
    );
    expect(result.receipt.items.map((item) => item.effectiveStorage), [
      StorageLocation.fridge,
      StorageLocation.pantry,
    ]);
  });

  test(
    'fresh meat defaults to a package without overwriting a known weight',
    () {
      for (final name in [
        'Chicken breast',
        'صدر دجاج',
        'Carne molida',
        'سمك',
        'Salmon',
      ]) {
        final draft = ItemDraft(null)..rename(name);
        expect(draft.unit, 'package', reason: name);
        draft.chosenUnit = 'g';
        draft.rename('Ground beef');
        expect(draft.unit, 'g');
      }
      final weighed = InventoryItem(
        id: 'weighed',
        name: 'Fish',
        category: FoodCategory.meat,
        storageLocation: StorageLocation.fridge,
        purchaseDate: DateTime(2026),
        quantity: 0.45,
        unit: 'kg',
      );
      final correction = ItemDraft(weighed);
      expect(correction.unit, 'kg');
      correction.rename('Salmon');
      expect(correction.unit, 'kg');
      expect((ItemDraft(null)..rename('Rotisserie chicken')).unit, 'piece');
      expect((ItemDraft(null)..rename('Canned tuna')).unit, 'can');
    },
  );

  test('a new refrigerated milk entry has the same date as a scan', () async {
    final service = MockAiService(latency: Duration.zero);
    final date = DateTime(2026, 12, 27, 18);
    for (final name in ['Milk', '2% Milk', 'Whole milk', 'Leche', 'حليب']) {
      final draft = ItemDraft(null)..rename(name);
      final scan = await service.estimateShelfLife(
        productName: name,
        category: draft.category,
        storage: draft.storage,
        purchaseDate: date,
      );
      expect(scan.estimatedDays, 7, reason: name);
      expect(draft.estimate(date), DateTime(2027, 1, 3), reason: name);
    }
  });
  test('room temperature milk never gets the refrigerator estimate', () async {
    final service = MockAiService(latency: Duration.zero);
    final date = DateTime(2026, 1, 1);
    for (final location in [StorageLocation.pantry, StorageLocation.counter]) {
      final draft = ItemDraft(null)
        ..rename('Milk')
        ..chosenStorage = location;
      expect(draft.estimate(date), date);
      final scan = await service.estimateShelfLife(
        productName: draft.name,
        category: draft.category,
        storage: location,
        purchaseDate: date,
      );
      expect(scan.estimatedDays, 0);
    }
  });

  test('a saved date survives a quantity edit when defaults change', () {
    final old = InventoryItem(
      id: 'old',
      name: 'Milk',
      category: FoodCategory.dairy,
      quantity: 1,
      unit: 'L',
      storageLocation: StorageLocation.fridge,
      purchaseDate: DateTime(2026),
      estimatedExpirationDate: DateTime(2026, 1, 10),
    );
    expect(
      ItemDraft(old).estimate(DateTime(2026, 1, 2)),
      old.estimatedExpirationDate,
    );
  });
  test(
    'estimates use local calendar dates through leap days and clock changes',
    () {
      for (final start in [
        DateTime(2028, 2, 27),
        DateTime(2026, 3, 7),
        DateTime(2026, 10, 24),
        DateTime(2026, 10, 31),
      ]) {
        final date = ExpirationEstimator.expirationDate(
          purchaseDate: start,
          estimatedDays: 2,
        );
        expect(date, DateTime(start.year, start.month, start.day + 2));
      }
    },
  );

  test('manual choices survive later name changes', () {
    final draft = ItemDraft(null)
      ..chosenUnit = 'jar'
      ..chosenCategory = FoodCategory.snacks
      ..chosenStorage = StorageLocation.counter
      ..rename('Milk');
    expect(draft.category, FoodCategory.snacks);
    expect(draft.storage, StorageLocation.counter);
    expect(draft.unit, 'jar');
    expect(draft.name, 'Milk');
  });
  test(
    'moving out of the freezer replaces the long estimate from purchase',
    () {
      final start = DateTime(2026, 1, 1);
      final frozen = InventoryItem(
        id: 'a',
        name: 'Milk',
        category: FoodCategory.dairy,
        unit: 'L',
        quantity: 1,
        storageLocation: StorageLocation.freezer,
        purchaseDate: start,
        estimatedExpirationDate: DateTime(2026, 5, 1),
      );
      final draft = ItemDraft(frozen);
      final today = DateTime(2026, 1, 3);
      expect(draft.estimate(today), frozen.estimatedExpirationDate);
      draft.chosenStorage = StorageLocation.fridge;
      expect(draft.estimate(today), DateTime(2026, 1, 8));
    },
  );
  test(
    'amounts accept decimal commas and reject nonpositive and invalid input',
    () {
      expect(ItemDraft.amount(' 0,25 '), .25);
      expect(ItemDraft.amount('.5'), .5);
      expect(ItemDraft.amount('١٫٥'), 1.5);
      expect(ItemDraft.amount('۰,۲۵'), .25);
      expect(ItemDraft.amount('١٫٢٫٣'), isNull);
      expect(ItemDraft.amount('٠'), isNull);
      for (final input in [
        '',
        '0',
        '-3',
        '.',
        'NaN',
        'Infinity',
        '1e999',
        '1,0.5',
      ]) {
        expect(ItemDraft.amount(input), isNull);
      }
      expect(Fmt.quantity(.25, 'bag'), '0.25 bag');
      expect(Fmt.quantity(.005, 'kg'), '0.005 kg');
      expect(Fmt.quantity(100, 'g'), '100 g');
      expect(Fmt.quantity(0, ''), '0');
    },
  );
}
