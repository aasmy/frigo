import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/features/assistant/dish_description.dart';

void main() {
  test('ingredient combinations identify a single reviewed recipe', () {
    for (final (description, dish) in [
      (
        'what can we make from apple banana and greek yogurt',
        'greek-yogurt-breakfast-bowl',
      ),
      (
        'we have cheese eggs and spinach. what can i make',
        'vegetable-omelette',
      ),
      (
        'a greek yoghurt bowl with fruit would be nice',
        'greek-yogurt-breakfast-bowl',
      ),
      ('avocado egg toast sounds good for breakfast', 'avocado-egg-toast'),
      (
        'any chance of getting the full recipe for creamy pasta with chicken',
        'creamy-chicken-pasta',
      ),
      (
        'how can we put together eggs and avocado on bread',
        'avocado-egg-toast',
      ),
      (
        'for lunch can we get spinach tossed through pasta with tomatoes',
        'tomato-spinach-pasta',
      ),
      (
        'help us put together garlic chicken and avocado over rice',
        'chicken-avocado-rice-bowl',
      ),
      ('mind sharing a recipe for salmon on a bed of rice', 'salmon-rice-bowl'),
      (
        "we're in the mood for a veggie omelet with tomatoes",
        'vegetable-omelette',
      ),
      (
        'can i see how to make cheesy pasta with chicken from scratch',
        'creamy-chicken-pasta',
      ),
      (
        'i would love to cook pasta with chicken in a milk sauce',
        'creamy-chicken-pasta',
      ),
      (
        'we could go for greek yoghurt with bananas this morning',
        'greek-yogurt-breakfast-bowl',
      ),
      (
        'how do we roast chicken thighs alongside carrots and onion',
        'one-pan-chicken-vegetables',
      ),
      ('tell us how you make eggs with avocado on toast', 'avocado-egg-toast'),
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

  test(
    'resolve whole dishes from names, pantry products and method requests',
    () {
      for (final (request, id) in [
        ('help me turn cucumbers and dill into a salad', 'cucumber-salad'),
        ('how would i prepare soup from tomatoes and garlic', 'tomato-soup'),
        (
          'talk us through making soup with cumin and lentils',
          'red-lentil-soup',
        ),
        (
          'share a recipe for a salad of tinned garbanzo beans',
          'chickpea-salad',
        ),
        ('what recipe uses sesame paste and chickpeas', 'hummus'),
        (
          'i have avocados and cilantro and want to turn them into a dip',
          'guacamole',
        ),
        (
          'guide me through your method for making guacamole with lime',
          'guacamole',
        ),
      ]) {
        expect(describedDish(request), 'chat-$id', reason: request);
      }
      for (final q in [
        'share the hummus recipe with the family',
        'can you make soup from tomatoes and a can of corn',
        'show us a salad of chickpeas and canned tomatoes',
        'make a salad of raw chickpeas',
        'make a cucumber and dill salad with blue cheese',
        'could we cook a red lentil stew with cumin',
        'i want lentil soup minus the onion',
        'what recipe uses lime and avocado and only those',
        'walk me through making a hummus cake',
        'show us how to prepare hummus with dry chickpeas',
        'make a soup with tomatoes and red lentils',
        'give us a timer for the tomato soup',
      ]) {
        expect(describedDish(q), isNull, reason: q);
      }
    },
  );

  test('do not discard constraints or change the requested action', () {
    expect(
      describedDish('which recipe uses lentils with cumin and onion'),
      'chat-red-lentil-soup',
    );
    expect(
      describedDish('we love dill. could we see your cucumber salad recipe'),
      'chat-cucumber-salad',
    );
    for (final input in [
      'we have cheese eggs and spinach but no onions. what can i make',
      'is there hummus',
      'we love bacon. could we see your cucumber salad recipe',
      'do we have cucumber salad',
      'is there any red lentil soup in the pantry',
      'a greek yoghurt bowl with passion fruit would be nice',
      'we could go for greek yogurt and bananas but no apple',
      'help us make avocado toast with fried eggs and bacon',
      'how do we roast chicken breasts alongside vegetables',
      'teach me how to roast chicken thighs in the microwave',
      'show me a way to make creamy pasta with chicken in 15 minutes',
      'mind sharing a recipe for salmon and rice with my roommate',
      'tell me how to order pasta with spinach and tomatoes',
      'we fancy cheesy chicken pasta for five',
      'tell me how much protein is in eggs on avocado toast',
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
