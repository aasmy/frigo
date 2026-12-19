import '../../utils/search_key.dart';

// Each phrase refers to one ingredient. Keep the grocery's own name for
// display, shopping and image lookups.
const _names = <String, List<String>>{
  'chicken breast': [
    'pechuga de pollo',
    'صدر دجاج',
    'pechugas de pollo',
    'صدور دجاج',
    'صدر الدجاج',
    'صدور الدجاج',
  ],
  'avocado': [
    'aguacate',
    'أفوكادو',
    'avocados',
    'aguacates',
    'palta',
    'paltas',
    'الأفوكادو',
  ],
  'rice': [
    'white rice',
    'brown rice',
    'basmati rice',
    'jasmine rice',
    'arroz blanco',
    'arroz integral',
    'أرز بسمتي',
    'رز بسمتي',
    'أرز أبيض',
    'arroz',
    'أرز',
    'رز',
    'الأرز',
  ],
  'onion': [
    'yellow onions',
    'yellow onion',
    'red onions',
    'red onion',
    'white onion',
    'cebolla roja',
    'cebolla amarilla',
    'بصل أحمر',
    'بصل أبيض',
    'cebolla',
    'بصل',
    'onions',
    'cebollas',
    'البصل',
    'بصلة',
  ],
  'garlic': ['ajo', 'ثوم', 'ajos', 'الثوم'],
  'olive oil': ['aceite de oliva', 'زيت زيتون', 'زيت الزيتون'],
  'salt': ['sal', 'ملح', 'الملح'],
  'pepper': [
    'pimienta',
    'فلفل أسود',
    'black pepper',
    'pimienta negra',
    'الفلفل الأسود',
  ],
  'lime': ['lima', 'ليمون أخضر', 'limes', 'limas', 'الليمون الأخضر'],
  'pasta': [
    'penne pasta',
    'penne',
    'spaghetti',
    'espaguetis',
    'سباغيتي',
    'معكرونة',
    'مكرونة',
    'المعكرونة',
    'المكرونة',
  ],
  'cheese': [
    'cheddar cheese',
    'cheddar',
    'queso cheddar',
    'جبن شيدر',
    'queso',
    'جبن',
    'quesos',
    'جبنة',
    'الجبن',
    'الجبنة',
  ],
  'milk': ['leche', 'حليب', 'الحليب'],
  'eggs': ['huevos', 'بيض', 'egg', 'huevo', 'بيضة', 'البيض'],
  'spinach': ['baby spinach', 'espinacas', 'سبانخ', 'espinaca', 'السبانخ'],
  'tomatoes': [
    'tomates',
    'طماطم',
    'tomato',
    'tomate',
    'jitomate',
    'jitomates',
    'بندورة',
    'الطماطم',
  ],
  'butter': ['mantequilla', 'زبدة', 'الزبدة'],
  'bread': ['pan', 'خبز', 'الخبز'],
  'lemon': ['limón', 'ليمون', 'lemons', 'limones', 'الليمون'],
  'chicken thighs': [
    'muslos de pollo',
    'أفخاذ دجاج',
    'chicken thigh',
    'muslo de pollo',
    'فخذ دجاج',
    'أفخاذ الدجاج',
    'فخذ الدجاج',
  ],
  'carrots': ['zanahorias', 'جزر', 'carrot', 'zanahoria', 'الجزر', 'جزرة'],
  'greek yogurt': [
    'yogur griego',
    'زبادي يوناني',
    'greek yoghurt',
    'yogurt griego',
    'لبن يوناني',
    'الزبادي اليوناني',
  ],
  'bananas': ['plátanos', 'موز', 'banana', 'plátano', 'الموز', 'موزة'],
  'apples': ['manzanas', 'تفاح', 'apple', 'manzana', 'التفاح', 'تفاحة'],
  'salmon': ['salmón', 'سلمون', 'سمك السلمون', 'السلمون', 'سمك سلمون'],
  'chicken': ['pollo', 'دجاج', 'الدجاج'],
  'yogurt': ['yoghurt', 'yogur', 'زبادي', 'الزبادي'],
};

final _aliases = {
  for (final entry in _names.entries)
    for (final name in entry.value) kitchenSearchKey(name): entry.key,
};

String ingredientKey(String name) {
  final key = kitchenSearchKey(name);
  return _aliases[key] ?? key;
}

// Only strip modifiers that describe the ingredient itself. In particular,
// rice milk and rice vinegar should never supply rice for a recipe.
const _modifiers = {
  'baby',
  'fresh',
  'large',
  'small',
  'organic',
  'ripe',
  'whole',
  'boneless',
  'skinless',
  'extra',
  'virgin',
  'fresco',
  'fresca',
  'frescos',
  'frescas',
  'integral',
  'maduro',
  'madura',
  'virgen',
  'طازج',
  'طازجة',
  'ناضج',
  'صغير',
  'كبير',
};

String recipeFoodKey(String name) {
  final direct = ingredientKey(name);
  if (_names.containsKey(direct)) return direct;
  final base = direct
      .split(RegExp(r'\s+'))
      .where((word) => !_modifiers.contains(word))
      .join(' ');
  return base.isEmpty ? direct : ingredientKey(base);
}

Iterable<String> suppliedIngredients(String grocery) sync* {
  final key = recipeFoodKey(grocery);
  if (key.isEmpty) return;
  yield key;
  if (key == 'chicken breast' || key == 'chicken thighs') yield 'chicken';
  if (key == 'greek yogurt') yield 'yogurt';
}

Set<String> recipeStock(Iterable<String> groceries) =>
    groceries.expand(suppliedIngredients).toSet();
