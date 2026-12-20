import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/core/models/enums.dart';
import 'package:pantry_ai/core/models/inventory_item.dart';
import 'package:pantry_ai/features/assistant/stock_answer.dart';

void main() {
  InventoryItem saved(String name, double quantity, String unit) =>
      InventoryItem(
        id: '$name-$quantity-$unit',
        name: name,
        quantity: quantity,
        unit: unit,
        category: FoodCategory.values.first,
        storageLocation: StorageLocation.fridge,
        purchaseDate: DateTime(2026),
      );
  final lots = [
    saved('Scallions', 2, 'bunches'),
    saved(
      'Green onion',
      82,
      'g',
    ).copyWith(manualStatus: FreshnessStatus.expired),
    saved('Oat milk', 1, 'L'),
    saved('Milk', 0, 'L'),
    saved('Eggs', 3, 'piece'),
  ];
  test('produce groups use ingredient names and respect the current shelf', () {
    final items = [
      ...lots,
      saved('Baby spinach', 67, 'g'),
      saved('Apples', 4, 'piece'),
      saved('Carrot juice', 240, 'ml'),
      saved('Tomato sauce', 1, 'jar'),
      saved('Rice', 1, 'bag'),
      saved(
        'Carrots',
        98,
        'g',
      ).copyWith(storageLocation: StorageLocation.freezer),
    ];
    final veg = StockQuestion.parse('What vegetables are in my fridge?')!;
    final text = veg.answer(items);
    expect(text, contains('2 bunches'));
    expect(text, contains('67 g'));
    expect(text, contains('past date'));
    for (final name in [
      'Eggs',
      'Rice',
      'Apples',
      'Carrot juice',
      'Tomato sauce',
      '98 g',
    ]) {
      expect(text, isNot(contains(name)));
    }
    expect(veg.recipeSubject(items), isNull);
    expect(
      StockQuestion.forDate('When do they expire?', previous: veg),
      isNull,
    );
    final frozen = StockQuestion.parse(
      'How about the freezer?',
      previous: veg,
    )!;
    expect(frozen.answer(items), contains('98 g'));
    expect(frozen.answer(items), isNot(contains('Scallions')));
    expect(frozen.answer(lots), contains('couldn’t identify'));
    final fruit = StockQuestion.parse(
      'Which fruits do I have in there?',
      previous: veg,
    )!;
    expect(fruit.answer(items), contains('Apples'));
    expect(fruit.answer(items), isNot(contains('Eggs')));
    expect(StockQuestion.parse('Can I cook vegetables tonight?'), isNull);
  });

  test(
    'saved group queries use category labels without inventing quantities',
    () {
      final dairy = StockQuestion.parse('What dairy products do we have?')!;
      final items = [
        ...lots,
        saved('Yogurt', 1, 'pot').copyWith(category: FoodCategory.dairy),
      ];
      expect(dairy.answer(items), contains('Yogurt'));
      expect(dairy.answer(items), isNot(contains('Oat milk')));
      expect(dairy.answer(lots), contains('under Dairy'));
      expect(
        StockQuestion.parse(
          'Which snacks do we have in the pantry?',
        )!.answer(lots),
        contains('under Snacks'),
      );
    },
  );

  test('a saved date and another shelf keep the same product', () {
    final item = StockQuestion.parse('Where do I have the oat milk stored?')!;
    final date = StockQuestion.forDate(
      'When is that oat milk due?',
      previous: item,
    )!;
    expect(date.dates(lots), contains('No saved date'));
    expect(
      StockQuestion.forDate('Which date is saved for my oat milk?')!.food,
      'oat milk',
    );
    final other = StockQuestion.parse(
      'Is any of it in the freezer?',
      previous: date,
    )!;
    expect(other.food, 'oat milk');
    expect(other.location, StorageLocation.freezer);
    expect(other.answer(lots), contains('couldn’t find'));
    final remaining = StockQuestion.parse(
      'What else do we have in the fridge?',
      previous: item,
    )!;
    expect(remaining.answer(lots), isNot(contains('Oat milk')));
    expect(remaining.answer(lots), contains('Eggs'));
    expect(
      StockQuestion.parse('How much oat milk is at home then?')!.food,
      'oat milk',
    );
  });

  test('saved location checks respect the shelf and the last subject', () {
    final item = StockQuestion.parse('Are our eggs kept in the fridge?')!;
    expect(item.answer(lots), contains('3 pieces'));
    final other = StockQuestion.parse(
      'Are they stored in our pantry?',
      previous: item,
    )!;
    expect(other.answer(lots), contains('couldn’t find'));
    final rest = StockQuestion.parse(
      'What else is there in the refrigerator?',
      previous: item,
    )!;
    expect(rest.answer(lots), contains('Oat milk'));
    expect(rest.answer(lots), isNot(contains('Eggs')));
    expect(
      StockQuestion.parse(
        'Is our oat milk saved in the freezer?',
      )!.answer(lots),
      contains('couldn’t find'),
    );
    final enough = StockQuestion.parse('Do I have enough eggs for tonight?')!;
    expect(enough.answer(lots), contains('3 pieces'));
    expect(enough.answer(lots), contains('can’t confirm'));
    final misplaced = StockQuestion.parse(
      'Is there enough oat milk in our cupboard for tonight?',
    )!;
    expect(misplaced.answer(lots), contains('couldn’t find'));
    expect(
      StockQuestion.parse('Do we have any eggs stored in the fridge?')!.food,
      'eggs',
    );
    expect(
      StockQuestion.forDate('Tell me the package date for my eggs.')!.food,
      'eggs',
    );
    expect(StockQuestion.parse('Should eggs be kept in the fridge?'), isNull);
    expect(StockQuestion.parse('Is it safe stored in the fridge?'), isNull);
    expect(StockQuestion.parse('Do I have enough eggs for two?'), isNull);
  });

  test('list questions keep modifiers and never add items', () {
    expect(
      shoppingAnswer("Show me what's on my list today.", () => []),
      contains('nothing left'),
    );
    for (final q in [
      'Do we still have oat milk on our list?',
      'What about the oat milk on that list?',
      'Are there eggs on our shopping list at least?',
    ]) {
      expect(shoppingAnswer(q, () => []), contains('don’t see'), reason: q);
    }
    expect(shoppingAnswer('Add eggs to my list.', () => []), isNull);
  });

  test('welcome uses a specific catalog item with current priority', () {
    final rice = saved('Brown rice', 1, 'bag');
    final tomatoes = saved(
      'Tomates',
      3,
      'piece',
    ).copyWith(manualStatus: FreshnessStatus.useSoon);
    final unknown = saved('Order private reference', 1, 'unit');
    expect(StockQuestion.example([unknown, lots[1], lots[3]]), isNull);
    expect(
      StockQuestion.example([unknown, rice]),
      'Where did I put the brown rice?',
    );
    expect(
      StockQuestion.example([rice, tomatoes]),
      'Where did I put the tomatoes?',
    );
    expect(
      StockQuestion.example([
        rice,
        tomatoes.copyWith(manualStatus: FreshnessStatus.expired),
      ]),
      'Where did I put the brown rice?',
    );
  });

  test('a location reference needs a shelf and never replaces a named one', () {
    const q = 'Do we have any eggs in there?';
    expect(StockQuestion.parse(q), isNull);
    final pantry = StockQuestion.parse("How much rice I've got in my pantry?");
    expect(pantry?.location, StorageLocation.pantry);
    final scoped = StockQuestion.parse(q, previous: pantry);
    expect(scoped?.food, 'eggs');
    expect(scoped?.location, StorageLocation.pantry);
    expect(scoped?.answer(lots), contains('couldn’t find'));
    final fridge = StockQuestion.parse('And in the fridge?', previous: scoped);
    expect(fridge?.answer(lots), contains('Eggs · 3 pieces'));
    expect(
      StockQuestion.forDate('Was that estimated?', previous: fridge),
      same(fridge),
    );
    expect(StockQuestion.forDate('Was that estimated?'), isNull);
  });

  test('check a named shelf before concluding an item is missing', () {
    for (final q in [
      'Are the eggs already in our fridge?',
      'Are those eggs already in the refrigerator?',
      'Could you check that fridge for some eggs?',
      'How many eggs can you find in my refrigerator?',
      'How about those eggs, have we got any?',
      'And are we out of eggs?',
    ]) {
      final check = StockQuestion.parse(q)!;
      expect(check.food, 'eggs', reason: q);
      expect(check.answer(lots), contains('Eggs · 3 pieces'), reason: q);
    }
    final eggs = StockQuestion.parse('Check the refrigerator for eggs')!;
    final counter = StockQuestion.parse('And on the counter?', previous: eggs)!;
    expect(counter.answer(lots), contains('on the counter'));
    expect(counter.answer(lots), isNot(contains('3 pieces')));
    final pair = StockQuestion.parse('Check my fridge for eggs and rice')!;
    expect(pair.answer(lots), contains('Eggs · 3 pieces'));
    expect(pair.answer(lots), contains('for rice in the fridge'));
    expect(
      StockQuestion.forDate('When do they expire?', previous: pair),
      isNull,
    );
    expect(StockQuestion.parse('Check the freezer for a recipe'), isNull);
  });

  test('separate lots retain their units and past dates', () {
    final reply = StockQuestion.parse('Do we have green onions?')!.answer(lots);
    expect(reply, contains('Scallions · 2 bunches · Fridge'));
    expect(reply, contains('Green onion · 82 g · Fridge · past date'));
    expect(reply, isNot(contains('Oat milk')));
  });

  test('a repeated food pairs each amount with its own date source', () {
    final question = StockQuestion.parse('Where did I put the tomatoes?')!;
    final first = saved('Tomatoes', 3, 'piece').copyWith(
      packageDate: DateTime(2040, 5, 9),
      estimatedExpirationDate: DateTime(2040, 5, 12),
    );
    final second = saved(
      'Tomatoes',
      400,
      'g',
    ).copyWith(estimatedExpirationDate: DateTime(2040, 5, 7));
    final third = saved(
      'Tomatoes',
      1,
      'bag',
    ).copyWith(quantityKnown: false, storageLocation: StorageLocation.counter);
    final items = [first, second, third];
    final reply = question.answer(items);
    expect(reply, contains('3 pieces · Fridge\nPackage date · May 9, 2040'));
    expect(reply, contains('400 g · Fridge\nEstimated date · May 7, 2040'));
    expect(reply, contains('Amount unknown · Counter\nNo saved date'));
    expect(reply, isNot(contains('1 bag')));
    expect(reply, isNot(contains('May 12')));
    expect(reply, contains('A date alone'));
    final follow = StockQuestion.forDate(
      'Was that estimated?',
      previous: question,
    )!;
    expect(reply, endsWith(follow.dates(items)));
    final edited = follow.dates([first.copyWith(packageDate: null), third]);
    expect(edited, contains('Estimated date · May 12, 2040'));
    expect(edited, isNot(contains('400 g')));
    expect(question.answer([first]), isNot(contains('Package date')));
  });

  test('a long list of purchases stays bounded without merging units', () {
    final q = StockQuestion.parse('How much rice is left?')!;
    final entries = [
      for (var n = 1; n <= 8; n++) saved('Rice', n.toDouble(), 'g'),
    ];
    final reply = q.answer(entries);
    expect('No saved date'.allMatches(reply), hasLength(6));
    expect(reply, isNot(contains('7 g')));
    expect(reply, contains('remaining entries'));
    expect(reply, isNot(contains('36 g')));
  });

  test('alternate names retain the exact saved labels and units', () {
    final request = StockQuestion.parse(
      "Can you tell me if we've got any spring onions left?",
    )!;
    final text = request.answer([...lots, saved('Yellow onions', 5, 'piece')]);
    expect(text, contains('Scallions · 2 bunches'));
    expect(text, contains('Green onion · 82 g'));
    expect(text, isNot(contains('Yellow onions')));
    expect(
      StockQuestion.forDate(
        'Have we logged an expiry date for them?',
        previous: request,
      ),
      same(request),
    );
    expect(StockQuestion.forDate('What was printed on the pack?'), isNull);
    expect(
      StockQuestion.forDate(
        'What was printed on that pack again?',
        previous: request,
      ),
      same(request),
    );
    final pair = StockQuestion.parse(
      'Do we have rice and spring onions as well?',
    )!;
    expect(pair.answer(lots), contains('Scallions · 2 bunches'));
    expect(pair.answer(lots), contains('Green onion · 82 g'));
    expect(pair.answer(lots), contains('for rice'));
    expect(
      StockQuestion.parse('How about in the pantry?', previous: pair),
      isNull,
    );
  });

  test('an overview is limited to the named shelf and saved positive lots', () {
    final rice = saved(
      'Rice',
      3,
      'kg',
    ).copyWith(storageLocation: StorageLocation.pantry);
    final foods = [...lots, rice];
    final pantry = StockQuestion.parse(
      'What’s in the cupboard right now?',
    )!.answer(foods);
    expect(pantry, contains('Rice · 3 kg · Pantry'));
    expect(pantry, isNot(contains('Eggs')));
    final fridge = StockQuestion.parse(
      'What do we have left in our refrigerator?',
    )!.answer(foods);
    expect(fridge, contains('Green onion · 82 g · Fridge · past date'));
    expect(fridge, isNot(contains('Rice')));
    expect(fridge, isNot(contains('0 L')));
    expect(
      StockQuestion.parse('What’s left in my freezer?')!.answer(foods),
      contains('couldn’t find any saved groceries'),
    );
  });

  test('out-of-stock and location questions only report saved records', () {
    for (final question in [
      'Are we out of eggs?',
      'Where did I put the eggs?',
      'Are our eggs in the refrigerator?',
      'How many of the eggs are left?',
      'Do I have my eggs on hand?',
      'Where are my eggs stored?',
      'Hi Frigo, where do we keep the eggs?',
      'Please check if we have eggs.',
      'Could you check whether we still have eggs?',
      'How many eggs do I have on hand?',
      'Do I need more eggs or do I have any left?',
    ]) {
      expect(
        StockQuestion.parse(question)?.answer(lots),
        contains('Eggs · 3 pieces · Fridge'),
        reason: question,
      );
    }
    expect(
      StockQuestion.parse('Am I out of butter?')!.answer(lots),
      contains('couldn’t find'),
    );
  });

  test(
    'a shelf overview can lead to an item, a date and a change of shelf',
    () {
      final overview = StockQuestion.parse(
        'Would you tell me what’s left in our refrigerator today?',
      );
      expect(overview?.location, StorageLocation.fridge);
      final item = StockQuestion.parse(
        'Does it contain any scallions?',
        previous: overview,
      );
      expect(item?.answer(lots), contains('Scallions · 2 bunches'));
      final date = StockQuestion.forDate(
        'Do we have a use by date for them?',
        previous: item,
      );
      expect(date, same(item));
      final moved = StockQuestion.parse(
        'How about the pantry instead?',
        previous: date,
      );
      expect(moved?.food, 'scallions');
      expect(moved?.location, StorageLocation.pantry);
      expect(moved?.answer(lots), contains('couldn’t find'));
      expect(StockQuestion.parse('What about the cupboard instead?'), isNull);
      expect(
        StockQuestion.parse(
          'How about the freezer instead of eggs?',
          previous: date,
        ),
        isNull,
      );
    },
  );

  test('an overview scopes the next named item and never assumes a food', () {
    final overview = StockQuestion.parse('Hi, what is in my freezer?');
    final q = StockQuestion.parse(
      'Does that include eggs?',
      previous: overview,
    );
    expect(q?.answer(lots), contains('couldn’t find'));
    expect(
      StockQuestion.parse(
        'Do we have any in our fridge?',
        previous: q,
      )?.answer(lots),
      contains('Eggs · 3 pieces'),
    );
    expect(
      StockQuestion.parse('Is there any in the fridge?', previous: overview),
      isNull,
    );
    expect(StockQuestion.parse('Does that include eggs?'), isNull);
    expect(
      StockQuestion.parse(
        'Do those include milk and eggs?',
        previous: overview,
      ),
      isNull,
    );
    expect(
      StockQuestion.forDate('Do we know when they expire?', previous: q),
      same(q),
    );
    expect(StockQuestion.forDate('Read the use-by date on them.'), isNull);
  });

  test(
    'removing a determiner never drops the variety or the rest of the question',
    () {
      expect(
        StockQuestion.parse('Do I have the oat milk?')?.answer(lots),
        contains('Oat milk'),
      );
      expect(
        StockQuestion.parse('Do I have the almond milk?')?.answer(lots),
        contains('couldn’t find'),
      );
      expect(StockQuestion.parse('Are our eggs safe in the fridge?'), isNull);
      expect(StockQuestion.parse('How many of the eggs should I eat?'), isNull);
    },
  );

  test(
    'broad questions find saved varieties while specific names remain strict',
    () {
      final purchases = [
        saved('Whole Milk', 1, 'L'),
        saved('Oat Milk', 2, 'L'),
        saved('Baby Spinach', 200, 'g'),
        saved('Brown Rice', 1, 'kg'),
        saved('Greek Yogurt', 500, 'g'),
        saved('Rice Vinegar', 100, 'mL'),
      ];
      for (final (food, detail) in [
        ('milk', 'Whole Milk · 1 L'),
        ('rice', 'Brown Rice · 1 kg'),
        ('spinach', 'Baby Spinach · 200 g'),
        ('yogurt', 'Greek Yogurt · 500 g'),
      ]) {
        final reply = StockQuestion.parse(
          'Do I have $food?',
        )!.answer(purchases);
        expect(reply, contains(detail));
        expect(reply, isNot(contains('Oat Milk')));
        expect(reply, isNot(contains('Rice Vinegar')));
      }
      for (final food in [
        'almond milk',
        'white rice',
        'skim milk',
        'rice milk',
      ]) {
        expect(
          StockQuestion.parse('Do I have $food?')!.answer(purchases),
          contains('couldn’t find'),
        );
      }
      expect(
        StockQuestion.parse(
          'Do I have whole milk?',
        )!.answer([saved('Milk', 1, 'L')]),
        contains('couldn’t find'),
      );
      expect(
        savedDateAnswer('When does my milk expire?', () => purchases)?.text,
        contains('Whole Milk'),
      );
    },
  );
  test('package questions distinguish the product from its container', () {
    final milk = saved(
      'Oat milk',
      1,
      'L',
    ).copyWith(estimatedExpirationDate: DateTime(2040, 2, 14));
    final carton = lots.last.copyWith(packageDate: DateTime(2040, 5, 4));
    final stock = [milk, carton];
    final egg = savedDateAnswer('What date is on my egg box?', () => stock)!;
    expect(egg.text, contains('Package date · May 4, 2040'));
    for (final text in [
      'Did that date come off the box?',
      'Was that date copied from the label?',
      'Has that been read off the carton?',
      'Is this based on the label or is it an estimate?',
      'What is their printed best-before date?',
    ]) {
      expect(StockQuestion.forDate(text), isNull);
      final follow = StockQuestion.forDate(text, previous: egg.subject);
      expect(follow?.dates(stock), contains('Package date · May 4, 2040'));
      expect(follow?.dates([milk]), contains('couldn’t find'));
    }
    expect(
      StockQuestion.forDate(
        'Does that date come from the package?',
        previous: egg.subject,
      ),
      same(egg.subject),
    );
    for (final q in [
      'What date is printed on the oat milk carton?',
      'When will our oat milk go out of date?',
      'Do I have oat milk with a saved package date?',
      'Can you tell me when the oat milk is due to expire?',
      'Has our oat milk got a best-before date on it?',
      'What date have I got for the oat milk?',
      'Is there a use by date marked on my carton of oat milk?',
      'Was the oat milk given a date from the label or an estimate?',
    ]) {
      final reply = savedDateAnswer(q, () => stock);
      expect(reply?.text, contains('Estimated date · Feb 14, 2040'), reason: q);
      expect(reply?.text, isNot(contains('Package date')));
    }
    expect(
      savedDateAnswer(
        'What date is on my almond milk carton?',
        () => stock,
      )?.text,
      contains('couldn’t find'),
    );
    expect(StockQuestion.forDate('Is that date from the package?'), isNull);
  });

  test('nearest saved dates keep ties and never guess who entered them', () {
    final items = [
      saved('Eggs', 2, 'piece').copyWith(packageDate: DateTime(2041, 2, 5)),
      saved('Eggs', 4, 'piece').copyWith(packageDate: DateTime(2041, 2, 2)),
      saved(
        'Oat milk',
        1,
        'L',
      ).copyWith(estimatedExpirationDate: DateTime(2041, 2, 2, 12)),
      saved('Apples', 0, 'piece').copyWith(packageDate: DateTime(2041, 1, 6)),
      saved('Butter', 1, 'pack').copyWith(packageDate: DateTime(2010)),
      saved('Tomatoes', 1, 'pack'),
    ];
    String ask(String q) => savedDateAnswer(q, () => items)!.text;
    final first = ask('Which item has the nearest recorded expiry?');
    expect(first, contains('Package date · Feb 2, 2041'));
    expect(first, contains('Estimated date · Feb 2, 2041'));
    for (final absent in ['Butter', 'Apples', 'Tomatoes', 'Feb 5']) {
      expect(first, isNot(contains(absent)));
    }
    final eggs = ask('What is the earliest use-by among my cartons of eggs?');
    expect(eggs, contains('4 pieces'));
    expect(ask("What's the earliest use by for my eggs?"), eggs);
    expect(
      ask('I want to check when my carton of oat milk is due.'),
      contains('Estimated date'),
    );
    expect(
      ask(
        'I bought some eggs for lunch but I cannot remember if I saved a use by.',
      ),
      contains('Package date'),
    );
    expect(
      ask(
        'We have oat milk on our shopping list. When does our carton expire?',
      ),
      contains('Estimated date'),
    );
    expect(eggs, isNot(contains('2 pieces')));
    expect(
      ask('Did I type in the date on the carton of eggs myself?'),
      contains('can’t tell who'),
    );
    expect(
      ask('Is the date next to oat milk from a label or an estimate?'),
      contains('Estimated date'),
    );
    expect(
      ask(
        'I know the eggs are in my freezer but what date did I enter for them?',
      ),
      contains('couldn’t find'),
    );
  });

  test('no substitution or quantity guesses', () {
    expect(
      savedDateAnswer(
        'What’s the date on my box of oat milk?',
        () => lots,
      )?.text,
      contains('No saved date'),
    );
    expect(
      savedDateAnswer(
        'When does my carton of almond milk expire?',
        () => lots,
      )?.text,
      contains('couldn’t find'),
    );
    expect(
      savedDateAnswer('Is anything expiring soon?', () => lots)?.text,
      contains('No saved dates'),
    );
    for (final package in [
      'a bottle of juice',
      'a bag of kale',
      'two jars of jam',
    ]) {
      final answer = StockQuestion.parse(
        'Is there $package in the fridge?',
      )!.answer(lots);
      expect(answer, contains('couldn’t find'));
      expect(answer, isNot(contains(package)));
    }
    expect(
      StockQuestion.parse('Any milk left?')!.answer(lots),
      contains('couldn’t find'),
    );
    expect(
      StockQuestion.parse('Have we got any egg left?')!.answer(lots),
      contains('3 pieces'),
    );
    expect(
      StockQuestion.parse('Are there eggs in the pantry?')!.answer(lots),
      contains('couldn’t find'),
    );
  });
  test(
    'questions about risk, cooking or nutrients do not become stock checks',
    () {
      for (final question in [
        'Do I have enough milk for pancakes?',
        'Do I have food poisoning?',
        'Do I have high blood pressure?',
        'Is there any milk left out overnight?',
        'Is any chicken left safe to eat?',
        'Do I have an allergic reaction?',
        'How much fiber is left in broccoli?',
        'How many calories are left?',
        'Is there a recipe with rice?',
        'Is there any cooking involved?',
        'Is there any cooking required?',
        'I have a few eggs left.',
        'Is there milk on my shopping list?',
        'Do I have eggs and butter for pancakes?',
        'Do I have eggs and enough butter?',
        'Do I have eggs and food poisoning?',
        'Do I have eggs and butter and milk?',
        'Where should I store raw chicken?',
        'Are we out of time to cook this?',
        'What is safe in my pantry?',
      ]) {
        expect(StockQuestion.parse(question), isNull, reason: question);
      }
    },
  );
  test('a pair reports missing ingredients individually', () {
    final pair = StockQuestion.parse('Do I have eggs and butter?')!;
    expect(pair.answer(lots), contains('Eggs · 3 pieces'));
    expect(pair.answer(lots), contains('for butter'));
    expect(pair.followUp, isNull);
  });
}
