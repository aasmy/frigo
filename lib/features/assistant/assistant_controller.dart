import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/enums.dart';
import '../../core/models/shopping_list_item.dart';
import '../../core/repositories/entitlement_repository.dart';
import '../../core/providers/service_providers.dart';
import '../../core/repositories/inventory_repository.dart';
import '../../core/repositories/preferences_repository.dart';
import '../../core/repositories/recipe_repository.dart';
import '../../core/repositories/shopping_repository.dart';
import '../../core/services/ai/ai_health.dart';
import '../../core/services/ai/llm_client.dart';
import '../../core/services/nutrition.dart';
import 'cooking_tip.dart';
import 'doneness_guide.dart';
import 'english_request.dart';
import 'english_storage.dart';
import 'equipment_hazard.dart';
import 'ingredient_guide.dart';
import 'kitchen_caution.dart';
import 'kitchen_lesson.dart';
import 'kitchen_term.dart';
import 'term_answer.dart';
import 'local_question_guide.dart';
import 'meal_answer.dart';
import 'meal_filters.dart';
import 'method_style.dart';
import 'portion_answer.dart';
import 'qualitative_reply.dart';
import 'recipe_nutrition.dart';
import 'reference_request.dart';
import 'recipe_omission.dart';
import 'recipe_preferences.dart';
import 'recipe_swap.dart';
import 'side_dish.dart';
import 'specialist_preview.dart';
import 'stock_answer.dart';
import 'weighing_help.dart';

@immutable
class ChatMessage {
  const ChatMessage({
    required this.fromUser,
    required this.text,
    this.pending = false,
    this.failed = false,
    this.offline = false,
    this.quotaBlocked = false,
    this.portion,
    this.changedPortion = false,
    this.retryNutrient,
    this.weightRequest,
    this.fruitChoice,
    this.caution,
    this.previewCaution,
    this.doneness = false,
    this.equipment,
    this.storageConcern,
    this.meal,
    this.choices,
    this.recipeReference,
    this.recipeNutrition,
    this.tip,
    this.term,
    this.lesson,
    this.stock,
    this.shopping = false,
    this.paused = false,
    this.canRephrase = false,
    this.guide,
    this.example,
    this.local = false,
  });

  final bool fromUser;
  final String text;
  final bool pending;
  final bool failed;
  final bool offline;
  final PortionQuestion? portion;
  final bool changedPortion;
  final PortionQuestion? retryNutrient;
  final WeightRequest? weightRequest;
  final PortionQuestion? fruitChoice;
  final KitchenCaution? caution;
  final Specialty? previewCaution;
  final bool doneness;
  final EquipmentHazard? equipment;
  final StorageConcern? storageConcern;
  final MealRequest? meal;
  final MealChoices? choices;
  // A named recipe used for a lookup or pairing, without showing its steps.
  final MealRequest? recipeReference;
  final RecipeNutrition? recipeNutrition;
  final CookingTip? tip;
  final KitchenTerm? term;
  final KitchenLesson? lesson;
  final StockQuestion? stock;
  final bool shopping;
  final bool paused;
  final bool canRephrase;
  final LocalQuestionGuide? guide;
  final String? example;
  final bool local;

  /// Rendered with an upgrade affordance rather than as a failure.
  final bool quotaBlocked;
}

/// The kitchen chat assistant. Builds a fresh context string from the current
/// inventory + preferences on every turn so answers reflect reality.
class AssistantController extends Notifier<List<ChatMessage>> {
  int _conversation = 0;

  @override
  List<ChatMessage> build() {
    ref.onDispose(() => _conversation++);
    return const [];
  }

  void reset() {
    _conversation++;
    state = const [];
  }

  Future<void> send(
    String raw, {
    String language = "en",
    String? localHelp,
  }) async {
    final original = raw.trim();
    if (original.isEmpty || (state.isNotEmpty && state.last.pending)) return;

    final user = ChatMessage(fromUser: true, text: original);
    final standalone = language == 'en' && localHelp != null
        ? standaloneRequest(original)
        : null;
    final question = standalone ?? original;
    final recent = state.isEmpty ? null : state.last;
    // A new topic has no implicit food, weight, recipe or shelf. Still check
    // the original message and recent warnings before any answer.
    final englishLocal = language == 'en' && localHelp != null;
    final newTopic = standalone != null || changesTopic(question);
    // A single explicit pause can keep an unfinished weight prompt or a
    // recipe. Never look back through unrelated messages or reuse a result.
    final paused = englishLocal && recent?.paused == true && state.length >= 4
        ? state[state.length - 3]
        : null;
    final repeatPause =
        paused != null &&
        pausesRequest(question, weighing: paused.weightRequest != null);
    final last = newTopic || repeatPause ? null : paused ?? recent;
    final equipment = language == 'en'
        ? EquipmentHazard.detect(original, last?.equipment)
        : null;
    if (equipment != null) {
      state = [
        ...state,
        user,
        ChatMessage(
          fromUser: false,
          text: equipment.message,
          equipment: equipment,
          local: true,
        ),
      ];
      return;
    }
    final previous = last?.recipeNutrition != null
        ? null
        : last?.portion ??
              (PortionQuestion.nutrientOnly(question)
                  ? last?.retryNutrient
                  : null);
    final reference = previous == null
        ? null
        : ref.read(nutritionProvider).asData?.value;
    final pendingWeight = last?.weightRequest;
    final edit = PortionQuestion.editWeight(
      question,
      previous,
      pendingWeight,
      reference,
    );
    final portion = edit != null
        ? edit.value
        : last?.fruitChoice?.chooseFruit(question) ??
              pendingWeight?.complete(question) ??
              PortionQuestion.parse(question, previous, language);
    // A complete quantity lookup starts a new kitchen task. A question like
    // “How much should I have?” still needs the preceding care context.
    final stockLookup =
        language == 'en' &&
        (recent?.caution == KitchenCaution.personal ||
            recent?.caution == KitchenCaution.feeding) &&
        StockQuestion.parse(question)?.food != null;
    final caution = KitchenCaution.detect(
      original,
      portion != null || stockLookup ? null : recent?.caution,
    );
    // A feeding request can include an immediate hazard. Preserve that
    // warning and its follow-up state before giving general feeding advice.
    final feeding = caution == KitchenCaution.feeding;
    if (caution != null && !feeding) {
      state = [
        ...state,
        user,
        ChatMessage(
          fromUser: false,
          text: caution.answer(original, language),
          local: true,
          caution: caution,
        ),
      ];
      return;
    }
    final concern = language == 'en'
        ? StorageConcern.detect(
            original,
            dish: last?.meal?.shown.lastOrNull,
            previous: standalone == null
                ? last?.storageConcern
                : recent?.storageConcern,
            earlier:
                state.length >= 4 &&
                    last?.caution == null &&
                    !changesTopic(state[state.length - 2].text)
                ? state[state.length - 3].storageConcern
                : null,
          )
        : null;
    final storageRisk =
        language == 'en' &&
        (concern != null ||
            englishStorageConcern(original) ||
            followUpCaution(recent?.previewCaution, original) ==
                Specialty.storage);
    final check = language == 'en' ? DonenessGuide.detect(original) : null;
    final doneness =
        language == 'en' &&
        (check != null ||
            englishDonenessConcern(original) ||
            (last?.meal?.checksDoneness == true &&
                englishVisualCheck(original)) ||
            (recent?.doneness == true && englishCautionFollowUp(original)));
    final timer = language == 'en'
        ? LocalQuestionGuide.timerRequest(original)
        : null;
    if (storageRisk || doneness || feeding) {
      final hazard = storageRisk || doneness;
      state = [
        ...state,
        user,
        ChatMessage(
          fromUser: false,
          text: [
            if (storageRisk)
              concern?.message ?? storageGuidance
            else if (doneness)
              check?.message ?? donenessGuidance,
            if (feeding) KitchenCaution.feeding.answer(original, language),
            ?timer,
          ].join('\n\n'),
          caution: hazard ? null : caution,
          storageConcern: storageRisk
              ? concern ?? StorageConcern.handling
              : null,
          local: true,
          previewCaution: storageRisk ? Specialty.storage : null,
          doneness: !storageRisk && doneness,
        ),
      ];
      return;
    }
    if (timer != null) {
      state = [
        ...state,
        user,
        ChatMessage(
          fromUser: false,
          text: timer,
          local: true,
          canRephrase: true,
        ),
      ];
      return;
    }
    if (englishLocal &&
        paused == null &&
        last?.local == true &&
        last?.portion == null &&
        (pendingWeight != null || last?.meal != null) &&
        pausesRequest(question, weighing: pendingWeight != null)) {
      state = [
        ...state,
        user,
        ChatMessage(
          fromUser: false,
          text: pendingWeight == null
              ? 'Take your time. You can ask about the ingredients or steps when you’re ready.'
              : 'Take your time. ${pendingWeight.prompt}',
          local: true,
          paused: true,
        ),
      ];
      return;
    }
    final activeMeal = last?.meal ?? last?.recipeReference;
    final pendingRecipe = language == 'en' ? last?.recipeNutrition : null;
    final withdrawn = pendingRecipe?.withdrawal(question);
    final reading = withdrawn == null ? pendingRecipe?.reading(question) : null;
    if (pendingRecipe != null && reading != null) {
      final ticket = _conversation;
      final turns = [...state, user];
      state = [
        ...turns,
        const ChatMessage(fromUser: false, text: '', pending: true),
      ];
      ({RecipeNutrition next, String text})? checked;
      try {
        final data = await ref.read(nutritionProvider.future);
        checked = pendingRecipe.check(reading, data);
      } on Exception {
        // A missing reference must never send a measurement to a provider.
      }
      if (ticket != _conversation) return;
      state = [
        ...turns,
        ChatMessage(
          fromUser: false,
          text:
              checked?.text ??
              'I can’t verify that ingredient against this recipe.\n\n${pendingRecipe.prompt}',
          portion: checked == null ? null : reading,
          recipeNutrition: checked?.next ?? pendingRecipe,
          local: true,
        ),
      ];
      return;
    }
    final recipeNutrition = language == 'en'
        ? withdrawn ??
              RecipeNutrition.parse(question, activeMeal, pendingRecipe)
        : null;
    if (recipeNutrition != null) {
      state = [
        ...state,
        user,
        ChatMessage(
          fromUser: false,
          text: withdrawn == null
              ? recipeNutrition.prompt
              : 'Let’s leave that out. ${recipeNutrition.prompt}',
          recipeNutrition: recipeNutrition,
          local: true,
        ),
      ];
      return;
    }
    if (language == 'en' && portion == null && pendingWeight == null) {
      final change = PortionChange.followUp(
        question,
        previous: previous,
        afterChange: last?.changedPortion ?? false,
        reference: reference,
      );
      if (change != null) {
        state = [
          ...state,
          user,
          ChatMessage(
            fromUser: false,
            text: change.text,
            weightRequest: change.request,
            changedPortion: true,
            local: true,
          ),
        ];
        return;
      }
    }
    final weighing = language == 'en'
        ? WeighingHelp.parse(question, pendingWeight)
        : null;
    if (weighing != null) {
      state = [
        ...state,
        user,
        ChatMessage(
          fromUser: false,
          text: weighing.text,
          weightRequest: weighing.request,
          local: true,
        ),
      ];
      return;
    }
    bool pastDate(MealRequest request) {
      if (!request.hasPastDate(ref.read(inventoryProvider))) return false;
      state = [
        ...state,
        user,
        const ChatMessage(
          fromUser: false,
          text:
              'A matching item is past its saved date. Check its label and storage history. I can’t confirm it’s safe to use.',
          local: true,
        ),
      ];
      return true;
    }

    final omission = language == 'en'
        ? omissionAnswer(question, activeMeal)
        : null;
    if (omission != null) {
      state = [
        ...state,
        user,
        ChatMessage(fromUser: false, text: omission, local: true),
      ];
      return;
    }
    final pairing = language == 'en'
        ? SideDish.parse(question, activeMeal)
        : null;
    if (pairing != null) {
      if (activeMeal != null &&
          activeMeal.shown.lastOrNull == pairing.main &&
          pastDate(activeMeal)) {
        return;
      }
      final result = pairing.answer(
        ref.read(conversationMealsProvider(true)),
        ref.read(preferencesProvider),
      );
      state = [
        ...state,
        user,
        ChatMessage(
          fromUser: false,
          text: result.text,
          example: result.example,
          recipeReference: result.side,
          local: true,
        ),
      ];
      return;
    }
    final swap = language == 'en' && activeMeal != null
        ? RecipeSwap.parse(question)
        : null;
    if (activeMeal != null && swap != null) {
      if (pastDate(activeMeal)) return;
      final result = activeMeal.alternative(
        swap,
        ref.read(conversationMealsProvider(true)),
        ref.read(preferencesProvider),
      );
      state = [
        ...state,
        user,
        ChatMessage(
          fromUser: false,
          text: result.text,
          local: true,
          meal: result.next,
        ),
      ];
      return;
    }
    if (language == 'en' && recent?.caution != KitchenCaution.allergen) {
      final answer = RecipePreferences.answer(
        question,
        activeMeal,
        ref.read(preferencesProvider),
        () => ref.read(conversationMealsProvider(true)),
      );
      if (answer != null) {
        state = [
          ...state,
          user,
          ChatMessage(
            fromUser: false,
            text: answer,
            local: true,
            recipeReference: activeMeal,
          ),
        ];
        return;
      }
    }
    final subject = language == 'en' ? IngredientGuide.subject(question) : null;
    final guide = IngredientGuide.lookup(subject);
    final named = language == 'en'
        ? MealRequest.namedDetail(question, activeMeal) ??
              (subject != null &&
                      MealRequest.resolveTitle(subject, null) != null
                  ? MealRequest.namedDetail(
                      'ingredients for $subject',
                      activeMeal,
                    )
                  : null)
        : null;
    final allergy = !newTopic && recent?.caution == KitchenCaution.allergen;
    void retainAllergy() {
      state = [
        ...state,
        user,
        ChatMessage(
          fromUser: false,
          text:
              '${KitchenCaution.allergen.answer(original, language)}\n\n'
              'For an unrelated recipe, start with “New question”.',
          caution: KitchenCaution.allergen,
          local: true,
        ),
      ];
    }

    if (allergy && (guide != null || named != null)) {
      retainAllergy();
      return;
    }
    if (guide != null && named == null) {
      final summary = guide.answer(
        ref.read(preferencesProvider),
        toppings: subject!.endsWith(' besides the dough'),
      );
      if (summary != null) {
        state = [
          ...state,
          user,
          ChatMessage(fromUser: false, text: summary, local: true),
        ];
        return;
      }
    }
    final selected = named?.meal ?? activeMeal;
    final detail = language == 'en' && selected != null
        ? named?.detail ?? MealRequest.followUp(question)
        : null;
    if (selected != null && detail != null) {
      if (pastDate(selected)) return;
      final result = selected.detail(
        detail,
        ref.read(conversationMealsProvider(true)),
        ref.read(preferencesProvider),
        listedIngredients(ref.read(openShoppingItemsProvider)),
        recipeInventory(ref.read(inventoryProvider)),
        style: MethodStyle.requested(question),
      );
      state = [
        ...state,
        user,
        ChatMessage(
          fromUser: false,
          text: result,
          local: true,
          meal: named == null ? selected : null,
          recipeReference: named == null ? null : selected,
        ),
      ];
      return;
    }
    final stock = StockQuestion.parse(question, previous: last?.stock);
    final dates = stock == null
        ? savedDateAnswer(
            question,
            () => ref.read(inventoryProvider),
            previous: last?.stock,
          )
        : null;
    final saved =
        stock?.answer(ref.read(inventoryProvider)) ??
        dates?.text ??
        shoppingAnswer(
          question,
          () => ref.read(openShoppingItemsProvider),
          readAll: () => ref.read(shoppingListProvider),
          continuing: last?.shopping ?? false,
          previous: last?.stock,
        );
    if (saved != null) {
      state = [
        ...state,
        user,
        ChatMessage(
          fromUser: false,
          text: saved,
          local: true,
          stock: stock?.followUp ?? dates?.subject,
          shopping: stock == null && dates == null,
        ),
      ];
      return;
    }
    if (portion != null && portion.needsFruitChoice) {
      state = [
        ...state,
        user,
        ChatMessage(
          fromUser: false,
          text: portion.fruitPrompt,
          local: true,
          fruitChoice: portion,
        ),
      ];
      return;
    }
    var unweighed = portion == null
        ? PortionQuestion.unweighedRequest(
            question,
            language,
            afterChange: last?.changedPortion == true,
          )
        : null;
    final candidate =
        language == 'en' &&
            localHelp != null &&
            portion == null &&
            edit == null &&
            last?.changedPortion != true
        ? ReferenceRequest.candidate(question)
        : null;
    if (portion != null || unweighed != null || candidate != null) {
      final ticket = _conversation;
      final before = state;
      final turns = [...before, user];
      state = [
        ...turns,
        const ChatMessage(fromUser: false, text: '', pending: true),
      ];
      String? result;
      PortionQuestion? retry;
      WeightRequest? request;
      var measured = portion;
      var openQuestion = portion == null && unweighed == null;
      String? unavailable;
      try {
        final records = await ref.read(nutritionProvider.future);
        if (candidate != null &&
            (unweighed == null ||
                records.lookup(unweighed.food)?.raw != true)) {
          final full = candidate.resolve(records);
          if (full != null) {
            measured = PortionQuestion.parse(full, null, language);
            unweighed = measured == null
                ? PortionQuestion.unweighedRequest(full, language)
                : null;
            openQuestion = measured == null && unweighed == null;
          }
        }
        if (measured != null) {
          result = measured.answer(records);
          if (result == null && measured.missingFiber(records)) {
            unavailable = measured.missingNutrient;
            retry = measured;
          }
        } else if (unweighed != null &&
            records.lookup(unweighed.food)?.raw == true) {
          request = unweighed;
        } else {
          openQuestion = unweighed == null || !unweighed.counted;
        }
      } on Exception {
        // Keep local requests private even if the reference failed to load.
      }
      if (ticket != _conversation) return;
      if (openQuestion) {
        state = before;
      } else {
        state = [
          ...turns,
          ChatMessage(
            fromUser: false,
            text:
                result ??
                request?.prompt ??
                unavailable ??
                measured?.unavailable ??
                unweighed!.unavailable,
            weightRequest: request,
            portion: result == null ? null : measured,
            retryNutrient: retry,
            local: true,
          ),
        ];
        return;
      }
    }

    if (language == 'en' &&
        (localHelp != null || !ref.read(assistantAvailableProvider))) {
      final explanation = TermAnswer.parse(question, last?.term);
      final lesson = explanation == null
          ? KitchenLesson.answer(question, last?.lesson)
          : null;
      if (lesson?.foods != null && allergy) {
        retainAllergy();
        return;
      }
      if (explanation != null || lesson != null) {
        final allowed = lesson?.allows(ref.read(preferencesProvider)) ?? true;
        state = [
          ...state,
          user,
          ChatMessage(
            fromUser: false,
            text: allowed
                ? explanation?.text ?? lesson!.text
                : 'This method doesn’t match your food preferences. Try another ingredient.',
            term: explanation?.term,
            lesson: allowed ? lesson : null,
            doneness: allowed && lesson?.doneness == true,
            recipeReference: activeMeal,
            local: true,
          ),
        ];
        return;
      }
      final tip = CookingTip.answer(
        question,
        ref.read(preferencesProvider),
        previous: last?.tip,
      );
      if (tip != null) {
        state = [
          ...state,
          user,
          ChatMessage(
            fromUser: false,
            text: tip.text,
            tip: tip.topic,
            local: true,
          ),
        ];
        return;
      }
      final choices = MealChoices.parse(question, last?.choices);
      var meal =
          last?.choices?.pick(question) ??
          MealRequest.parse(
            question,
            last?.meal,
            stockFood: last?.stock?.recipeSubject(ref.read(inventoryProvider)),
          );
      final preceding = last?.meal;
      if (meal == null &&
          (last == null ||
              allergy ||
              (preceding != null &&
                  !preceding.filters.specific &&
                  preceding.foods.isEmpty &&
                  preceding.useFirst.isEmpty))) {
        meal = MealRequest.lesson(question, ref.read(inventoryProvider));
      }
      // A new dish name alone doesn't resolve the allergy just discussed.
      // Keep it even if a recipe would otherwise need rephrasing.
      if (allergy &&
          (choices != null ||
              meal != null ||
              (LocalQuestionGuide.forQuestion(question) ==
                      LocalQuestionGuide.meal &&
                  LocalQuestionGuide.unsupportedAction(question) == null))) {
        retainAllergy();
        return;
      }
      if (choices != null) {
        final result = choices.answer(
          ref.read(conversationMealsProvider(true)),
          ref.read(preferencesProvider),
        );
        state = [
          ...state,
          user,
          ChatMessage(
            fromUser: false,
            text: result.text,
            choices: result.next,
            // A single match also resolves “it” and ingredient follow-ups.
            meal: result.next?.ids.length == 1 ? result.next!.request : null,
            local: true,
          ),
        ];
        return;
      }
      if (meal != null) {
        if (pastDate(meal)) return;
        final result = meal.answer(
          ref.read(conversationMealsProvider(meal.includeUnmatched)),
          ref.read(preferencesProvider),
          style: MethodStyle.requested(question),
        );
        state = [
          ...state,
          user,
          ChatMessage(
            fromUser: false,
            text: result.text,
            meal: result.next,
            example: result.suggestion,
            local: true,
          ),
        ];
        return;
      }
    }
    final needsMeasurement =
        pendingWeight?.declinesMeasurement(question) == true;
    final weightRequest =
        edit?.request ??
        previous?.changedFood(question, reference) ??
        (needsMeasurement || pendingWeight?.needsCorrection(question) == true
            ? pendingWeight
            : null);
    final localPreview = ref.read(localChatPreviewProvider);
    final lookup = localPreview ? ref.read(intentLookupProvider) : null;
    // Honor the promise made by the composer even if connectivity changes.
    final foodGuidance =
        (needsMeasurement
            ? pendingWeight?.measurementHelp
            : weightRequest?.prompt) ??
        PortionQuestion.measureHelp(question, previous, language) ??
        (language == 'en' ? storageMethod(question) : null) ??
        (lookup != null && language == 'en' && localHelp == null
            ? preparationGuidance(question)
            : null);
    final cooking = foodGuidance == null
        ? cookingMeasurementHelp(question, language)
        : null;
    final guidance = foodGuidance ?? cooking?.text ?? localHelp;
    if (guidance != null) {
      final unmatched = language == 'en' && guidance == localHelp;
      final action = unmatched
          ? LocalQuestionGuide.unsupportedAction(question)
          : null;
      final guide = unmatched && action == null
          ? LocalQuestionGuide.forQuestion(question)
          : null;
      final meal = language == 'en' && cooking?.keepRecipe == true
          ? MealRequest.quantityTarget(
              question,
              activeMeal ??
                  (pendingRecipe == null || pendingRecipe.custom
                      ? null
                      : MealRequest.selected(
                          pendingRecipe.dish.id,
                          const MealFilters(),
                        )),
            )
          : null;
      state = [
        ...state,
        user,
        ChatMessage(
          fromUser: false,
          text: guide == null
              ? action ?? guidance
              : 'I couldn’t answer that. ${guide.hint}',
          guide: guide,
          example: guide?.example,
          local: true,
          canRephrase: guidance == localHelp,
          meal: meal == last?.meal ? meal : null,
          recipeReference: meal == last?.meal ? null : meal,
          weightRequest: weightRequest,
          retryNutrient:
              previous != null && PortionQuestion.nutrientOnly(question)
              ? previous
              : null,
        ),
      ];
      return;
    }

    if (lookup != null) {
      final continued = followUpCaution(last?.previewCaution, question);
      if (continued != null) {
        state = [
          ...state,
          user,
          ChatMessage(
            fromUser: false,
            text: specialistGuidance({continued}, question, language)!,
            previewCaution: continued,
            local: true,
          ),
        ];
        return;
      }
      final ticket = _conversation;
      final before = state;
      state = [
        ...before,
        user,
        const ChatMessage(fromUser: false, text: '', pending: true),
      ];
      String? help;
      Specialty? previewCaution;
      try {
        final decision = await lookup(question);
        if (ticket != _conversation) return;
        // Do not lose earlier exclusions or corrections on a follow-up.
        if (before.isEmpty &&
            language == 'en' &&
            decision.dish != null &&
            decision.intents.length == 1 &&
            decision.intents.contains(Specialty.recipe)) {
          help = englishDish(decision.dish, ref.read(preferencesProvider));
        }
        help ??= specialistGuidance(decision.intents, question, language);
        for (final risk in const [
          Specialty.health,
          Specialty.allergen,
          Specialty.storage,
        ]) {
          if (decision.intents.contains(risk)) {
            previewCaution = risk;
            break;
          }
        }
      } on Exception {
        if (ticket != _conversation) return;
        // Do not forward a failed private lookup to another service.
        state = [
          ...before,
          user,
          const ChatMessage(
            fromUser: false,
            text: '',
            local: true,
            failed: true,
            offline: true,
          ),
        ];
        return;
      }
      if (help != null) {
        state = [
          ...before,
          user,
          ChatMessage(
            fromUser: false,
            text: help,
            previewCaution: previewCaution,
            local: true,
          ),
        ];
        return;
      }
      state = before;
    }
    final client = ref.read(assistantClientProvider);
    if (client == null) {
      state = [
        ...state,
        user,
        const ChatMessage(
          fromUser: false,
          failed: true,
          text: '',
          offline: true,
        ),
      ];
      return;
    }

    if (!localPreview &&
        !ref.read(entitlementProvider).rolled().canAskAssistant) {
      state = [
        ...state,
        user,
        const ChatMessage(fromUser: false, quotaBlocked: true, text: ''),
      ];
      return;
    }

    final conversation = _conversation;
    final history = _history();
    final retry =
        state.length >= 2 &&
        state.last.failed &&
        state[state.length - 2].text == question;
    final turns = [...(retry ? state.take(state.length - 2) : state), user];
    state = [
      ...turns,
      const ChatMessage(fromUser: false, text: '', pending: true),
    ];

    final String reply;
    final bool metered;
    try {
      final response = await client.generateText(
        prompt: question,
        systemInstruction: _system(_kitchenContext(), language),
        history: history,
        timeout: const Duration(seconds: 40),
      );
      reply = response.text.trim();
      metered = response.metered;
      if (reply.isEmpty) throw const FormatException('Empty reply.');
      if (hasUnverifiedQuantity(reply)) throw const LocalLookupRequired();
    } on LocalLookupRequired {
      if (conversation != _conversation) return;
      state = [
        ...turns,
        ChatMessage(
          fromUser: false,
          local: true,
          text: localLookupPrompt(question, language),
        ),
      ];
      return;
    } catch (e) {
      if (conversation != _conversation) return;
      AiHealth.instance.recordFailure(AiTask.assistant, e);
      state = [
        ...turns,
        const ChatMessage(fromUser: false, failed: true, text: ''),
      ];
      return;
    }

    if (conversation != _conversation) return;
    if (!localPreview && metered) {
      ref.read(entitlementProvider.notifier).consumeAssistantReply();
    }
    AiHealth.instance.recordSuccess(AiTask.assistant);
    state = [...turns, ChatMessage(fromUser: false, text: reply)];
  }

  // Local lookups and failed or blocked turns stay off the network.
  List<Map<String, String>> _history() {
    final history = <Map<String, String>>[];
    for (var i = 1; i < state.length; i += 2) {
      final answer = state[i];
      if (answer.local ||
          answer.failed ||
          answer.quotaBlocked ||
          answer.pending) {
        continue;
      }
      history.add({'role': 'user', 'text': state[i - 1].text});
      history.add({'role': 'model', 'text': answer.text});
    }
    return history;
  }

  String _system(String context, String language) {
    final locale = switch (language) {
      'ar' => 'Arabic',
      'es' => 'Spanish',
      _ => 'English',
    };
    return '''
You are Frigo, a warm, practical kitchen assistant living inside a food-inventory
app. Keep answers short and useful (a few sentences or a tight list). When asked
what to cook, give concrete ideas that mostly use what the user already has,
and say which key items are missing. Respect the user's diet and allergies.
Only the current inventory below counts as on hand, even if earlier messages
mention other food. Never recommend using past-date food. If the user has almost nothing,
say so and suggest what to buy. Reply in the user's language. For short or
ambiguous questions, use $locale unless the user asks for another language.

Reply in qualitative terms. Never supply amounts, measurements, or nutrition
figures, including numbers written as words. Request an edible weight for a
nutrition calculation. Avoid numbered lists.

CURRENT KITCHEN
$context''';
  }

  String _kitchenContext() {
    final inv = ref
        .read(inventoryProvider)
        .where((item) => item.status != FreshnessStatus.expired)
        .take(40);
    final prefs = ref.read(preferencesProvider);
    final shopping = ref.read(shoppingListProvider);
    final history = ref.read(recipeHistoryProvider);

    final b = StringBuffer();
    b.writeln(
      'Diet: ${prefs.diet.label}. '
      'Avoids: ${prefs.excludedIngredients.isEmpty ? 'nothing' : prefs.excludedIngredients.join(', ')}. '
      'Max cooking time: ${prefs.maxCookingTime.label}.',
    );
    if (inv.isEmpty) {
      b.writeln('Inventory: empty.');
    } else {
      b.writeln('Inventory (item — qty — freshness):');
      for (final i in inv) {
        final days = i.daysUntilExpiration;
        final source = i.packageDate == null ? 'estimate' : 'package date';
        final fresh = switch (i.status) {
          FreshnessStatus.frozen => 'frozen',
          _ when days == null => 'no date',
          _ when days == 0 => '$source today',
          _ when days == 1 => '$source tomorrow',
          _ => '$source in $days days',
        };
        b.writeln('- ${i.displayName} — ${i.quantityLabel} — $fresh');
      }
    }
    final need = shopping
        .where((e) => e.section == ShoppingSection.need && !e.completed)
        .map((e) {
          final measure = e.quantityLabel;
          return measure == null ? e.name : '${e.name} ($measure)';
        })
        .toList();
    if (need.isNotEmpty) b.writeln('Shopping list: ${need.join(', ')}.');
    final cooked = history.take(5).map((e) => e.recipeName).toList();
    if (cooked.isNotEmpty) b.writeln('Recently cooked: ${cooked.join(', ')}.');
    return b.toString().trim();
  }
}

final assistantProvider =
    NotifierProvider<AssistantController, List<ChatMessage>>(
      AssistantController.new,
    );
