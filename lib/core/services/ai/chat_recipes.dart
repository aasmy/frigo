import '../../models/user_preferences.dart';
import 'recipe_templates.dart';

/// These methods have no measured cooking time or illustrated recipe card.
/// Keep them in English conversation and out of timed searches.
const _plant = {
  DietPreference.none,
  DietPreference.vegetarian,
  DietPreference.vegan,
  DietPreference.pescatarian,
  DietPreference.halal,
};

const _cold = ['No cook', 'Vegan', 'Vegetarian'];
const _vegetarian = {
  DietPreference.none,
  DietPreference.vegetarian,
  DietPreference.pescatarian,
  DietPreference.halal,
};
const _coldBreakfast = ['Breakfast', 'Vegetarian', 'No cook'];
const _rinse = 'Rinse the produce under running water before cutting.';

const chatMethods = [
  RecipeTemplate(
    id: 'chat-red-lentil-soup',
    title: 'Red Lentil Soup',
    emoji: '🍲',
    description: 'Soft red lentils with cumin and a bright lemon finish.',
    minutes: 0,
    coreIngredients: ['red lentils', 'onion'],
    pantryIngredients: ['garlic', 'cumin', 'olive oil', 'lemon', 'salt'],
    diets: _plant,
    tags: ['Vegan', 'Vegetarian'],
    steps: [
      'Pick over the lentils and rinse them. $_rinse',
      'Soften chopped onion in olive oil. Stir in minced garlic and cumin until fragrant.',
      'Add the lentils and cook in water following the package directions. Simmer until the lentils are completely soft and starting to break down.',
      'Mash against the side of the pot for a thicker soup, or stir in hot water to loosen it. Finish with salt and lemon juice.',
    ],
  ),
  RecipeTemplate(
    id: 'chat-tomato-soup',
    title: 'Tomato Soup',
    emoji: '🍅',
    description: 'A rustic tomato soup with softened onion and garlic.',
    minutes: 0,
    coreIngredients: ['tomatoes', 'onion'],
    pantryIngredients: ['garlic', 'olive oil', 'salt', 'pepper'],
    diets: _plant,
    tags: ['Vegan', 'Vegetarian'],
    steps: [
      '$_rinse Finely chop the onion and roughly chop the tomatoes, saving their juices.',
      'Soften the onion in olive oil over gentle heat. Stir in chopped garlic until fragrant.',
      'Add the tomatoes and their juices. Simmer, stirring occasionally, until the tomatoes collapse.',
      'Crush the tomatoes against the pot with a wooden spoon. Stir in water to loosen the soup as needed, heat through and season with salt and pepper.',
    ],
  ),
  RecipeTemplate(
    id: 'chat-chickpea-salad',
    title: 'Chickpea Salad',
    emoji: '🥗',
    description: 'Crisp cucumber, tomatoes and chickpeas with lemon dressing.',
    minutes: 0,
    coreIngredients: ['canned chickpeas', 'cucumber', 'tomatoes'],
    pantryIngredients: ['lemon', 'olive oil', 'parsley', 'salt', 'pepper'],
    diets: _plant,
    tags: _cold,
    steps: [
      'Drain and rinse ready-to-eat canned chickpeas. $_rinse',
      'Whisk lemon juice with olive oil, salt and pepper. Toss the chickpeas in the dressing while you chop the vegetables.',
      'Dice the cucumber and tomatoes, chop the parsley and fold everything together just before serving.',
    ],
  ),
  RecipeTemplate(
    id: 'chat-cucumber-salad',
    title: 'Cucumber Salad',
    emoji: '🥒',
    description: 'Thin cucumber slices tossed with fresh dill and lemon.',
    minutes: 0,
    coreIngredients: ['cucumber', 'dill'],
    pantryIngredients: ['lemon', 'olive oil', 'salt', 'pepper'],
    diets: _plant,
    tags: _cold,
    steps: [
      '$_rinse Thinly slice the cucumber and pat the slices dry.',
      'Chop the dill and whisk it with lemon juice, olive oil and pepper.',
      'Toss the cucumber with the dressing and season with salt just before serving so it stays crisp.',
    ],
  ),
  RecipeTemplate(
    id: 'chat-hummus',
    title: 'Hummus',
    emoji: '🫘',
    description: 'Smooth chickpea dip with sesame tahini, garlic and lemon.',
    minutes: 0,
    coreIngredients: ['canned chickpeas', 'sesame tahini'],
    pantryIngredients: ['lemon', 'garlic', 'olive oil', 'salt'],
    diets: _plant,
    tags: _cold,
    steps: [
      'Drain and rinse ready-to-eat canned chickpeas. $_rinse',
      'Whisk the tahini with lemon juice and crushed garlic. Gradually whisk in cold water until the mixture turns pale and creamy.',
      'Blend with the chickpeas and salt until smooth. Loosen with cold water as needed and swirl olive oil over the top.',
    ],
  ),
  RecipeTemplate(
    id: 'chat-guacamole',
    title: 'Guacamole',
    emoji: '🥑',
    description: 'Chunky avocado dip with lime, onion and cilantro.',
    minutes: 0,
    coreIngredients: ['avocado', 'lime'],
    pantryIngredients: ['onion', 'cilantro', 'salt'],
    diets: _plant,
    tags: _cold,
    steps: [
      '$_rinse Finely chop the onion and cilantro. Stir the onion into lime juice with salt.',
      'Remove the avocado skin and pit. Mash the flesh into the lime mixture with a fork, leaving some texture.',
      'Fold in the cilantro and serve while the guacamole is bright green.',
    ],
  ),
  RecipeTemplate(
    id: 'chat-black-bean-tacos',
    title: 'Black Bean Tacos',
    emoji: '🌮',
    description: 'Warm cumin beans with tomatoes, cilantro and lime.',
    minutes: 0,
    coreIngredients: ['canned black beans', 'tortillas'],
    pantryIngredients: ['tomatoes', 'cilantro', 'lime', 'cumin', 'olive oil'],
    diets: _plant,
    tags: ['Vegetarian', 'Vegan'],
    steps: [
      '$_rinse Dice the tomatoes, chop the cilantro and toss them with lime juice.',
      'Drain and rinse the canned black beans. Warm the cumin in olive oil in a skillet, add the beans and heat through.',
      'Mash some of the beans against the pan so the filling holds together. Heat the tortillas as directed on the package.',
      'Spoon the beans onto the tortillas, top with the tomato mixture and fold to serve.',
    ],
  ),
  RecipeTemplate(
    id: 'chat-cheese-quesadilla',
    title: 'Cheese Quesadilla',
    emoji: '🧀',
    description: 'A crisp folded tortilla with melted cheese.',
    minutes: 0,
    coreIngredients: ['tortillas', 'cheese'],
    pantryIngredients: ['olive oil'],
    diets: _vegetarian,
    tags: ['Vegetarian'],
    steps: [
      'Grate the cheese. Start with cooked tortillas and follow their package instructions for heating.',
      'Brush a skillet with olive oil and set it over medium heat. Lay the tortilla flat and scatter cheese on the part closest to you.',
      'Fold over the bare side. Turn with a spatula once golden and cook until crisp with melted cheese inside.',
      'Transfer to a board and let the filling settle before slicing.',
    ],
  ),
  RecipeTemplate(
    id: 'chat-tuna-sandwich',
    title: 'Tuna Sandwich',
    emoji: '🥪',
    description: 'Lemony canned tuna with crunchy celery on bread.',
    minutes: 0,
    coreIngredients: ['canned tuna', 'bread'],
    pantryIngredients: ['celery', 'lemon', 'olive oil', 'pepper'],
    diets: {
      DietPreference.none,
      DietPreference.pescatarian,
      DietPreference.halal,
    },
    tags: ['No cook', 'Seafood'],
    steps: [
      '$_rinse Finely chop the celery. Drain ready-to-eat canned tuna and flake it into a clean bowl.',
      'Stir in the celery, lemon juice, olive oil and pepper. Press gently with a fork so the filling holds together.',
      'Spread the tuna mixture on bread and close the sandwich. Serve immediately or refrigerate promptly.',
    ],
  ),
  RecipeTemplate(
    id: 'chat-garlic-spaghetti',
    title: 'Garlic & Olive Oil Spaghetti',
    emoji: '🍝',
    description: 'Spaghetti coated in a silky garlic and olive oil sauce.',
    minutes: 0,
    coreIngredients: ['spaghetti', 'garlic', 'olive oil'],
    pantryIngredients: ['parsley', 'salt'],
    diets: _plant,
    tags: ['Vegetarian', 'Vegan'],
    steps: [
      '$_rinse Chop the parsley and thinly slice the peeled garlic.',
      'Cook the spaghetti in salted boiling water as directed on the package. Save some cooking water before draining.',
      'Gently warm the garlic in olive oil in a wide skillet. Take it off the heat when fragrant and pale gold.',
      'Toss in the drained spaghetti. Gradually stir in the reserved water until the sauce clings to the strands. Finish with parsley and serve immediately.',
    ],
  ),
  RecipeTemplate(
    id: 'chat-mushroom-risotto',
    title: 'Mushroom Risotto',
    emoji: '🍄',
    description: 'Arborio rice with browned mushrooms and vegetable broth.',
    minutes: 0,
    coreIngredients: ['arborio rice', 'mushrooms', 'vegetable broth'],
    pantryIngredients: ['olive oil', 'onion', 'parsley', 'pepper'],
    diets: _plant,
    tags: ['Vegetarian', 'Vegan'],
    steps: [
      'Start with store-bought edible mushrooms. $_rinse Pat the mushrooms dry and slice them. Chop the onion and parsley.',
      'Keep the vegetable broth hot in a saucepan. Brown the mushrooms in olive oil in a wide pan and transfer to a clean plate.',
      'Soften the onion in the pan, then stir in the dry Arborio rice to coat the grains. Gradually stir in hot broth, letting the rice absorb it between additions.',
      'Follow the rice package directions and cook until tender and creamy. Fold in the mushrooms, heat through and serve immediately with parsley and pepper.',
    ],
  ),
  RecipeTemplate(
    id: 'chat-overnight-oats',
    title: 'Overnight Oats',
    emoji: '🥣',
    description: 'Chilled oats with apple and cinnamon.',
    minutes: 0,
    coreIngredients: ['rolled oats', 'milk'],
    pantryIngredients: ['apples', 'cinnamon'],
    diets: _vegetarian,
    tags: _coldBreakfast,
    steps: [
      'Choose rolled oats labelled for overnight soaking without cooking. Follow the package directions and use cold pasteurized milk.',
      'Stir the oats, milk and cinnamon together in a clean container. Cover and refrigerate immediately. Leave to soften overnight in the refrigerator, never on the counter.',
      'In the morning, rinse the apples under running water, core and chop them. Stir the chilled oats, top with the apples and serve cold.',
    ],
  ),
  RecipeTemplate(
    id: 'chat-spinach-banana-smoothie',
    title: 'Spinach & Banana Smoothie',
    emoji: '🥤',
    description: 'A creamy green smoothie with banana and cold milk.',
    minutes: 0,
    coreIngredients: ['spinach', 'bananas', 'milk'],
    pantryIngredients: [],
    diets: _vegetarian,
    tags: _coldBreakfast,
    steps: [
      'Start with fresh spinach suitable for eating raw. Rinse it under running water unless labelled ready to eat. Rinse and peel the bananas.',
      'Blend the spinach with cold pasteurized milk in a clean blender until the leaves are finely blended.',
      'Add the bananas and blend until creamy, adding more milk if needed to help it pour. Serve immediately.',
    ],
  ),
  RecipeTemplate(
    id: 'chat-banana-pancakes',
    title: 'Banana Pancakes',
    emoji: '🥞',
    description: 'Soft banana oat pancakes with cinnamon.',
    minutes: 0,
    coreIngredients: ['bananas', 'rolled oats', 'eggs'],
    pantryIngredients: ['cinnamon', 'olive oil'],
    diets: _vegetarian,
    tags: ['Breakfast', 'Vegetarian'],
    steps: [
      'Choose rolled oats suitable for eating without cooking. Rinse and peel ripe bananas. Blend the oats, bananas, eggs and cinnamon into a pourable batter. Do not taste raw batter.',
      'Wash hands and clean equipment after handling raw eggs. Brush a skillet with olive oil over medium heat.',
      'Pour small rounds of batter into the pan. Turn when the edges hold together and cook until set throughout. Check the center with a food thermometer against the safe temperature for egg dishes.',
      'Use a clean spatula to transfer the pancakes to a clean plate. Serve warm.',
    ],
  ),
];

const conversationRecipes = [...kRecipeTemplates, ...chatMethods];

/// Match a short reference such as “that sandwich” against a selected title.
final chatDishNouns = chatMethods
    .map((item) => RegExp.escape(item.title.split(' ').last.toLowerCase()))
    .toSet()
    .join('|');
