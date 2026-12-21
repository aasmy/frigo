import 'dart:math';

import '../../models/enums.dart';
import '../expiration/cooked_rice.dart';
import '../recipes/ingredients.dart';
import 'text_normalizer.dart';

/// One recognised grocery item and how it behaves in a kitchen.
class FoodEntry {
  const FoodEntry(
    this.name,
    this.category,
    this.unit,
    this.storage,
    this.shelfLifeDays,
    this.keywords,
  );

  final String name;
  final FoodCategory category;
  final String unit;
  final StorageLocation storage;
  final int shelfLifeDays;

  /// Lowercase match anchors; multi-word phrases score higher when fully hit.
  final List<String> keywords;
}

class FoodMatch {
  const FoodMatch(this.entry, this.confidence);
  final FoodEntry entry;
  final double confidence;
}

/// The mock "understanding" layer: recognise a real food from expanded receipt
/// tokens rather than echoing the raw text. A server LLM would replace this
/// method while keeping the same [FoodMatch] shape.
class FoodKnowledgeBase {
  const FoodKnowledgeBase._();

  // Refrigerator estimate for fresh milk. See the milk and dairy table at
  // https://food.unl.edu/free-resource/food-storage/
  static const refrigeratedMilkDays = 7;

  // Conservative date to check a chilled carton. Follow the label first.
  // https://www.silk.com/faqs/
  static const plantDrinkDays = 7;

  // Refrigerated produce estimates, in days.
  // https://publications.mgcafe.uky.edu/sites/publications.ca.uky.edu/files/fcs3595-recommended-food-storage-times.pdf
  static const eggplantDays = 3;
  // https://content.ces.ncsu.edu/kale
  static const kaleDays = 4;

  // Lower end of the refrigerated range for whole fruit. Match the
  // full label so a preserve or cherry tomato isn't treated as fresh fruit.
  // https://publications.mgcafe.uky.edu/sites/publications.ca.uky.edu/files/fcs3595-recommended-food-storage-times.pdf#page=6
  static const _fruit = [
    FoodEntry('Apricots', FoodCategory.produce, 'piece',
        StorageLocation.fridge, 3, ['apricot', 'apricots']),
    FoodEntry('Blackberries', FoodCategory.produce, 'package',
        StorageLocation.fridge, 2, ['blackberry', 'blackberries']),
    FoodEntry('Cranberries', FoodCategory.produce, 'package',
        StorageLocation.fridge, 7, ['cranberry', 'cranberries']),
    FoodEntry('Raspberries', FoodCategory.produce, 'package',
        StorageLocation.fridge, 2, ['raspberry', 'raspberries']),
    FoodEntry('Cherries', FoodCategory.produce, 'package',
        StorageLocation.fridge, 2, ['cherry', 'cherries']),
    FoodEntry('Grapefruit', FoodCategory.produce, 'piece',
        StorageLocation.fridge, 14, ['grapefruit', 'grapefruits']),
    FoodEntry('Kiwifruit', FoodCategory.produce, 'piece',
        StorageLocation.fridge, 6, ['kiwi', 'kiwis', 'kiwifruit']),
    FoodEntry('Green Kiwifruit', FoodCategory.produce, 'piece',
        StorageLocation.fridge, 6, ['green kiwi', 'green kiwifruit']),
    FoodEntry('Nectarines', FoodCategory.produce, 'piece',
        StorageLocation.fridge, 5, ['nectarine', 'nectarines']),
    FoodEntry('Pears', FoodCategory.produce, 'piece',
        StorageLocation.fridge, 5, ['pear', 'pears']),
    FoodEntry('Peaches', FoodCategory.produce, 'piece',
        StorageLocation.fridge, 2, ['peach', 'peaches']),
    FoodEntry('Yellow Peaches', FoodCategory.produce, 'piece',
        StorageLocation.fridge, 2, ['yellow peach', 'yellow peaches']),
    FoodEntry('Pineapple', FoodCategory.produce, 'piece',
        StorageLocation.fridge, 5, ['pineapple', 'pineapples']),
    FoodEntry('Plums', FoodCategory.produce, 'piece',
        StorageLocation.fridge, 5, ['plum', 'plums']),
    FoodEntry('Watermelon', FoodCategory.produce, 'piece',
        StorageLocation.fridge, 7, ['watermelon', 'watermelons']),
  ];
  static final _fruitByName = {
    for (final fruit in _fruit)
      for (final name in fruit.keywords) name: fruit,
  };
  static final _fruitPrefix = RegExp(r'^(?:(?:ripe|fresh|organic|whole|raw) )+');
  static final _fruitSize = RegExp(r' \d+ ?(?:g|kg|lb|lbs|oz|ct)$');

  // Only use the steak estimate when the cut is explicit.
  // https://www.foodsafety.gov/food-safety-charts/cold-food-storage-charts
  static int chilledProteinDays(String? key) =>
      key == 'beef steak' || key == 'veal steak' ? 4 : 2;

  /// Only for an unknown single word with a confirmed scale reading.
  /// Look for one consistent letter confusion in a long produce name.
  /// A tie or different substitutions leave the printed name unchanged.
  static FoodEntry? weighedProduce(String raw) {
    final word = raw.toLowerCase();
    if (!RegExp(r'^[a-z]{7,}$').hasMatch(word)) return null;
    FoodEntry? suggestion;
    for (final food in _foods) {
      if (food.category != FoodCategory.produce) continue;
      final name = food.name.toLowerCase();
      if (word.length != name.length || !name.startsWith(word.substring(0, 3))) {
        continue;
      }
      final differences = [
        for (var i = 3; i < name.length; i++)
          if (word[i] != name[i]) (word[i], name[i]),
      ];
      if (differences.isEmpty) return food;
      if (differences.length > 2 || differences.toSet().length != 1) continue;
      if (suggestion != null) return null;
      suggestion = food;
    }
    return suggestion;
  }

  static FoodMatch? recognise(List<String> expandedTokens) {
    if (expandedTokens.isEmpty) return null;
    final label = expandedTokens.join(' ');
    final fruit = _fruitByName[label
        .replaceFirst(_fruitPrefix, '')
        .replaceFirst(_fruitSize, '')];
    if (fruit != null) return FoodMatch(fruit, 0.95);
    final canned = cannedProteinKey(label);
    if (canned != null) {
      return FoodMatch(
        FoodEntry(ReceiptTextTools.titleCase(canned), FoodCategory.pantry,
            'can', StorageLocation.pantry, 0, [canned]),
        0.95,
      );
    }
    final protein = freshProteinKey(label);
    if (protein != null) {
      return FoodMatch(
        FoodEntry(ReceiptTextTools.titleCase(protein), FoodCategory.meat,
            'g', StorageLocation.fridge, chilledProteinDays(protein), [protein]),
        0.95,
      );
    }
    if (isCannedCoconutMilk(label)) {
      // The can's printed date replaces a generic milk estimate.
      return const FoodMatch(
        FoodEntry('Canned Coconut Milk', FoodCategory.pantry,
            'can', StorageLocation.pantry, 0, ['canned coconut milk']),
        0.95,
      );
    }
    final drink = plantDrink(label);
    if (drink != null) {
      return FoodMatch(
        FoodEntry(ReceiptTextTools.titleCase(drink), FoodCategory.drinks,
            'L', StorageLocation.fridge, plantDrinkDays, [drink]),
        0.95,
      );
    }
    if (isCookedRice(label)) {
      return const FoodMatch(
        FoodEntry('Cooked Rice', FoodCategory.grains, 'cup',
            StorageLocation.fridge, 0, ['cooked rice']),
        0.95,
      );
    }
    final tokens = expandedTokens.toSet();
    // These products share the same two words in a different order.
    if (RegExp(r'\bchocolate milk\b').hasMatch(label)) {
      return const FoodMatch(
        FoodEntry('Chocolate Milk', FoodCategory.dairy, 'L',
            StorageLocation.fridge, refrigeratedMilkDays, ['chocolate milk']),
        0.95,
      );
    }
    if (tokens.contains('beans') &&
        !tokens.any(const {'green', 'string', 'coffee', 'cocoa', 'vanilla'}.contains)) {
      for (final variety in ['black', 'kidney', 'pinto', 'white']) {
        if (tokens.contains(variety)) return _pantryBeans(tokens, variety);
      }
      return _pantryBeans(tokens, null);
    }

    FoodEntry? best;
    double bestScore = 0;
    int bestPhraseLen = 0;

    for (final entry in _foods) {
      double score = 0;
      int phraseLen = 0;
      for (final kw in entry.keywords) {
        final parts = kw.split(' ');
        // "Sale" on a receipt is one letter away from "kale".
        final hits = parts.where((p) => p == 'kale'
            ? tokens.contains(p)
            : ReceiptTextTools.fuzzyContains(tokens, p)).length;
        if (hits == parts.length) {
          score += 3.0 * parts.length;
          phraseLen = max(phraseLen, parts.length);
        } else if (hits > 0) {
          score += 0.8 * hits;
        }
      }
      if (score > bestScore ||
          (score == bestScore && phraseLen > bestPhraseLen)) {
        best = entry;
        bestScore = score;
        bestPhraseLen = phraseLen;
      }
    }

    if (best == null || bestScore < 2.4) return null;
    final confidence = (0.55 + bestScore * 0.055).clamp(0.5, 0.97).toDouble();
    return FoodMatch(best, confidence);
  }

  /// Fallback category guess when nothing in the KB matches.
  static FoodCategory guessCategory(Iterable<String> tokens) {
    bool has(List<String> xs) =>
        xs.any((x) => tokens.any((t) => t == x || t.contains(x)));
    if (has(['chicken', 'beef', 'pork', 'steak', 'sausage', 'bacon', 'turkey',
        'salmon', 'fish', 'shrimp', 'ham', 'meat', 'lamb'])) {
      return FoodCategory.meat;
    }
    if (has(['eggplant', 'aubergine'])) return FoodCategory.produce;
    if (has(['milk', 'cheese', 'yogurt', 'cream', 'butter', 'egg', 'margarine'])) {
      return FoodCategory.dairy;
    }
    if (has(['apple', 'banana', 'lettuce', 'tomato', 'onion', 'pepper', 'carrot',
        'fruit', 'vegetable', 'spinach', 'kale', 'cucumber', 'berry', 'grape',
        'lemon', 'lime', 'orange', 'potato', 'garlic', 'broccoli', 'celery',
        'avocado', 'mushroom'])) {
      return FoodCategory.produce;
    }
    if (has(['rice', 'pasta', 'bread', 'flour', 'oat', 'cereal', 'noodle',
        'tortilla', 'bagel', 'spaghetti'])) {
      return FoodCategory.grains;
    }
    if (has(['chip', 'cookie', 'cracker', 'candy', 'snack', 'granola', 'popcorn',
        'chocolate', 'pretzel'])) {
      return FoodCategory.snacks;
    }
    if (has(['frozen', 'pizza', 'nugget', 'fries'])) return FoodCategory.frozen;
    return FoodCategory.pantry;
  }

  static FoodMatch _pantryBeans(Set<String> tokens, String? variety) {
    final name = variety == null ? 'beans' : '$variety beans';
    final canned = tokens.any(const {'can', 'canned', 'tinned'}.contains);
    return FoodMatch(
      FoodEntry(ReceiptTextTools.titleCase(name), FoodCategory.pantry,
          canned ? 'can' : 'package', StorageLocation.pantry, 720, [name]),
      0.9,
    );
  }

  static const List<FoodEntry> _foods = [
    // ---- Meat & seafood ----
    // https://www.foodsafety.gov/food-safety-charts/cold-food-storage-charts
    FoodEntry('Chicken', FoodCategory.meat, 'g', StorageLocation.fridge, 2,
        ['chicken']),
    FoodEntry('Chicken Breast', FoodCategory.meat, 'g', StorageLocation.fridge, 2,
        ['chicken breast']),
    FoodEntry('Chicken Thighs', FoodCategory.meat, 'g',
        StorageLocation.fridge, 2, ['chicken thigh']),
    FoodEntry('Boneless Chicken Thighs', FoodCategory.meat, 'g',
        StorageLocation.fridge, 2, ['boneless chicken thigh', 'boneless thigh']),
    FoodEntry('Chicken Drumsticks', FoodCategory.meat, 'g', StorageLocation.fridge,
        2, ['chicken drumstick', 'drumstick']),
    FoodEntry('Whole Chicken', FoodCategory.meat, 'piece', StorageLocation.fridge,
        2, ['whole chicken']),
    FoodEntry('Rotisserie Chicken', FoodCategory.meat, 'piece',
        StorageLocation.fridge, 3, ['rotisserie chicken', 'rotisserie']),
    FoodEntry('Ground Beef', FoodCategory.meat, 'g', StorageLocation.fridge, 2,
        ['ground beef', 'lean ground', 'extra lean beef', 'medium ground beef']),
    FoodEntry('Beef Steak', FoodCategory.meat, 'g', StorageLocation.fridge, 4,
        ['beef steak', 'sirloin', 'ribeye', 'striploin']),
    FoodEntry('Pork Chops', FoodCategory.meat, 'g', StorageLocation.fridge, 3,
        ['pork chop', 'pork loin']),
    FoodEntry('Ground Pork', FoodCategory.meat, 'g', StorageLocation.fridge, 2,
        ['ground pork']),
    FoodEntry('Bacon', FoodCategory.meat, 'package', StorageLocation.fridge, 7,
        ['bacon']),
    FoodEntry('Breakfast Sausage', FoodCategory.meat, 'package',
        StorageLocation.fridge, 2, ['sausage']),
    FoodEntry('Sliced Ham', FoodCategory.meat, 'package', StorageLocation.fridge,
        3, ['ham']),
    FoodEntry('Turkey', FoodCategory.meat, 'g', StorageLocation.fridge, 2,
        ['turkey']),
    FoodEntry('Ground Turkey', FoodCategory.meat, 'g', StorageLocation.fridge, 2,
        ['ground turkey']),
    FoodEntry('Salmon', FoodCategory.meat, 'g', StorageLocation.fridge, 2,
        ['salmon']),
    FoodEntry('Salmon Fillet', FoodCategory.meat, 'g', StorageLocation.fridge, 2,
        ['salmon fillet']),
    FoodEntry('Salmon Steak', FoodCategory.meat, 'g', StorageLocation.fridge, 2,
        ['salmon steak']),
    FoodEntry('Smoked Salmon', FoodCategory.meat, 'g', StorageLocation.fridge, 2,
        ['smoked salmon']),
    FoodEntry('Shrimp', FoodCategory.meat, 'g', StorageLocation.fridge, 2,
        ['shrimp', 'prawn']),
    FoodEntry('Tilapia Fillet', FoodCategory.meat, 'g', StorageLocation.fridge, 2,
        ['tilapia']),

    // ---- Dairy & eggs ----
    FoodEntry('Milk', FoodCategory.dairy, 'L', StorageLocation.fridge,
        refrigeratedMilkDays, ['milk']),
    FoodEntry('1% Milk', FoodCategory.dairy, 'L', StorageLocation.fridge,
        refrigeratedMilkDays, ['1% milk']),
    FoodEntry('2% Milk', FoodCategory.dairy, 'L', StorageLocation.fridge,
        refrigeratedMilkDays, ['2% milk']),
    FoodEntry('Skim Milk', FoodCategory.dairy, 'L', StorageLocation.fridge,
        refrigeratedMilkDays, ['skim milk', 'skimmed milk']),
    FoodEntry('Whole Milk', FoodCategory.dairy, 'L', StorageLocation.fridge,
        refrigeratedMilkDays, ['whole milk', 'homo milk']),
    FoodEntry('Large Eggs', FoodCategory.dairy, 'piece', StorageLocation.fridge,
        28, ['large egg', 'large eggs']),
    FoodEntry('Eggs', FoodCategory.dairy, 'piece', StorageLocation.fridge,
        28, ['egg', 'eggs']),
    FoodEntry('Greek Yogurt', FoodCategory.dairy, 'g', StorageLocation.fridge, 14,
        ['greek yogurt']),
    FoodEntry('Yogurt', FoodCategory.dairy, 'g', StorageLocation.fridge, 16,
        ['yogurt']),
    FoodEntry('Cheddar Cheese', FoodCategory.dairy, 'block', StorageLocation.fridge,
        21, ['cheddar cheese', 'cheddar', 'marble cheese']),
    FoodEntry('Mozzarella', FoodCategory.dairy, 'block', StorageLocation.fridge,
        16, ['mozzarella']),
    FoodEntry('Shredded Cheese', FoodCategory.dairy, 'bag', StorageLocation.fridge,
        18, ['shredded cheese', 'shredded mozzarella', 'tex mex']),
    FoodEntry('Parmesan', FoodCategory.dairy, 'piece', StorageLocation.fridge, 60,
        ['parmesan']),
    FoodEntry('Cream Cheese', FoodCategory.dairy, 'package',
        StorageLocation.fridge, 21, ['cream cheese']),
    FoodEntry('Butter', FoodCategory.dairy, 'g', StorageLocation.fridge, 45,
        ['butter']),
    FoodEntry('Sour Cream', FoodCategory.dairy, 'g', StorageLocation.fridge, 14,
        ['sour cream']),
    FoodEntry('Heavy Cream', FoodCategory.dairy, 'mL', StorageLocation.fridge, 10,
        ['heavy cream', 'whipping cream']),

    // ---- Produce ----
    FoodEntry('Eggplant', FoodCategory.produce, 'piece', StorageLocation.fridge,
        eggplantDays, ['eggplant', 'aubergine']),
    FoodEntry('Kale', FoodCategory.produce, 'bunch', StorageLocation.fridge,
        kaleDays, ['kale']),
    FoodEntry('Bananas', FoodCategory.produce, 'bunch', StorageLocation.counter, 6,
        ['banana']),
    FoodEntry('Apples', FoodCategory.produce, 'piece', StorageLocation.fridge, 21,
        ['apple', 'gala apple', 'fuji apple', 'ambrosia apple']),
    FoodEntry('Avocado', FoodCategory.produce, 'piece', StorageLocation.counter, 4,
        ['avocado', 'hass avocado']),
    // https://extension.usu.edu/nutrition/research/spinach
    FoodEntry('Baby Spinach', FoodCategory.produce, 'bag', StorageLocation.fridge,
        4, ['spinach']),
    FoodEntry('Spring Mix', FoodCategory.produce, 'bag', StorageLocation.fridge, 5,
        ['spring mix', 'mixed greens', 'salad blend']),
    FoodEntry('Romaine Lettuce', FoodCategory.produce, 'head',
        StorageLocation.fridge, 8, ['romaine', 'lettuce']),
    FoodEntry('Roma Tomatoes', FoodCategory.produce, 'piece',
        StorageLocation.counter, 8, ['roma tomato', 'grape tomato']),
    FoodEntry('Tomatoes', FoodCategory.produce, 'piece', StorageLocation.counter,
        8, ['tomato', 'tomatoes', 'tomato vine', 'vine tomato']),
    FoodEntry('Sweet Corn', FoodCategory.produce, 'piece', StorageLocation.fridge,
        5, ['corn', 'sweetcorn', 'corn cob']),
    FoodEntry('Mango', FoodCategory.produce, 'piece', StorageLocation.counter, 6,
        ['mango']),
    FoodEntry('Green Beans', FoodCategory.produce, 'bag', StorageLocation.fridge,
        7, ['green bean', 'string bean']),
    FoodEntry('Yellow Onions', FoodCategory.produce, 'piece',
        StorageLocation.pantry, 30, ['yellow onion', 'onion', 'cooking onion']),
    FoodEntry('Green Onions', FoodCategory.produce, 'bunch',
        StorageLocation.fridge, 7, ['green onion', 'scallion']),
    FoodEntry('Garlic', FoodCategory.produce, 'bulb', StorageLocation.pantry, 40,
        ['garlic']),
    FoodEntry('Carrots', FoodCategory.produce, 'bag', StorageLocation.fridge, 21,
        ['carrot']),
    FoodEntry('Broccoli', FoodCategory.produce, 'head', StorageLocation.fridge, 7,
        ['broccoli']),
    FoodEntry('Bell Pepper', FoodCategory.produce, 'piece', StorageLocation.fridge,
        10, ['bell pepper', 'sweet pepper']),
    FoodEntry('Red Pepper', FoodCategory.produce, 'piece', StorageLocation.fridge,
        10, ['red pepper']),
    FoodEntry('Green Pepper', FoodCategory.produce, 'piece', StorageLocation.fridge,
        10, ['green pepper']),
    FoodEntry('Cucumber', FoodCategory.produce, 'piece', StorageLocation.fridge, 7,
        ['cucumber']),
    FoodEntry('Mushrooms', FoodCategory.produce, 'package', StorageLocation.fridge,
        6, ['mushroom', 'cremini', 'white mushroom']),
    FoodEntry('Potatoes', FoodCategory.produce, 'bag', StorageLocation.pantry, 40,
        ['potato', 'russet potato']),
    FoodEntry('Sweet Potato', FoodCategory.produce, 'piece',
        StorageLocation.pantry, 25, ['sweet potato', 'yam']),
    FoodEntry('Zucchini', FoodCategory.produce, 'piece', StorageLocation.fridge, 7,
        ['zucchini']),
    FoodEntry('Celery', FoodCategory.produce, 'bunch', StorageLocation.fridge, 14,
        ['celery']),
    FoodEntry('Lemon', FoodCategory.produce, 'piece', StorageLocation.fridge, 21,
        ['lemon']),
    FoodEntry('Lime', FoodCategory.produce, 'piece', StorageLocation.fridge, 21,
        ['lime']),
    FoodEntry('Strawberries', FoodCategory.produce, 'package',
        StorageLocation.fridge, 5, ['strawberry']),
    FoodEntry('Blueberries', FoodCategory.produce, 'package',
        StorageLocation.fridge, 8, ['blueberry']),
    FoodEntry('Grapes', FoodCategory.produce, 'bag', StorageLocation.fridge, 10,
        ['grape']),
    FoodEntry('Cilantro', FoodCategory.produce, 'bunch', StorageLocation.fridge, 6,
        ['cilantro', 'coriander']),
    FoodEntry('Parsley', FoodCategory.produce, 'bunch', StorageLocation.fridge, 7,
        ['parsley']),
    FoodEntry('Ginger', FoodCategory.produce, 'piece', StorageLocation.fridge, 25,
        ['ginger']),

    // ---- Bakery ----
    FoodEntry('Bread', FoodCategory.bakery, 'loaf', StorageLocation.counter,
        6, ['bread']),
    FoodEntry('Wheat Bread', FoodCategory.bakery, 'loaf', StorageLocation.counter,
        6, ['wheat bread']),
    FoodEntry('Whole Wheat Bread', FoodCategory.bakery, 'loaf',
        StorageLocation.counter, 6, ['whole wheat bread']),
    FoodEntry('White Bread', FoodCategory.bakery, 'loaf', StorageLocation.counter,
        6, ['white bread']),
    FoodEntry('Bagels', FoodCategory.bakery, 'pack', StorageLocation.counter, 7,
        ['bagel']),
    FoodEntry('Tortillas', FoodCategory.bakery, 'pack', StorageLocation.pantry, 20,
        ['tortilla', 'wrap']),
    FoodEntry('Hamburger Buns', FoodCategory.bakery, 'pack',
        StorageLocation.counter, 7, ['hamburger bun', 'burger bun', 'bun']),

    // ---- Grains & pasta ----
    FoodEntry('Jasmine Rice', FoodCategory.grains, 'kg', StorageLocation.pantry,
        365, ['jasmine rice']),
    FoodEntry('Rice', FoodCategory.grains, 'kg', StorageLocation.pantry,
        365, ['rice']),
    FoodEntry('Basmati Rice', FoodCategory.grains, 'kg', StorageLocation.pantry,
        365, ['basmati rice']),
    FoodEntry('Brown Rice', FoodCategory.grains, 'kg', StorageLocation.pantry, 180,
        ['brown rice']),
    FoodEntry('Penne Pasta', FoodCategory.grains, 'g', StorageLocation.pantry, 540,
        ['penne', 'penne pasta']),
    FoodEntry('Pasta', FoodCategory.grains, 'g', StorageLocation.pantry, 540,
        ['pasta']),
    FoodEntry('Spaghetti', FoodCategory.grains, 'g', StorageLocation.pantry, 540,
        ['spaghetti']),
    FoodEntry('Macaroni', FoodCategory.grains, 'g', StorageLocation.pantry, 540,
        ['macaroni', 'elbow pasta']),
    FoodEntry('Rolled Oats', FoodCategory.grains, 'g', StorageLocation.pantry, 300,
        ['oats', 'oatmeal', 'rolled oat']),
    FoodEntry('Breakfast Cereal', FoodCategory.grains, 'box',
        StorageLocation.pantry, 180, ['cereal', 'corn flakes', 'cheerios']),
    FoodEntry('All-Purpose Flour', FoodCategory.pantry, 'kg',
        StorageLocation.pantry, 300, ['flour']),

    // ---- Pantry / condiments ----
    FoodEntry('Olive Oil', FoodCategory.pantry, 'bottle', StorageLocation.pantry,
        400, ['olive oil']),
    FoodEntry('Vegetable Oil', FoodCategory.pantry, 'bottle',
        StorageLocation.pantry, 300, ['vegetable oil', 'canola oil']),
    FoodEntry('Crushed Tomatoes', FoodCategory.pantry, 'can',
        StorageLocation.pantry, 540, ['crushed tomato', 'diced tomato',
        'canned tomato', 'tomato sauce']),
    FoodEntry('Tomato Paste', FoodCategory.pantry, 'can', StorageLocation.pantry,
        540, ['tomato paste']),
    FoodEntry('Pasta Sauce', FoodCategory.pantry, 'jar', StorageLocation.pantry,
        365, ['pasta sauce', 'marinara']),
    FoodEntry('Chicken Stock', FoodCategory.pantry, 'carton',
        StorageLocation.pantry, 365, ['chicken stock']),
    FoodEntry('Chicken Broth', FoodCategory.pantry, 'carton',
        StorageLocation.pantry, 365, ['chicken broth']),
    FoodEntry('Beef Stock', FoodCategory.pantry, 'carton',
        StorageLocation.pantry, 365, ['beef stock']),
    FoodEntry('Beef Broth', FoodCategory.pantry, 'carton',
        StorageLocation.pantry, 365, ['beef broth']),
    FoodEntry('Vegetable Stock', FoodCategory.pantry, 'carton',
        StorageLocation.pantry, 365, ['vegetable stock']),
    FoodEntry('Vegetable Broth', FoodCategory.pantry, 'carton',
        StorageLocation.pantry, 365, ['vegetable broth']),
    FoodEntry('Stock', FoodCategory.pantry, 'carton',
        StorageLocation.pantry, 365, ['stock']),
    FoodEntry('Broth', FoodCategory.pantry, 'carton',
        StorageLocation.pantry, 365, ['broth']),
    FoodEntry('Chickpeas', FoodCategory.pantry, 'can', StorageLocation.pantry, 720,
        ['chickpea', 'garbanzo']),
    FoodEntry('Peanut Butter', FoodCategory.pantry, 'jar', StorageLocation.pantry,
        180, ['peanut butter']),
    FoodEntry('Almond Butter', FoodCategory.pantry, 'jar', StorageLocation.pantry,
        180, ['almond butter']),
    FoodEntry('Cashew Butter', FoodCategory.pantry, 'jar', StorageLocation.pantry,
        180, ['cashew butter']),
    FoodEntry('Honey Almond Butter', FoodCategory.pantry, 'jar',
        StorageLocation.pantry, 180, ['honey almond butter']),
    FoodEntry('Honey Peanut Butter', FoodCategory.pantry, 'jar',
        StorageLocation.pantry, 180, ['honey peanut butter']),
    FoodEntry('Ketchup', FoodCategory.pantry, 'bottle', StorageLocation.fridge,
        180, ['ketchup']),
    FoodEntry('Mayonnaise', FoodCategory.pantry, 'jar', StorageLocation.fridge, 90,
        ['mayonnaise']),
    FoodEntry('Mustard', FoodCategory.pantry, 'bottle', StorageLocation.fridge,
        240, ['mustard']),
    FoodEntry('Soy Sauce', FoodCategory.pantry, 'bottle', StorageLocation.pantry,
        720, ['soy sauce']),
    FoodEntry('Honey', FoodCategory.pantry, 'jar', StorageLocation.pantry, 720,
        ['honey']),
    FoodEntry('Salsa', FoodCategory.pantry, 'jar', StorageLocation.fridge, 30,
        ['salsa']),
    FoodEntry('Salt', FoodCategory.pantry, 'package', StorageLocation.pantry,
        1000, ['salt']),
    FoodEntry('Table Salt', FoodCategory.pantry, 'package', StorageLocation.pantry,
        1000, ['table salt']),
    FoodEntry('Sea Salt', FoodCategory.pantry, 'package', StorageLocation.pantry,
        1000, ['sea salt']),
    FoodEntry('Pepper', FoodCategory.pantry, 'piece', StorageLocation.pantry,
        720, ['pepper']),
    FoodEntry('Black Pepper', FoodCategory.pantry, 'piece', StorageLocation.pantry,
        720, ['black pepper', 'peppercorn']),
    FoodEntry('Sugar', FoodCategory.pantry, 'kg', StorageLocation.pantry, 720,
        ['sugar']),

    // ---- Drinks ----
    FoodEntry('Lemon Juice', FoodCategory.drinks, 'bottle', StorageLocation.fridge,
        12, ['lemon juice']),
    FoodEntry('Lime Juice', FoodCategory.drinks, 'bottle', StorageLocation.fridge,
        12, ['lime juice']),
    FoodEntry('Orange Juice', FoodCategory.drinks, 'L', StorageLocation.fridge, 12,
        ['orange juice']),
    FoodEntry('Apple Juice', FoodCategory.pantry, 'L', StorageLocation.pantry, 120,
        ['apple juice']),
    FoodEntry('Sparkling Water', FoodCategory.pantry, 'pack',
        StorageLocation.pantry, 300, ['sparkling water', 'club soda']),
    FoodEntry('Coffee', FoodCategory.pantry, 'bag', StorageLocation.pantry, 120,
        ['coffee']),
    FoodEntry('Tea', FoodCategory.pantry, 'box', StorageLocation.pantry, 365,
        ['tea']),

    // ---- Snacks ----
    FoodEntry('Tortilla Chips', FoodCategory.snacks, 'bag', StorageLocation.pantry,
        60, ['tortilla chip', 'corn chip', 'nacho chip']),
    FoodEntry('Potato Chips', FoodCategory.snacks, 'bag', StorageLocation.pantry,
        45, ['potato chip', 'chips']),
    FoodEntry('Crackers', FoodCategory.snacks, 'box', StorageLocation.pantry, 120,
        ['cracker']),
    FoodEntry('Granola Bars', FoodCategory.snacks, 'box', StorageLocation.pantry,
        120, ['granola bar', 'granola']),
    FoodEntry('Cookies', FoodCategory.snacks, 'pack', StorageLocation.pantry, 60,
        ['cookie']),
    FoodEntry('Dark Chocolate', FoodCategory.snacks, 'bar', StorageLocation.pantry,
        200, ['dark chocolate']),
    FoodEntry('White Chocolate', FoodCategory.snacks, 'bar', StorageLocation.pantry,
        200, ['white chocolate']),
    FoodEntry('Milk Chocolate', FoodCategory.snacks, 'bar', StorageLocation.pantry,
        200, ['milk chocolate']),
    FoodEntry('Chocolate', FoodCategory.snacks, 'bar', StorageLocation.pantry,
        200, ['chocolate']),

    // ---- Frozen ----
    FoodEntry('Frozen Berries', FoodCategory.frozen, 'bag',
        StorageLocation.freezer, 240, ['frozen berry', 'frozen fruit']),
    FoodEntry('Frozen Peas', FoodCategory.frozen, 'bag', StorageLocation.freezer,
        240, ['frozen pea', 'frozen vegetable', 'frozen veg']),
    FoodEntry('Frozen Pizza', FoodCategory.frozen, 'piece',
        StorageLocation.freezer, 180, ['frozen pizza', 'pizza']),
    FoodEntry('Chicken Nuggets', FoodCategory.frozen, 'bag',
        StorageLocation.freezer, 180, ['chicken nugget', 'nugget']),
    FoodEntry('French Fries', FoodCategory.frozen, 'bag', StorageLocation.freezer,
        180, ['fries', 'french fry']),
    FoodEntry('Ice Cream', FoodCategory.frozen, 'tub', StorageLocation.freezer,
        120, ['ice cream']),
  ];

  /// Small helper for the fallback path.
  static int guessShelfLife(FoodCategory category, StorageLocation storage) {
    if (storage == StorageLocation.freezer) return 150;
    return switch (category) {
      FoodCategory.meat => 2,
      FoodCategory.dairy => 10,
      FoodCategory.produce => 7,
      FoodCategory.bakery => 6,
      FoodCategory.grains => 300,
      FoodCategory.pantry => 300,
      FoodCategory.snacks => 90,
      FoodCategory.frozen => 150,
      FoodCategory.drinks => plantDrinkDays,
      FoodCategory.other => 14,
    };
  }
}
