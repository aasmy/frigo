import '../../core/models/enums.dart';
import '../../core/models/inventory_item.dart';
import '../../core/models/recipe.dart';
import '../../core/services/recipes/ingredients.dart';

enum _View { amounts, present, missing }

/// A question about the selected meal's ingredients, never a serving size.
class MealStock {
  const MealStock._(this._view, this.location);
  final _View _view;
  final StorageLocation? location;

  static final _shelf = RegExp(
    r' (?:in|on|from) (?:the |our |my )?(fridge|refrigerator|pantry|cupboard|freezer|counter)$',
  );
  static final _amounts = RegExp(
    r'^(?:(?:how much of (?:each ingredient|(?:these|those|the) ingredients|that stuff|it|that|this)|'
    r'what (?:amounts|quantities)) (?:do (?:i|we) (?:already )?have|have (?:i|we) got)|'
    r'(?:show|list)(?: me)? (?:the )?saved (?:amounts|quantities))'
    r'(?: for (?:this|that|the) (?:recipe|dish|meal))?$',
  );
  static final _present = RegExp(
    r'^(?:do (?:i|we) have any of (?:those|these|them)(?: ingredients)?|'
    r'which (?:of (?:these|those|the) )?ingredients (?:are|do (?:i|we) have))$',
  );
  static final _missing = RegExp(
    r'^which (?:of (?:these|those|them)(?: ingredients)?|ingredients) are (?:still )?missing$',
  );

  static MealStock? parse(String text) {
    final shelf = _shelf.firstMatch(text);
    final location = switch (shelf?[1]) {
      'fridge' || 'refrigerator' => StorageLocation.fridge,
      'freezer' => StorageLocation.freezer,
      'pantry' || 'cupboard' => StorageLocation.pantry,
      'counter' => StorageLocation.counter,
      _ => null,
    };
    final request = shelf == null ? text : text.substring(0, shelf.start);
    if (_amounts.hasMatch(request)) return MealStock._(_View.amounts, location);
    if (location == null) return null;
    if (_missing.hasMatch(request)) return MealStock._(_View.missing, location);
    if (_present.hasMatch(request)) return MealStock._(_View.present, location);
    return null;
  }

  String answer(Recipe recipe, Iterable<InventoryItem> inventory) {
    final needed = recipe.ingredients.map((i) => i.name.toLowerCase()).toSet();
    final lots = inventory
        .where(
          (lot) =>
              (location == null || lot.storageLocation == location) &&
              suppliedIngredients(lot.displayName).any(needed.contains),
        )
        .toList();
    final saved = recipeStock(lots.map((lot) => lot.displayName));
    final names = needed.intersection(saved);
    final place = location == null ? 'Kitchen' : location!.label;
    if (_view == _View.missing) {
      final absent = needed.difference(saved);
      return absent.isEmpty
          ? 'All ingredients are listed in $place. Check the amounts before you start.'
          : 'Missing from $place · ${absent.join(', ')}. Check other locations before shopping.';
    }
    if (names.isEmpty) return 'I found none of those ingredients in $place.';
    return [
      'In $place · ${names.join(', ')}',
      if (_view == _View.amounts) ...[
        for (final item in lots.take(10))
          '${item.displayName} · ${item.quantityLabel} · ${item.storageLocation.label}',
        if (lots.length > 10) 'Open Kitchen to check the remaining entries.',
      ],
      'Check the amounts before you start.',
    ].join('\n');
  }
}
