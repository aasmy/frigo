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

enum Specialty { cook, recipe, nutrition, pantry, health, vision, other }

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
    final steps = item.steps.join(' ');
    if (hasUnverifiedQuantity(steps)) return heading;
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
  if (routes.contains(Specialty.health)) return strings.specialistHealth;
  final parts = [
    if (routes.contains(Specialty.vision)) strings.specialistScan,
    if (routes.contains(Specialty.pantry) && !routes.contains(Specialty.recipe))
      strings.specialistPantry,
    if (routes.contains(Specialty.recipe)) strings.specialistRecipes,
    if (routes.contains(Specialty.nutrition)) strings.unverifiedNutritionHelp,
  ];
  return parts.isEmpty ? null : parts.join('\n\n');
}
