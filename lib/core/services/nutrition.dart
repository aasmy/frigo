import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../utils/search_key.dart';
import 'recipes/ingredients.dart';

final nutritionProvider = FutureProvider((ref) => Nutrition.load());

/// Reference values for the edible portion per 100 grams. No serving size
/// is inferred from a carton, number of pieces or weight including packaging.
class Nutrition {
  Nutrition._(this._records, this._fiber, this._sodium, this._potassium);
  final Map<String, dynamic> _sodium;
  final Map<String, dynamic> _potassium;
  final Map<String, dynamic> _fiber;
  final Map<String, dynamic> _records;

  static Future<Nutrition> load() async {
    final source = await rootBundle.loadString('assets/data/nutrition.json');
    final fiber = await rootBundle.loadString('assets/data/fiber.json');
    final sodium = await rootBundle.loadString('assets/data/sodium.json');
    final potassium = await rootBundle.loadString('assets/data/potassium.json');
    return Nutrition._(
      jsonDecode(source) as Map<String, dynamic>,
      jsonDecode(fiber) as Map<String, dynamic>,
      jsonDecode(sodium) as Map<String, dynamic>,
      jsonDecode(potassium) as Map<String, dynamic>,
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
      r'^(?:apples? with (?:the )?(?:skin|peel)(?: (?:still )?on)?|unpeeled apples?)$',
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
    // Raw cucumber FDC 168409 includes the peel. Do not match peeled slices.
    if (RegExp(
      r'^(?:cucumbers? with (?:(?:the|its) )?(?:peel|skin)(?: on)?|unpeeled cucumbers?)$',
    ).hasMatch(key)) {
      return 'cucumber';
    }
    // Raw mango FDC 169910 excludes the seed and skin. No yield conversion.
    // https://www.ars.usda.gov/ARSUserFiles/80400535/Data/SR/SR28/reports/sr28fg09.pdf#page=521
    if (RegExp(
      r'^(?:mango flesh|flesh of (?:the )?mango|mango without (?:the |its )?'
      r'(?:(?:pit|seed|stone) (?:and|or) (?:skin|peel)|(?:skin|peel) (?:and|or) (?:pit|seed|stone)))$',
    ).hasMatch(key)) {
      return 'mango';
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

  /// Match whole labels and explicit raw variants only. Return the reference
  /// label, never the free-form text from a kitchen entry or its amount.
  Map<int, String> rawMatches(Iterable<String> labels) {
    final matches = <int, String>{};
    for (final label in labels) {
      final key = kitchenSearchKey(label);
      final name =
          rawVariant(key) ?? key.replaceFirst(RegExp(r'^(?:raw|fresh) '), '');
      final row = _records[name] as List?;
      if (row == null || row[1] != true) continue;
      final id = row.first as int;
      if (lookup(name)?.id == id) matches.putIfAbsent(id, () => name);
    }
    return matches;
  }

  // Match whole reference names, longest first. A caller must still
  // validate the entire surrounding text, including any preparation.
  late final _rawNames = _rawPattern();

  RegExp _rawPattern() {
    final labels = _records.keys.where((k) => _records[k][1] == true).toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    return RegExp(r'\b(?:' + labels.map(RegExp.escape).join('|') + r')\b');
  }

  Match? singleRawMention(String text) {
    final matches = _rawNames.allMatches(text).iterator;
    if (!matches.moveNext()) return null;
    final match = matches.current;
    if (matches.moveNext()) return null;
    final name = match[0]!;
    return lookup(name)?.id == _records[name][0] ? match : null;
  }

  /// Search only labels in the bundled raw table. Keep distinct preparations
  /// separate. A partial match is a choice to display, never an automatic pick.
  Iterable<String> rawFoods(String query, {Set<int> skipIds = const {}}) sync* {
    final filter = kitchenSearchKey(
      query,
    ).replaceFirst(RegExp(r'^(?:raw|fresh) '), '');
    final specific = rawVariant(filter);
    if (specific != null) {
      final facts = lookup(specific);
      if (facts != null && facts.raw) {
        if (!skipIds.contains(facts.id)) yield specific;
        return;
      }
    }
    final seen = {...skipIds};
    // Prefer the requested label when two names share one reference.
    final direct = _records[filter] as List?;
    if (direct != null && direct[1] == true) {
      if (seen.add(direct.first as int)) yield filter;
    }
    for (final entry in _records.entries) {
      final row = entry.value as List;
      if (row[1] != true || !kitchenSearchKey(entry.key).contains(filter)) {
        continue;
      }
      final id = row.first as int;
      if (seen.add(id)) yield entry.key;
    }
  }

  FoodFacts? lookup(String name) {
    var row = _records[_referenceName(name)] as List?;
    // A fresh label may match a new raw entry without a second vocabulary
    // in chat. Preserve the complete preparation and never shorten a drink.
    if (row == null) {
      final key = kitchenSearchKey(name);
      if (key.startsWith('fresh ') && !key.endsWith(' juice')) {
        final exact = _records[key.substring('fresh '.length)] as List?;
        if (exact?[1] == true) row = exact;
      }
    }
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
      potassiumMg: _potassium[row[0].toString()] as int?,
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
    this.potassiumMg,
  });
  final int id;
  final bool raw;
  final int energy;
  final double protein;
  final double carbs;
  final double fat;
  final double? fiber;
  final int? sodiumMg;
  final int? potassiumMg;
}
