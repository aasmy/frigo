// Test-only provider override. The app does not import this file or a table.
import 'package:pantry_ai/core/models/enums.dart';
import 'package:pantry_ai/core/repositories/inventory_repository.dart';
import 'package:pantry_ai/core/repositories/preferences_repository.dart';
import 'package:pantry_ai/core/repositories/recipe_repository.dart';
import 'package:pantry_ai/core/services/ai/chat_recipes.dart';
import 'package:pantry_ai/core/services/recipes/ingredients.dart';
import 'package:pantry_ai/features/assistant/assistant_controller.dart';
import 'package:pantry_ai/features/assistant/english_request.dart';
import 'package:pantry_ai/features/assistant/local_question_guide.dart';
import 'package:pantry_ai/features/assistant/meal_answer.dart';
import 'package:pantry_ai/features/assistant/meal_filters.dart';
import 'package:pantry_ai/features/assistant/method_style.dart';

import 'recipe_subject.dart';
import 'recipe_vote.dart';

class RecipeControllerTrial extends AssistantController {
  RecipeControllerTrial(this._vote);

  final RecipeVote _vote;
  int _ticket = 0;
  final _menu = RecipeSubjects(
    conversationRecipes.map(
      (d) => (id: d.id, title: d.title, ingredients: d.allIngredients),
    ),
  );

  @override
  List<ChatMessage> build() {
    ref.onDispose(() => _ticket++);
    return super.build();
  }

  @override
  void reset() {
    _ticket++;
    super.reset();
  }

  // Never override an action, an existing result, a warning or a retry.
  // For repeated requests, only extend an unrestricted recipe conversation.
  bool _open(ChatMessage reply, String fallback) =>
      reply.local &&
      reply.canRephrase &&
      (reply.text == fallback || reply.guide == LocalQuestionGuide.meal) &&
      !reply.fromUser &&
      !reply.pending &&
      !reply.failed &&
      !reply.quotaBlocked &&
      reply.meal == null &&
      reply.recipeReference == null &&
      reply.recipeNutrition == null &&
      reply.caution == null &&
      reply.storageConcern == null &&
      reply.previewCaution == null &&
      reply.portion == null &&
      reply.weightRequest == null &&
      reply.retryNutrient == null &&
      !reply.changedPortion &&
      reply.fruitChoice == null &&
      !reply.paused &&
      reply.tip == null &&
      !reply.shopping &&
      reply.stock == null &&
      !reply.doneness;

  @override
  Future<void> send(
    String raw, {
    String language = 'en',
    String? localHelp,
  }) async {
    final ticket = _ticket;
    final before = state;
    await super.send(raw, language: language, localHelp: localHelp);
    if (ticket != _ticket ||
        localHelp == null ||
        language != 'en' ||
        state.length != before.length + 2 ||
        state[state.length - 2].text != raw.trim() ||
        !_open(state.last, localHelp)) {
      return;
    }
    for (final message in before) {
      if (message.fromUser) continue;
      final meal = message.meal;
      if (meal == null ||
          meal.filters.specific ||
          meal.useFirst.isNotEmpty ||
          meal.foods.isNotEmpty ||
          !message.local) {
        return;
      }
    }
    final decision = _vote.evaluate(_menu, raw);
    if (decision == null || !decision.accepted) return;
    final dish = conversationRecipes.singleWhere(
      (d) => d.id == decision.subject.dish,
    );
    final parsed = MealFilters.extract(englishRequest(raw));
    if (parsed == null) return;
    final filters = parsed.filters;
    final needed = dish.allIngredients.map(recipeFoodKey).toSet();
    final expired = ref
        .read(inventoryProvider)
        .any(
          (item) =>
              item.status == FreshnessStatus.expired &&
              item.quantity > 0 &&
              suppliedIngredients(item.displayName).any(needed.contains),
        );
    if (expired) return;
    final request = MealRequest.parse('Recipe for ${dish.title}', null);
    if (request == null || request.dishId != dish.id) return;
    final options = ref
        .read(conversationMealsProvider(true))
        .where((meal) => meal.id == dish.id && filters.permits(meal))
        .toList();
    final result = request.answer(
      options,
      ref.read(preferencesProvider),
      style: MethodStyle.requested(raw),
    );
    if (result.next?.shown.lastOrNull != dish.id || result.suggestion != null) {
      return;
    }

    state = [
      ...before,
      state[state.length - 2],
      ChatMessage(
        fromUser: false,
        text: result.text,
        meal: MealRequest.selected(dish.id, filters),
        local: true,
      ),
    ];
  }
}
