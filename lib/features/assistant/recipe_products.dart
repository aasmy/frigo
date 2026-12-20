import '../../core/services/recipes/ingredients.dart';

// Membership is directional. Tahini contains sesame, but whole sesame
// seeds cannot fill a tahini requirement in Kitchen.
bool recipeIncludes(String listed, String request) {
  if (listed.startsWith('canned ') && request.startsWith('fresh ')) {
    return false;
  }
  final key = recipeFoodKey(request);
  if (suppliedIngredients(listed).contains(key)) return true;
  return switch (key) {
    'tuna' => listed == 'canned tuna',
    'vegetable stock' => listed == 'vegetable broth',
    'fish' => listed == 'canned tuna' || listed == 'salmon',
    'soy' => listed == 'soy sauce',
    'sesame' || 'sesame seed' || 'sesame seeds' => listed == 'sesame tahini',
    _ => false,
  };
}
