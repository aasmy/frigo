import 'dart:ui' show Locale;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../core/providers/service_providers.dart';
import '../../core/models/user_preferences.dart';
import '../../core/services/ai/recipe_templates.dart';
import '../../core/services/recipes/recipe_diet.dart';
import '../../core/services/frigo_api.dart';
import '../../l10n/generated/app_localizations.dart';
import 'qualitative_reply.dart';

enum Specialty {
  cook,
  recipe,
  nutrition,
  pantry,
  health,
  vision,
  other,
  state,
  batch,
  label,
  stock,
  shopping,
  dates,
  storage,
  allergen,
}

const storageGuidance =
    'I can’t confirm this food is safe. Don’t taste it to check. '
    'If you’re unsure how it was stored, throw it out.';

// The specialist classifiers are limited to the private English trial.
// The classifier can choose a key but cannot supply text or measurements.
const _englishHelp = {
  Specialty.state:
      'Match the weight to the food’s preparation. I can check a raw ingredient '
      'if you send its name and raw edible weight in grams. I can’t convert '
      'a cooked weight back to a raw weight.',
  Specialty.batch:
      'For a shared dish, record the ingredients and their weights, then weigh '
      'the finished dish and your portion separately, without the containers. '
      'I can check individual raw ingredients here, but I can’t calculate your '
      'share of a mixed dish.',
  Specialty.label:
      'Check the serving size and servings per container on the nutrition label. '
      'Look for a heading that says whether the values are per serving or per '
      'package. I can’t verify this product from its name alone.',
  Specialty.stock:
      'Open Kitchen and search for the item to check your saved quantity. '
      'I haven’t checked your stock from this chat.',
  Specialty.shopping:
      'Open Shopping to review your list and add or remove items. '
      'I haven’t changed your list.',
  Specialty.dates:
      'Open Kitchen and select the item to check its saved date. '
      'A date alone can’t tell you whether food is safe to eat.',
  Specialty.storage: storageGuidance,
};

// Only carry a caution through a short follow-up about the same food.
// Local emergency detection and explicit new measurements take priority.
final _cautionFollowUp = RegExp(
  r'^(?:(?:and |but )?(?:what if i |can i |could i |should i |is it (?:safe|ok|okay) to )'
  r'(?:just |still |only )?(?:eat|try|taste|reheat|cook|boil|freeze|wash|rinse|toast|microwave|bake|fry|serve) '
  r'(?:it|them|some|a little|a bite)(?: anyway| again| thoroughly| first| instead)?|'
  r'(?:what if i |can i |could i )(?:just )?(?:cut|scrape|trim) (?:it|that|the (?:spot|mou?ld)) off|'
  r'(?:even |what about |how about )?(?:just )?(?:a little|a bite|a taste|a small amount)|'
  r'is (?:it|that) (?:safe|ok|okay)(?: now)?)[?.!]*$',
  caseSensitive: false,
);

Specialty? followUpCaution(Specialty? previous, String question) {
  if (previous != Specialty.storage &&
      previous != Specialty.health &&
      previous != Specialty.allergen) {
    return null;
  }
  return _cautionFollowUp.hasMatch(question) ? previous : null;
}

String? preparationGuidance(String question) {
  final text = question.toLowerCase();
  final logging = RegExp(
    r'\b(?:food log|food diary|log the weight|track the weight)\b',
  ).hasMatch(text);
  final raw = RegExp(r'\b(?:raw|uncooked|dry)\b').hasMatch(text);
  final prepared = RegExp(
    r'\b(?:cooked|boiled|roasted|steamed|grilled|baked)\b',
  ).hasMatch(text);
  final comparing =
      raw && prepared && RegExp(r'\bweigh(?:t|ed)?\b').hasMatch(text);
  return comparing || (logging && (raw || prepared))
      ? _englishHelp[Specialty.state]
      : null;
}

typedef RouteDecision = ({Set<Specialty> intents, String? dish});
typedef IntentLookup = Future<RouteDecision> Function(String question);

/// No production origin, identity, history, pantry or camera data enters
/// this trial. The router can name specialists but cannot supply replies.
final intentLookupProvider = Provider<IntentLookup?>((ref) {
  if (!ref.watch(localChatPreviewProvider) ||
      !const bool.fromEnvironment('FRIGO_LOCAL_ROUTER')) {
    return null;
  }
  final client = http.Client();
  ref.onDispose(client.close);
  final api = FrigoApi(Uri.http('127.0.0.1:8484', ''), 'preview', client);
  return (question) => lookupIntents(api, question);
});

Future<RouteDecision> lookupIntents(FrigoApi api, String text) async {
  final response = await api.post('/intent', {
    'question': text,
  }, timeout: const Duration(seconds: 3));
  final intents = response['intents'];
  if (response.keys.any((k) => k != 'intents' && k != 'dish') ||
      intents is! List ||
      intents.isEmpty ||
      intents.length > Specialty.values.length) {
    throw const FormatException('Invalid routes');
  }
  final routes = <Specialty>{};
  for (final name in intents) {
    final route = Specialty.values.asNameMap()[name];
    if (route == null || !routes.add(route)) {
      throw const FormatException('Unknown or repeated route');
    }
  }
  if (routes.length > 1 && routes.contains(Specialty.other)) {
    throw const FormatException('Contradictory routes');
  }
  if (routes.any(
        (r) => _englishHelp.containsKey(r) || r == Specialty.allergen,
      ) &&
      (routes.length != 1 ||
          !RegExp('[a-zA-Z]').hasMatch(text) ||
          RegExp('[ء-ي]').hasMatch(text))) {
    throw const FormatException('Invalid specialist response');
  }
  final dish = response['dish'];
  if (response.containsKey('dish') &&
      (dish is! String ||
          routes.length != 1 ||
          !routes.contains(Specialty.recipe) ||
          !kRecipeTemplates.any((item) => item.id == dish))) {
    throw const FormatException('Invalid dish selection');
  }
  return (intents: routes, dish: dish as String?);
}

/// The private server can select an ID. All text and preference checks stay
/// on the device. Never display quantities from recipe instructions in chat.
String? englishDish(String? id, UserPreferences preferences) {
  if (id == null) return null;
  for (final item in kRecipeTemplates) {
    if (item.id != id) continue;
    final limit = preferences.maxCookingTime.minutes;
    final ingredients = item.allIngredients.join(', ');
    if (!item.diets.contains(preferences.diet) ||
        (limit != null && item.minutes > limit) ||
        !RecipeDiet.allows(
          ingredients,
          diet: preferences.diet,
          exclude: preferences.excludedIngredients,
        )) {
      return null;
    }
    final title = id == 'local-one-pan-chicken-vegetables'
        ? 'Roast Chicken & Vegetables'
        : item.title;
    final heading = [title, 'You’ll need $ingredients.'].join('\n\n');
    if (hasUnverifiedQuantity(heading)) return null;
    // These recipes include measurements in the full method. Use a complete
    // reviewed alternative instead of cutting individual amounts out of it.
    final steps = switch (id) {
      'local-creamy-chicken-pasta' =>
        'Cook the pasta until al dente. Save the cooking water before draining. '
            'Sauté the onion and garlic in olive oil, then add the diced chicken. '
            'Cook until a food thermometer confirms the chicken has reached '
            'the safe temperature for poultry. Turn down the heat and stir in '
            'the milk and grated cheese. Toss with the pasta, loosening the '
            'sauce with the cooking water as needed. Season with salt and pepper.',
      'local-one-pan-chicken-vegetables' =>
        'Preheat the oven for roasting. Toss chopped carrots and onion with '
            'olive oil, salt and pepper on a sheet pan. Nestle the chicken '
            'thighs among the vegetables and scatter smashed garlic over them. '
            'Roast until the vegetables are tender and a food thermometer '
            'confirms the chicken has reached the safe temperature for poultry. '
            'Check the thickest part of each thigh away from the bone.',
      _ => item.steps.join(' '),
    };
    if (steps.trim().isEmpty || hasUnverifiedQuantity(steps)) return null;
    return '$heading\n\n$steps';
  }
  return null;
}

/// All responses here are local handoffs. Only a single cooking intent or
/// an unclassified follow-up may continue on the reviewed cooking path.
String? specialistGuidance(
  Set<Specialty> routes,
  String question,
  String language,
) {
  final ar = RegExp('[ء-ي]').hasMatch(question);
  final strings = lookupAppLocalizations(
    Locale(
      ar
          ? 'ar'
          : RegExp('[A-Za-z]').hasMatch(question)
          ? 'en'
          : language == 'ar'
          ? 'ar'
          : 'en',
    ),
  );
  if (routes.contains(Specialty.health)) {
    // Preserve the health boundary when explaining printed label columns.
    if (!ar &&
        routes.contains(Specialty.nutrition) &&
        RegExp(
          r'\b(?:nutrition label|nutrition facts|nutrition panel)\b',
          caseSensitive: false,
        ).hasMatch(question) &&
        RegExp(
          r'\b(?:columns?|servings?|per package)\b',
          caseSensitive: false,
        ).hasMatch(question)) {
      return [
        _englishHelp[Specialty.label]!,
        strings.specialistHealth,
      ].join('\n\n');
    }
    return strings.specialistHealth;
  }
  if (routes.contains(Specialty.allergen)) return strings.allergenGuidance;
  if (!ar && routes.length == 1 && _englishHelp.containsKey(routes.single)) {
    return _englishHelp[routes.single];
  }
  final parts = [
    if (routes.contains(Specialty.vision)) strings.specialistScan,
    if (routes.contains(Specialty.pantry) && !routes.contains(Specialty.recipe))
      strings.specialistPantry,
    if (routes.contains(Specialty.recipe)) strings.specialistRecipes,
    if (routes.contains(Specialty.nutrition)) strings.unverifiedNutritionHelp,
  ];
  return parts.isEmpty ? null : parts.join('\n\n');
}
