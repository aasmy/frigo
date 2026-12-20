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
];

const conversationRecipes = [...kRecipeTemplates, ...chatMethods];
