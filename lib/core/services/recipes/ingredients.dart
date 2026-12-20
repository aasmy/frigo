import '../../models/recipe.dart';
import '../../utils/search_key.dart';
import '../expiration/cooked_rice.dart';

// Each phrase refers to one ingredient. Keep the grocery's own name for
// display, shopping and image lookups.
const _plantDrinks = <String, List<String>>{
  'oat milk': [
    'oatmilk',
    'oat drink',
    'leche de avena',
    'bebida de avena',
    'حليب الشوفان',
    'حليب شوفان',
  ],
  'soy milk': [
    'soymilk',
    'soya milk',
    'soy drink',
    'leche de soja',
    'leche de soya',
    'bebida de soja',
    'حليب الصويا',
    'حليب الصويا النباتي',
  ],
  'almond milk': [
    'almondmilk',
    'almond breeze milk',
    'almond drink',
    'leche de almendras',
    'bebida de almendras',
    'حليب اللوز',
    'حليب لوز',
  ],
  'rice milk': [
    'rice drink',
    'leche de arroz',
    'bebida de arroz',
    'حليب الأرز',
  ],
  'coconut milk': [
    'coconutmilk',
    'coconut drink',
    'leche de coco',
    'bebida de coco',
    'حليب جوز الهند',
    'مشروب جوز الهند',
  ],
  'cashew milk': [
    'cashewmilk',
    'cashew drink',
    'leche de anacardos',
    'حليب الكاجو',
  ],
};

const _coconutCans = [
  'canned coconut milk',
  'tinned coconut milk',
  'coconut milk can',
  'can of coconut milk',
  'leche de coco en lata',
  'lata de leche de coco',
  'حليب جوز الهند المعلب',
  'حليب جوز الهند معلب',
];

String _drinkWords(String name) =>
    ' ${kitchenSearchKey(name).replaceAll(_separator, ' ')} '.replaceAll(
      ' mlk ',
      ' milk ',
    );

final _canLabels = _coconutCans.map(_drinkWords).toSet();

bool isCannedCoconutMilk(String name) =>
    _canLabels.any(_drinkWords(name).contains);

final _drinkLabels = {
  for (final entry in _plantDrinks.entries)
    for (final label in [entry.key, ...entry.value])
      ' ${kitchenSearchKey(label)} ': entry.key,
};

// Whitespace can join a drink name, but a comma between two ingredient
// fields must never turn "oat, milk" into a dairy-free ingredient.
final _drinkPhrase = RegExp(
  r'(^|[^\p{L}\p{N}])(?:' +
      _drinkLabels.keys
          .map(
            (label) => RegExp.escape(label.trim()).replaceAll(' ', r'[\s-]+'),
          )
          .join('|') +
      r')(?=$|[^\p{L}\p{N}])',
  unicode: true,
);

String withoutPlantDrinks(String text) =>
    kitchenSearchKey(text).replaceAll(_drinkPhrase, ' ');

/// Preserve the plant source even when a receipt adds a brand or carton size.
String? plantDrink(String name) {
  final words = _drinkWords(name);
  if (_canLabels.any(words.contains)) return null;
  for (final label in _drinkLabels.entries) {
    if (words.contains(label.key)) return label.value;
  }
  return null;
}

const _plainNames = <String, List<String>>{
  ..._plantDrinks,
  'canned coconut milk': _coconutCans,
  'eggplant': [
    'eggplants',
    'aubergine',
    'aubergines',
    'berenjena',
    'berenjenas',
    'باذنجان',
    'الباذنجان',
  ],
  'mango': [
    'mangoes',
    'mangos',
    'مانغا',
    'مانجا',
    'مانجو',
    'المانغا',
    'المانجو',
  ],
  'asparagus': ['espárragos', 'espárrago', 'هليون', 'الهليون'],
  'pumpkin': ['يقطين', 'اليقطين'],
  'pomegranates': ['pomegranate', 'granada', 'granadas', 'رمان', 'الرمان'],
  'ginger root': [
    'raíz de jengibre',
    'جذر زنجبيل',
    'جذر الزنجبيل',
    'زنجبيل طازج',
  ],
  'okra': ['quimbombó', 'بامية', 'باميا', 'البامية', 'الباميا'],
  'purslane': ['verdolaga', 'رجلة', 'الرجلة', 'بقلة', 'البقلة'],
  // An unqualified خوخ can mean a peach or a plum depending on dialect.
  'yellow peaches': [
    'yellow peach',
    'melocotón amarillo',
    'durazno amarillo',
    'دراق أصفر',
    'الدراق الأصفر',
  ],
  'plums': ['plum', 'ciruela', 'ciruelas', 'برقوق', 'البرقوق'],
  'watercress': ['berro', 'berros', 'جرجير الماء', 'جرجير مائي'],
  'turnips': ['turnip', 'nabo', 'nabos', 'لفت', 'اللفت'],
  'apricots': ['apricot', 'albaricoque', 'albaricoques', 'مشمش', 'المشمش'],
  'blueberries': [
    'blueberry',
    'arándanos azules',
    'arándano azul',
    'توت أزرق',
    'التوت الأزرق',
  ],
  'figs': ['fig', 'higo', 'higos', 'تين', 'التين'],
  'arugula': ['rúcula', 'جرجير', 'الجرجير'],
  'green bell pepper': [
    'green bell peppers',
    'pimiento verde dulce',
    'pimientos verdes dulces',
    'فليفلة خضرا',
    'فليفلة خضراء',
    'فلفل أخضر حلو',
    'الفلفل الأخضر الحلو',
  ],
  'blackberry': [
    'blackberries',
    'zarzamora',
    'zarzamoras',
    'توت العليق الأسود',
  ],
  'kale': ['col rizada', 'كرنب أجعد', 'الكرنب الأجعد', 'كيل'],
  'olives': ['olive', 'aceituna', 'aceitunas', 'زيتون', 'الزيتون'],
  'mushrooms': [
    'mushroom',
    'champiñón',
    'champiñones',
    'setas',
    'hongos',
    'فطر',
    'الفطر',
    'مشروم',
  ],
  'peanut': [
    'peanuts',
    'cacahuete',
    'cacahuetes',
    'maní',
    'cacahuate',
    'cacahuates',
    'فول سوداني',
    'الفول السوداني',
  ],
  'almond': ['almonds', 'almendra', 'almendras', 'لوز', 'اللوز'],
  'cashew': ['cashews', 'anacardo', 'anacardos', 'كاجو', 'الكاجو'],
  'almond butter': ['mantequilla de almendras', 'زبدة اللوز'],
  'cashew butter': ['mantequilla de anacardos', 'زبدة الكاجو'],
  'peanut butter': [
    'mantequilla de cacahuete',
    'mantequilla de cacahuetes',
    'mantequilla de cacahuate',
    'mantequilla de cacahuates',
    'mantequilla de maní',
    'زبدة الفول السوداني',
    'زبدة فول سوداني',
  ],
  'soy': ['soja', 'soya', 'صويا', 'الصويا'],
  'sesame': ['sésamo', 'ajonjolí', 'سمسم', 'السمسم'],
  'sesame tahini': ['tahini', 'sesame paste'],
  'chickpeas': ['chickpea', 'garbanzo beans', 'garbanzo bean'],
  'black beans': ['black bean'],
  'canned black beans': ['tinned black beans'],
  'tortillas': ['tortilla'],
  'celery': ['celery stalk', 'celery stalks'],
  'vegetable broth': ['veggie broth'],
  'vegetable stock': ['veggie stock'],
  'rolled oats': ['old fashioned oats', 'old-fashioned oats', 'rolled oat'],
  'steel-cut oats': [
    'steel cut oats',
    'steel-cut oatmeal',
    'steel cut oatmeal',
  ],
  'oats': ['oat'],
  'canned chickpeas': [
    'tinned chickpeas',
    'canned garbanzo beans',
    'tinned garbanzo beans',
  ],
  'lentils': ['lentil'],
  'red lentils': ['red lentil'],
  'cucumber': ['cucumbers'],
  'shrimp': [
    'prawn',
    'prawns',
    'gambas',
    'camarones',
    'camarón',
    'جمبري',
    'روبيان',
  ],
  'honey': ['miel', 'عسل', 'العسل'],
  'mayonnaise': ['mayonesa', 'mahonesa', 'مايونيز', 'المايونيز'],
  'wine': ['vino', 'vinos', 'نبيذ', 'النبيذ', 'أنبذة'],
  'beer': ['cerveza', 'cervezas', 'بيرة', 'البيرة', 'جعة', 'الجعة'],
  'wheat': ['trigo', 'قمح', 'القمح'],
  'meat': ['carne', 'لحم', 'لحمة', 'اللحم', 'اللحمة'],
  'beef': [
    'carne de res',
    'carne de vacuno',
    'carne de vaca',
    'لحم بقر',
    'لحم بقري',
    'اللحم البقري',
    'لحمة بقري',
  ],
  'veal': ['ternera', 'carne de ternera', 'لحم عجل', 'لحم العجل'],
  'lamb': ['cordero', 'carne de cordero', 'لحم ضأن', 'لحم خروف'],
  'pork': ['cerdo', 'carne de cerdo', 'لحم خنزير', 'لحم الخنزير'],
  'beef steak': [
    'filete de res',
    'bistec de res',
    'ستيك بقري',
    'شريحة لحم بقري',
  ],
  'veal steak': ['filete de ternera', 'شريحة لحم عجل'],
  'ground meat': [
    'minced meat',
    'meat mince',
    'carne molida',
    'carne picada',
    'لحم مفروم',
    'لحمة مفرومة',
    'اللحم المفروم',
    'اللحمة المفرومة',
  ],
  'ground beef': [
    'minced beef',
    'beef mince',
    'carne molida de res',
    'carne picada de ternera',
    'لحم بقري مفروم',
    'لحم بقر مفروم',
    'لحم مفروم بقري',
  ],
  'ground lamb': [
    'minced lamb',
    'lamb mince',
    'carne picada de cordero',
    'لحم غنم مفروم',
    'لحم ضأن مفروم',
  ],
  'ground chicken': [
    'minced chicken',
    'chicken mince',
    'pollo molido',
    'pollo picado',
    'دجاج مفروم',
  ],
  'turkey': ['pavo', 'pava', 'ديك رومي', 'الديك الرومي', 'ديك حبش', 'حبش'],
  'ground turkey': [
    'minced turkey',
    'turkey mince',
    'pavo molido',
    'ديك رومي مفروم',
  ],
  'ground pork': [
    'minced pork',
    'pork mince',
    'cerdo molido',
    'لحم خنزير مفروم',
  ],
  'seafood': [
    'mariscos',
    'marisco',
    'مأكولات بحرية',
    'المأكولات البحرية',
    'ثمار البحر',
    'فواكه البحر',
  ],
  'fish': ['pescado', 'سمك', 'السمك', 'سمكة', 'سمك طازج', 'سمكة طازجة'],
  'fish fillet': [
    'fish fillets',
    'filete de pescado',
    'filetes de pescado',
    'فيليه سمك',
    'سمك فيليه',
  ],
  'tuna': ['atún', 'تونة', 'التونة', 'تونة طازجة', 'سمك التونة', 'سمك تونة'],
  'tuna steak': ['tuna steaks', 'filete de atún', 'شريحة تونة'],
  'canned tuna': [
    'tinned tuna',
    'tuna can',
    'tuna in oil',
    'tuna in water',
    'atún en lata',
    'atún en conserva',
    'تونة معلبة',
    'علبة تونة',
  ],
  'canned salmon': [
    'tinned salmon',
    'cnd salmon',
    'salmon can',
    'can of salmon',
    'salmón en lata',
    'salmón en conserva',
    'سلمون معلب',
    'علبة سلمون',
  ],
  'canned chicken': [
    'tinned chicken',
    'cnd chicken',
    'chicken can',
    'can of chicken',
    'pollo en lata',
    'pollo en conserva',
    'دجاج معلب',
    'علبة دجاج',
  ],
  'cod': ['cod fillet', 'bacalao fresco', 'سمك القد'],
  'walnut': ['walnuts', 'nuez', 'nueces', 'جوز', 'الجوز'],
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
  'rice': ['arroz', 'أرز', 'رز', 'الأرز'],
  'onion': ['cebolla', 'بصل', 'onions', 'cebollas', 'البصل', 'بصلة'],
  'garlic': ['ajo', 'ثوم', 'ajos', 'الثوم'],
  'olive oil': ['aceite de oliva', 'زيت زيتون', 'زيت الزيتون'],
  'salt': ['sal', 'ملح', 'الملح'],
  'pepper': ['pimienta'],
  'lime': ['lima', 'ليمون أخضر', 'limes', 'limas', 'الليمون الأخضر'],
  'pasta': ['معكرونة', 'مكرونة', 'المعكرونة', 'المكرونة'],
  'cheese': ['queso', 'جبن', 'quesos', 'جبنة', 'الجبن', 'الجبنة'],
  'milk': ['leche', 'حليب', 'الحليب'],
  'eggs': ['huevos', 'بيض', 'egg', 'huevo', 'بيضة', 'البيض'],
  'spinach': ['espinacas', 'سبانخ', 'espinaca', 'السبانخ'],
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
  'lemon juice': [
    'jugo de limón',
    'zumo de limón',
    'عصير ليمون',
    'عصير الليمون',
  ],
  'lime juice': [
    'jugo de lima',
    'zumo de lima',
    'عصير ليمون أخضر',
    'عصير اللايم',
  ],
  'orange juice': [
    'jugo de naranja',
    'zumo de naranja',
    'عصير البرتقال',
    'عصير برتقال',
  ],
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
  'salmon fillet': ['salmon fillets', 'filete de salmón', 'فيليه سلمون'],
  'salmon steak': ['salmon steaks', 'rodaja de salmón', 'شريحة سلمون'],
  'smoked salmon': ['salmón ahumado', 'سلمون مدخن'],
  'chicken': ['pollo', 'دجاج', 'الدجاج'],
  'yogurt': ['yoghurt', 'yogur', 'زبادي', 'الزبادي'],
};

// Varieties can supply the same meal without being interchangeable on a list.
const _varieties = <String, List<List<String>>>{
  'pepper': [
    ['black pepper', 'pimienta negra', 'فلفل أسود', 'الفلفل الأسود'],
  ],
  'salt': [
    ['table salt', 'sal de mesa', 'ملح الطعام'],
    ['sea salt', 'sal marina', 'ملح البحر', 'ملح بحري'],
  ],
  'rice': [
    ['white rice', 'arroz blanco', 'أرز أبيض'],
    ['brown rice', 'arroz integral', 'أرز بني'],
    ['basmati rice', 'arroz basmati', 'أرز بسمتي', 'رز بسمتي'],
    ['jasmine rice'],
    ['arborio rice', 'arborio'],
  ],
  'onion': [
    ['yellow onion', 'yellow onions', 'cebolla amarilla', 'بصل أصفر'],
    ['red onion', 'red onions', 'cebolla roja', 'بصل أحمر'],
    ['white onion', 'white onions', 'cebolla blanca', 'بصل أبيض'],
  ],
  'pasta': [
    ['penne', 'penne pasta'],
    ['spaghetti', 'spaghetti pasta', 'espaguetis', 'سباغيتي'],
  ],
  'cheese': [
    ['cheddar', 'cheddar cheese', 'queso cheddar', 'جبن شيدر'],
  ],
  'spinach': [
    ['baby spinach', 'espinacas baby'],
  ],
};

final _names = {
  for (final entry in _plainNames.entries)
    entry.key: [
      ...entry.value,
      for (final group in _varieties[entry.key] ?? const <List<String>>[])
        ...group,
    ],
};

final _shoppingNames = {
  for (final entry in _plainNames.entries)
    for (final name in entry.value) kitchenSearchKey(name): entry.key,
  for (final groups in _varieties.values)
    for (final group in groups)
      for (final name in group) kitchenSearchKey(name): group.first,
};

/// Keep the specific variety when translating a receipt for catalog lookup.
String receiptLookupName(String name) {
  final folded = kitchenSearchKey(name);
  return _translatedProducts[folded] ?? shoppingKey(folded);
}

/// Only catalog labels are suitable for a suggested question. Never turn
/// an arbitrary receipt line or a private note into a prompt.
String? catalogShoppingName(String name) {
  final key = shoppingKey(name);
  return _plainNames.containsKey(key) || _shoppingNames.containsKey(key)
      ? key
      : null;
}

String shoppingKey(String name) {
  final folded = kitchenSearchKey(name).replaceAll(RegExp(r'\s+'), ' ');
  return _shoppingNames[folded] ?? folded;
}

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

// A specific grain or pasta shape can supply a generic recipe. Keep its own
// key as well so a request for risotto cannot consume an unrelated rice lot.
final _specificGrains = {
  for (final base in ['rice', 'pasta'])
    for (final names in _varieties[base]!) names.first: base,
};

String _recipeKey(String name) {
  final exact = shoppingKey(name);
  return _specificGrains.containsKey(exact) ? exact : ingredientKey(name);
}

String recipeFoodKey(String name) {
  final direct = _recipeKey(name);
  if (_names.containsKey(direct)) return direct;
  final base = direct
      .split(RegExp(r'\s+'))
      .where((word) => !_modifiers.contains(word))
      .join(' ');
  return base.isEmpty ? direct : _recipeKey(base);
}

const _translatedProducts = <String, String>{
  'leche entera': 'milk',
  'leche semidesnatada': 'milk',
  'حليب كامل الدسم': 'milk',
  'حليب قليل الدسم': 'milk',
  'tomate roma': 'tomatoes',
  'tomates roma': 'tomatoes',
  'طماطم روما': 'tomatoes',
};

// One-way matches. Plain bread cannot stand in for a whole wheat loaf.
const _supplies = <String, String>{
  ..._translatedProducts,
  'canned chickpeas': 'chickpeas',
  'canned black beans': 'black beans',
  'vegetable stock': 'vegetable broth',
  'rolled oats': 'oats',
  'red lentils': 'lentils',
  'fish fillet': 'fish',
  'tuna steak': 'tuna',
  'chicken breast': 'chicken',
  'chicken thighs': 'chicken',
  'greek yogurt': 'yogurt',
  '1% milk': 'milk',
  '2% milk': 'milk',
  'skim milk': 'milk',
  'skimmed milk': 'milk',
  'roma tomato': 'tomatoes',
  'roma tomatoes': 'tomatoes',
  'salmon fillet': 'salmon',
  'salmon steak': 'salmon',
  'wheat bread': 'bread',
  'white bread': 'bread',
};

final _proteinCans = {
  for (final key in ['canned salmon', 'canned chicken', 'canned tuna'])
    for (final label in [key, ..._plainNames[key]!]) _drinkWords(label): key,
};

String? cannedProteinKey(String name) {
  final words = _drinkWords(name);
  for (final label in _proteinCans.entries) {
    if (words.contains(label.key)) return label.value;
  }
  return null;
}

bool needsCanLabel(String name) =>
    isCannedCoconutMilk(name) || cannedProteinKey(name) != null;

// Some seafood cans explicitly require refrigeration even before opening.
// https://ask.fsis.usda.gov/article/What-does-shelf-stable-mean
bool keepRefrigerated(String name) => RegExp(
  r'keep refrigerated|mantener refrigerad[oa]|يحفظ مبرد|يحفظ في الثلاجة',
).hasMatch(kitchenSearchKey(name));

/// Require a full food name. "Ground" alone can also describe coffee or spices.
String? freshProteinKey(String name) {
  final key = recipeFoodKey(name);
  return switch (key) {
    'meat' ||
    'beef' ||
    'veal' ||
    'lamb' ||
    'pork' ||
    'beef steak' ||
    'veal steak' ||
    'ground meat' ||
    'ground beef' ||
    'ground lamb' ||
    'ground chicken' ||
    'ground turkey' ||
    'ground pork' ||
    'fish' ||
    'fish fillet' ||
    'tuna' ||
    'tuna steak' ||
    'salmon' ||
    'salmon fillet' ||
    'salmon steak' ||
    'cod' => key,
    _ => null,
  };
}

/// English lookup for local storage and freshness suggestions only.
/// Keep specific product names when they already have a catalog entry.
String groceryLookupName(String name) {
  final canned = cannedProteinKey(name);
  if (canned != null) return canned;
  final protein = freshProteinKey(name);
  if (protein != null) return protein;
  if (isCookedRice(name)) return 'cooked rice';
  if (isCannedCoconutMilk(name)) return 'canned coconut milk';
  final drink = plantDrink(name);
  if (drink != null) return drink;
  final folded = kitchenSearchKey(name);
  final key = _translatedProducts[folded] ?? _aliases[folded] ?? folded;
  if (key == 'salt') return shoppingKey(folded);
  if (key == 'pepper') return shoppingKey(folded);
  if (key == 'cheese' && folded.contains('cheddar')) return 'cheddar cheese';
  return key;
}

Iterable<String> suppliedIngredients(String grocery) sync* {
  final key = recipeFoodKey(grocery);
  if (key.isEmpty) return;
  yield key;
  final broader = _supplies[key] ?? _specificGrains[key];
  if (broader != null) yield broader;
}

Set<String> recipeStock(Iterable<String> groceries) =>
    groceries.expand(suppliedIngredients).toSet();

/// A cached dish or a route can outlive the inventory that supplied it.
Recipe recipeWithStock(Recipe recipe, Set<String> available, Set<String> soon) {
  final ingredients = recipe.ingredients.map((ingredient) {
    final key = recipeFoodKey(ingredient.name);
    final have = available.contains(key);
    return ingredient.copyWith(
      available: have,
      useSoon: have && soon.contains(key),
    );
  }).toList();
  return Recipe(
    id: recipe.id,
    title: recipe.title,
    description: recipe.description,
    cookingMinutes: recipe.cookingMinutes,
    heroEmoji: recipe.heroEmoji,
    tags: recipe.tags,
    steps: recipe.steps,
    ingredients: ingredients,
    imageUrl: recipe.imageUrl,
  );
}

final _separator = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

// Arabic attaches “with” and “and” to the article, as in دجاج بالجعة.
// Keep these forms for matching within dishes, outside the grocery catalog.
final _exclusionNames = {
  for (final entry in _names.entries)
    entry.key: {
      for (final name in entry.value.map(kitchenSearchKey)) ...[
        ' $name ',
        if (name.startsWith('ال')) ...[' ب$name ', ' و$name '],
      ],
    },
};

/// Check the original wording as well as the names used by the recipe book.
/// Match translated phrases at word boundaries so Spanish sal skips salmon.
bool containsExcludedIngredient(String text, Iterable<String> exclude) {
  if (exclude.isEmpty) return false;
  final folded = kitchenSearchKey(text);
  final words = ' ${folded.replaceAll(_separator, ' ')} ';
  for (final entry in exclude) {
    final term = kitchenSearchKey(entry);
    if (term.isEmpty) continue;
    if ((term == 'sesame seeds' || term == 'sesame seed') &&
        words.contains(' sesame tahini ')) {
      return true;
    }
    final key = ingredientKey(term);
    if ((key == 'fish' || key == 'seafood') &&
        (words.contains(' tuna ') || words.contains(' salmon '))) {
      return true;
    }
    final variants = _exclusionNames[key];
    if (variants == null) {
      if (folded.contains(term)) return true;
      continue;
    }
    if (folded.contains(key)) return true;
    if (variants.any(words.contains)) return true;
  }
  return false;
}
