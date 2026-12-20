import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/features/assistant/dish_description.dart';

void main() {
  test('ingredient combinations identify a single reviewed recipe', () {
    for (final (description, dish) in [
      (
        'i fancy rice topped with avocado and chicken',
        'chicken-avocado-rice-bowl',
      ),
      ('show me pasta with chicken and melted cheese', 'creamy-chicken-pasta'),
      ('a folded veggie omelet with tomatoes for brunch', 'vegetable-omelette'),
      ('eggs and avocado on bread for breakfast', 'avocado-egg-toast'),
      (
        'chicken thighs carrots and onions for supper',
        'one-pan-chicken-vegetables',
      ),
      (
        'dinner idea using tomato sauce pasta and spinach',
        'tomato-spinach-pasta',
      ),
      (
        'a bowl of greek yoghurt with apple slices for breakfast',
        'greek-yogurt-breakfast-bowl',
      ),
      (
        'share an idea for rice with salmon and a squeeze of lime',
        'salmon-rice-bowl',
      ),
    ]) {
      expect(describedDish(description), 'local-$dish', reason: description);
    }
  });

  test('do not discard constraints or change the requested action', () {
    for (final input in [
      'show me salmon on rice for 2 people',
      'salmon and rice for dinner without spinach',
      'salmon on rice with asparagus for dinner',
      'i want chicken avocado and rice with prawns',
      'i want a creamy chicken pasta recipe without dairy',
      'rice and salmon for dinner or chicken and rice',
      'share a recipe for avocado and egg toast with my friend',
      'do we have salmon and rice for dinner',
      'calories in chicken avocado rice bowl',
      'does my child with allergies need a different omelet',
      'is leftover salmon on rice safe for lunch',
      'i need a three minute dish with vegetables and chicken',
      'i need one chicken and vegetables',
      'put the chicken and rice bowl on my list',
      'banana and egg toast for breakfast',
    ]) {
      expect(describedDish(input), isNull, reason: input);
    }
  });
}
