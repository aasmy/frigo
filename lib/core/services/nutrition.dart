import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../utils/search_key.dart';
import 'recipes/ingredients.dart';

final nutritionProvider = FutureProvider((ref) => Nutrition.load());

/// Reference values for the edible portion per 100 grams. No serving size
/// is inferred from a carton, number of pieces or weight including packaging.
class Nutrition {
  Nutrition._(this._records, this._fiber, this._sodium);
  final Map<String, dynamic> _sodium;
  final Map<String, dynamic> _fiber;
  final Map<String, dynamic> _records;

  static Future<Nutrition> load() async {
    final source = await rootBundle.loadString('assets/data/nutrition.json');
    final fiber = await rootBundle.loadString('assets/data/fiber.json');
    final sodium = await rootBundle.loadString('assets/data/sodium.json');
    return Nutrition._(
      jsonDecode(source) as Map<String, dynamic>,
      jsonDecode(fiber) as Map<String, dynamic>,
      jsonDecode(sodium) as Map<String, dynamic>,
    );
  }

  // Exact food names only. Never strip preparation words to obtain a match.
  static const _produce = {
    'خيار': 'cucumber',
    'خيارة': 'cucumber',
    'كوسا': 'zucchini',
    'كوسة': 'zucchini',
    'برتقال': 'orange',
    'برتقالة': 'orange',
    'قرنبيط': 'cauliflower',
    'ملفوف': 'cabbage',
    'كرنب': 'cabbage',
    'فريز': 'strawberries',
    'فراولة': 'strawberries',
    'بروكلي': 'broccoli',
    'بطاطا': 'potato',
    'بطاطس': 'potato',
    'عنب': 'grapes',
    'بندورة': 'tomatoes',
    'بندوره': 'tomatoes',
    'بتنجان': 'eggplant',
    'باذنجان': 'eggplant',
    'مانجا': 'mango',
  };

  // The reference separates raw flower clusters from stalks and peeled
  // apples from apples with skin. Match the entire description only.
  static String? rawVariant(String name) {
    final key = kitchenSearchKey(
      name,
    ).replaceFirst(RegExp(r'^(?:raw|fresh) '), '');
    if (RegExp(
      r'^(?:apples? with (?:the )?(?:skin|peel)(?: on)?|unpeeled apples?)$',
    ).hasMatch(key)) {
      return 'apple';
    }
    // Raw pear excludes stem, core and seeds, retaining skin.
    // https://www.ars.usda.gov/ARSUserFiles/80400535/Data/SR/SR28/reports/sr28fg09.pdf#page=707
    if (RegExp(
      r'^(?:pears? with (?:the )?(?:skin|peel)(?: on)?|unpeeled pears?)$',
    ).hasMatch(key)) {
      return 'pear';
    }
    if (RegExp(
      r'^(?:apples? without (?:(?:the|its) )?(?:skin|peel)|peeled (?:raw )?apples?)$',
    ).hasMatch(key)) {
      return 'apple without skin';
    }
    if (key == 'avocado flesh' || key == 'flesh of avocado') {
      return 'avocado';
    }
    if (RegExp(r'^broccoli (?:florets?|flower clusters?)$').hasMatch(key)) {
      return 'broccoli florets';
    }
    if (RegExp(r'^broccoli (?:stems?|stalks?)$').hasMatch(key)) {
      return 'broccoli stalks';
    }
    return null;
  }

  static String _referenceName(String name) {
    final key = kitchenSearchKey(name);
    final bare = key.startsWith('ال') ? key.substring(2) : key;
    return rawVariant(key) ?? _produce[bare] ?? receiptLookupName(name);
  }

  FoodFacts? lookup(String name) {
    final row = _records[_referenceName(name)] as List?;
    if (row == null) return null;
    return FoodFacts(
      id: row[0] as int,
      raw: row[1] as bool,
      energy: (row[2] as num).round(),
      protein: (row[3] as num).toDouble(),
      carbs: (row[4] as num).toDouble(),
      fat: (row[5] as num).toDouble(),
      fiber: (_fiber[row[0].toString()] as num?)?.toDouble(),
      sodiumMg: _sodium[row[0].toString()] as int?,
    );
  }
}

class FoodFacts {
  const FoodFacts({
    required this.id,
    required this.raw,
    required this.energy,
    required this.protein,
    required this.carbs,
    required this.fat,
    this.fiber,
    this.sodiumMg,
  });
  final int id;
  final bool raw;
  final int energy;
  final double protein;
  final double carbs;
  final double fat;
  final double? fiber;
  final int? sodiumMg;
}
