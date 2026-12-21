part of 'kitchen_lesson.dart';

// https://www.kingarthurbaking.com/blog/2021/06/17/kosher-salt-best-salts-for-baking
// https://www.thekitchn.com/kosher-salt-where-it-comes-from-why-its-called-kosher-ingredient-intelligence-219665
// https://www.thekitchn.com/cooking-school-day-9-herbs-spices-the-kitchns-cooking-school-211015
// https://extension.illinois.edu/blogs/simply-nutritious-quick-and-delicious/2025-04-18-ultimate-onion-guide
// https://extension.umn.edu/garden-and-home/yard-and-garden/gardening-in-minnesota/pumpkins-and-winter-squash
abstract final class _IngredientTypes {
  static const _salt = KitchenLesson(
    'Salt brings out other flavors and can soften bitterness. For everyday '
    'seasoning, the larger crystals of kosher salt are easy to scatter evenly '
    'by hand. Fine table salt dissolves readily. Follow the type a recipe '
    'specifies, especially for baking. Different crystals pack differently, '
    'so swapping by volume can change the result.',
    foods: 'salt, table salt, kosher salt',
  );
  static const _onions = KitchenLesson(
    'Try yellow onions for cooking. Their sharpness mellows with heat. '
    'Use crisp white onions in salsa, red onions for color and bite in '
    'salads, or sweet onions for caramelizing.',
    foods: 'onions, yellow onions, white onions, red onions, sweet onions',
  );
  static const _squash = KitchenLesson(
    'Common winter squash varieties include acorn, delicata, spaghetti '
    'squash, butternut, kabocha and buttercup.',
    foods:
        'squash, acorn squash, delicata, spaghetti squash, butternut, kabocha, buttercup',
  );

  static final _seasoning = RegExp(
    r'^(?:(?:why|how come) (?:do )?(?:so many |some )?(?:cooks|chefs|people) (?:like|use|prefer|choose) (?:kosher )?salt|'
    r'why is (?:kosher )?salt (?:so )?(?:important|used|popular|needed)|'
    r'(?:which|what) (?:(?:kind|type) of )?salt (?:should i use|is best|do i use|should i cook with)|'
    r'what is the difference between (?:kosher|table)(?: salt)? and (?:kosher|table) salt|'
    r'can i (?:replace|swap|substitute) (?:kosher|table) salt (?:with|for) (?:kosher|table) salt)'
    r'(?: (?:in|for|when|while) (?:cooking|baking)| to cook with)?$',
  );
  static final _variety = RegExp(
    r'^(?:(?:what|which)(?: are)?|name|list|give me|show me|tell me) '
    r'(?:(?:some|the|a few|a list of) )?(?:(?:most )?common |popular |different )?'
    r'(?:(?:types|kinds|varieties|examples) of (?:onions?|winter squash)|'
    r'(?:onion|winter squash) (?:varieties|types))'
    r'(?: (?:(?:are )?used )?(?:for|in) cooking| can i cook with)?$',
  );
  static final _onionChoice = RegExp(
    r'^(?:which|what) onions are (?:good|best|great) for carameli[sz]ing$|'
    r'^(?:which|what) (?:(?:kind|type) of )?onion (?:should i use|is best)(?: for cooking)?$',
  );

  static KitchenLesson? answer(String text) {
    if (RegExp(
      r'^(?:what|which) (?:vegetables|squashes) (?:are|are considered|count as) winter squash$',
    ).hasMatch(text)) {
      return _squash;
    }
    text = text.replaceFirst(RegExp(r'^(?=a few |some |the most )'), 'list ');
    if (_seasoning.hasMatch(text)) return _salt;
    if (_onionChoice.hasMatch(text)) return _onions;
    if (!_variety.hasMatch(text)) return null;
    return text.contains('onion') ? _onions : _squash;
  }
}
