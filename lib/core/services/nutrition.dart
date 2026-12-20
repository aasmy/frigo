import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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

  FoodFacts? lookup(String name) {
    final row = _records[receiptLookupName(name)] as List?;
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
