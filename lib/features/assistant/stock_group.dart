import '../../core/models/enums.dart';
import '../../core/models/inventory_item.dart';
import '../../core/services/recipes/ingredients.dart';

// Produce is a single saved category. Only identify fruit and vegetables
// by a whole ingredient name. A jar of tomato sauce is not a tomato.
class StockGroup {
  const StockGroup._(this.label, this._category, this._names);

  final String label;
  final FoodCategory? _category;
  final Set<String>? _names;

  static final _vegetables = _keys(
    'vegetables|mixed vegetables|scallions|scallion|spring onion|spring onions|green onion|green onions|'
    'onion|carrot|tomato|cherry tomatoes|cherry tomato|cucumber|cucumbers|broccoli|cauliflower|spinach|'
    'lettuce|romaine|kale|celery|garlic|asparagus|cabbage|potato|potatoes|sweet potato|sweet potatoes|'
    'bell pepper|bell peppers|red bell pepper|green bell pepper|yellow bell pepper|'
    'peas|green peas|green beans|corn|zucchini|courgette|eggplant|aubergine|'
    'radish|radishes|leek|leeks|beets|beetroot|butternut squash|pumpkin|brussels sprouts|'
    'mushroom|mushrooms|bok choy|arugula|rocket|chard|kohlrabi|okra|turnip|turnips',
  );

  static final _fruit = _keys(
    'fruit|mixed fruit|apple|banana|orange|oranges|lemon|lime|avocado|pear|pears|'
    'grapes|strawberries|blueberries|raspberries|blackberries|berries|'
    'peach|peaches|plum|plums|kiwi|kiwis|pineapple|mango|mangoes|mangos|'
    'cherries|watermelon|melon|grapefruit|mandarin|mandarins|clementine|clementines',
  );

  static Set<String> _keys(String names) =>
      names.split('|').map(recipeFoodKey).toSet();

  static final _groups = <String, StockGroup>{
    for (final key in ['veg', 'veggies', 'vegetables'])
      key: StockGroup._('vegetables', null, _vegetables),
    for (final key in ['fruit', 'fruits'])
      key: StockGroup._('fruit', null, _fruit),
    for (final category in FoodCategory.values)
      if (category != FoodCategory.other && category != FoodCategory.pantry)
        category.name: StockGroup._(category.label, category, null),
  };

  static final _request = RegExp(
    r'^(?:(?:what|which) ([a-z]+)(?: items| products)? '
    r'(?:do (?:i|we) (?:still )?have|have (?:i|we) got|(?:is|are)(?: there)?)(?: left)?|'
    r'(?:show|list)(?: me| us)? (?:all )?(?:the |my |our )?([a-z]+)(?: items| products)?|'
    r'(?:do (?:we|i) (?:still )?have|have (?:we|i) got|(?:is|are) there) any ([a-z]+)(?: items| products)?(?: left)?)$',
  );

  static StockGroup? parse(String text) {
    final match = _request.firstMatch(text);
    if (match == null) return null;
    return _groups[match[1] ?? match[2] ?? match[3]];
  }

  bool includes(InventoryItem item) {
    if (_names == null) return item.category == _category;
    return recognizes(item.displayName);
  }

  bool recognizes(String name) =>
      _names != null && suppliedIngredients(name).any(_names.contains);

  String get heading => _category == null
      ? 'Saved $label I recognize'
      : 'Saved in Kitchen · $label';

  String get empty => _category == null
      ? 'I couldn’t identify any saved $label'
      : 'I couldn’t find any items saved under $label';
}
