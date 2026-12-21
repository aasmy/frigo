import '../../core/models/enums.dart';
import '../../core/models/inventory_item.dart';
import '../../core/models/recipe.dart';
import '../../core/services/recipes/ingredients.dart';
import 'recipe_products.dart';

enum _View { amounts, present, missing, enough }

/// A question about the selected meal's ingredients, never a serving size.
class MealStock {
  const MealStock._(this._view, this.location, [this._food, this.subject]);
  final _View _view;
  final StorageLocation? location;
  final String? _food;
  final String? subject;
  bool get checkShoppingList => _view == _View.missing && location == null;

  static const _where =
      r'(?: at home| (?:in|on) (?:the |our |my )?(fridge|refrigerator|pantry|cupboard|freezer|counter|kitchen))?';
  static final _forMeal =
      r' (?:for|to make) (?:it|this|that|(?:this|that|the|these|those) (recipe|dish|meal|one|omelet(?:te)?|bowl|pasta|toast|breakfast|'
      '$recipeReferences'
      r'))';
  static final _enough = RegExp(
    r'^(?:(?:is|are) there|do (?:i|we) have|have (?:we|i) got) enough '
    r'([a-z]+(?: [a-z]+){0,2}?)'
    '$_where(?:$_forMeal)?'
    r'$',
  );
  // Keep a location before or after the recipe. A kitchen-wide check
  // also has access to the open shopping list in the selected meal.
  static final _basket = RegExp(
    r'^(?:do (?:i|we) (?:already )?have|have (?:i|we) (?:already )?got) '
    r'(?:(?:everything|all (?:of )?(?:the )?ingredients)(?: (?:i|we) need)?|'
    r'(?:(?:all (?:of )?)?the (?:things|ingredients|items)|what) (?:i|we) need)'
    '$_where(?:$_forMeal$_where)?'
    r'$',
  );
  static final _sufficient = RegExp(
    r'^(?:is|are) (?:the |our |my )?(?:(?:amount|quantity|number) of )?([a-z]+(?: [a-z]+){0,2}?)'
    r"(?: (?:i|we) (?:already )?have)?"
    '$_where enough$_forMeal'
    r'$',
  );
  // A named ingredient needs a recipe reference. Plain stock questions
  // should still work for foods outside this dish.
  static final _have = RegExp(
    r'^(?:do (?:i|we) (?:already )?have|have (?:we|i) (?:already )?got|(?:is|are) there) '
    r'(?:the |any |some )?([a-z]+(?: [a-z]+){0,2}?)'
    '$_where$_forMeal'
    r'$',
  );
  static final _quantity = RegExp(
    r'^how (?:much|many) (?:of )?(?:the |our |my |this |that |those |these )?([a-z]+(?: [a-z]+){0,2}?) '
    r'(?:do (?:i|we) (?:already )?have|have (?:i|we) (?:already )?got|(?:is|are)(?: there)?)(?: left)?'
    '$_where$_forMeal'
    r'$',
  );

  static final _shelf = RegExp(
    r' (?:in|on|from) (?:the |our |my )?(fridge|refrigerator|pantry|cupboard|freezer|counter)$',
  );
  static final _amounts = RegExp(
    r'^(?:(?:how much of (?:each ingredient|(?:these|those|the) ingredients|that stuff|it|that|this)|'
    r'what (?:saved )?(?:amounts|quantities)) (?:do (?:i|we) (?:already )?have|have (?:i|we) got)|'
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
    text = text.replaceFirst(RegExp(r' at home$'), '');
    final basket = _basket.firstMatch(text);
    if (basket?[1] != null && basket?[3] != null) return null;
    final amount =
        _enough.firstMatch(text) ??
        _sufficient.firstMatch(text) ??
        _quantity.firstMatch(text) ??
        _have.firstMatch(text);
    final summary = text.replaceFirst(RegExp(r' for it$'), '');
    final shelf = _shelf.firstMatch(summary);
    final location = switch (basket?[1] ??
        basket?[3] ??
        amount?[2] ??
        shelf?[1]) {
      'fridge' || 'refrigerator' => StorageLocation.fridge,
      'freezer' => StorageLocation.freezer,
      'pantry' || 'cupboard' => StorageLocation.pantry,
      'counter' => StorageLocation.counter,
      _ => null,
    };
    if (basket != null) {
      return MealStock._(_View.missing, location, null, basket[2]);
    }
    if (amount != null &&
        !RegExp(
          r'^(?:each ingredient|(?:(?:these|those|all) )?ingredients|everything(?: (?:we|i) need)?|anything|that stuff|it|that|this)$',
        ).hasMatch(amount[1]!)) {
      return MealStock._(_View.enough, location, amount[1]!, amount[3]);
    }
    final request = shelf == null ? summary : summary.substring(0, shelf.start);
    if (_amounts.hasMatch(request)) return MealStock._(_View.amounts, location);
    if (location == null) return null;
    if (_missing.hasMatch(request)) return MealStock._(_View.missing, location);
    if (_present.hasMatch(request)) return MealStock._(_View.present, location);
    return null;
  }

  String answer(Recipe recipe, Iterable<InventoryItem> inventory) {
    final needed = recipe.ingredients.map((i) => i.name.toLowerCase()).toSet();
    if (_view == _View.enough) {
      needed.retainWhere((name) => recipeIncludes(name, _food!));
      if (needed.isEmpty) return 'I don’t see that ingredient in this recipe.';
    }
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
    if (names.isEmpty) {
      if (_view == _View.enough && needed.length == 1) {
        return 'I couldn’t find a saved amount for ${needed.single} in $place.';
      }
      return 'I found none of those ingredients in $place.';
    }
    return [
      'In $place · ${names.join(', ')}',
      if (_view == _View.amounts || _view == _View.enough) ...[
        for (final item in lots.take(10))
          '${item.displayName} · ${item.quantityLabel} · ${item.storageLocation.label}',
        if (lots.length > 10) 'Open Kitchen to check the remaining entries.',
      ],
      if (_view == _View.enough)
        'I can’t confirm that’s enough. Please check the amount before you start.'
      else
        'Check the amounts before you start.',
    ].join('\n');
  }
}
