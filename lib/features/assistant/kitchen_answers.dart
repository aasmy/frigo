import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/enums.dart';
import '../../core/models/inventory_item.dart';
import '../../core/repositories/inventory_repository.dart';
import '../../core/repositories/recipe_repository.dart';
import '../../core/repositories/shopping_repository.dart';
import '../../core/routing/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../l10n/strings.dart';
import '../../shared/motion/motion.dart';
import '../../shared/widgets/recipe_card.dart';
import 'dinner_groceries.dart';
import 'grocery_lookup.dart';
import 'nutrition_lookup.dart';

enum KitchenQuestion {
  dinner,
  soon,
  shopping,
  grocery,
  nutrition,
  plan;

  static List<KitchenQuestion> available(AppLocalizations strings) => [
    dinner,
    soon,
    shopping,
    if (strings.localeName == 'en') grocery,
    if (strings.localeName == 'en') nutrition,
    plan,
  ];

  String prompt(AppLocalizations strings) => switch (this) {
    dinner => strings.askDinner,
    soon => strings.askSoon,
    shopping => strings.askShopping,
    grocery => strings.checkGrocery,
    nutrition => strings.checkNutrition,
    plan => strings.askPlan,
  };
}

Future<void> showKitchenAnswer(
  BuildContext context,
  KitchenQuestion question,
) async {
  final destination = await showModalBottomSheet<(String, Object?)>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: AppColors.background,
    sheetAnimationStyle: reduceMotion(context)
        ? AnimationStyle.noAnimation
        : null,
    builder: (sheet) => switch (question) {
      KitchenQuestion.nutrition => const NutritionLookup(),
      KitchenQuestion.grocery => const GroceryLookup(),
      _ => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                question.prompt(sheet.strings),
                style: AppTypography.display(30),
              ),
              const SizedBox(height: 16),
              _Answer(question),
            ],
          ),
        ),
      ),
    },
  );
  if (context.mounted && destination != null) {
    context.push(destination.$1, extra: destination.$2);
  }
}

class _Answer extends ConsumerWidget {
  const _Answer(this.question);
  final KitchenQuestion question;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final text = Theme.of(context).textTheme;
    void open(String path, [Object? extra]) =>
        Navigator.pop(context, (path, extra));
    Widget action(String label, String path) => Padding(
      padding: const EdgeInsets.only(top: 18),
      child: FilledButton(onPressed: () => open(path), child: Text(label)),
    );
    Widget note(String value) => Text(value, style: text.bodyLarge);
    Widget stack(List<Widget> children) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );

    if (question == KitchenQuestion.shopping) {
      final needs = ref.watch(openShoppingItemsProvider);
      final ideas = ref.watch(shoppingIdeasProvider);
      return stack([
        if (needs.isNotEmpty) ...[
          Text(strings.needToBuy(needs.length), style: text.titleMedium),
          for (final item in needs.take(5))
            note(
              [
                strings.productName(item.name),
                if (item.quantity != null)
                  strings.quantityLabel(item.quantity!, item.unit ?? '')
                else if (item.recipeMeasure != null)
                  item.recipeMeasure!,
              ].join(' · '),
            ),
        ],
        if (ideas.isNotEmpty) ...[
          if (needs.isNotEmpty) const SizedBox(height: 16),
          Text(
            strings.worthChecking.replaceAll('\n', ' '),
            style: text.titleMedium,
          ),
          note(ideas.take(3).map(strings.productName).join(' · ')),
        ],
        if (needs.isEmpty && ideas.isEmpty) note(strings.nextTrip),
        action(strings.viewShopping, Routes.shoppingList),
      ]);
    }
    final plan = question == KitchenQuestion.plan;
    if (ref.watch(inventoryProvider).isEmpty) {
      return stack([
        note(
          question == KitchenQuestion.soon
              ? strings.rescueHint
              : strings.recipeHint,
        ),
        action(strings.addItem, Routes.manualAdd),
        if (question == KitchenQuestion.dinner || plan)
          _RecipeChoices(dinnersOnly: plan),
      ]);
    }
    if (question == KitchenQuestion.soon) {
      final items = ref.watch(useSoonProvider);
      final soon = items
          .where((i) => i.status == FreshnessStatus.useSoon)
          .toList();
      final past = items
          .where((i) => i.status == FreshnessStatus.expired)
          .toList();
      return stack([
        if (items.isEmpty) ...[note(strings.noRush), note(strings.rescueHint)],
        if (soon.isNotEmpty)
          _DueItems(soon, limit: 5, key: const ValueKey('soon')),
        if (past.isNotEmpty) ...[
          if (soon.isNotEmpty) const SizedBox(height: 16),
          Text(
            strings.checkFirst,
            style: text.titleMedium?.copyWith(color: AppColors.expired),
          ),
          if (past.any((item) => item.packageDate != null))
            Text(strings.pastLabelNote, style: text.bodySmall),
          _DueItems(past, limit: 3, key: const ValueKey('past')),
        ],
        if (items.isNotEmpty) action(strings.rescuePlan, Routes.rescue),
      ]);
    }
    final recipes = ref.watch(dinnerPlanProvider);
    return stack([
      if (recipes.isEmpty) ...[
        note(strings.noMatchingMeals),
        note(strings.adjustMeals),
        action(strings.addItem, Routes.manualAdd),
        _RecipeChoices(dinnersOnly: plan),
      ] else ...[
        for (final (index, recipe) in recipes.take(plan ? 3 : 1).indexed) ...[
          if (plan)
            Text(
              strings.planNight(index + 1).toUpperCase(),
              style: AppTypography.caption,
            ),
          RecipeCard(
            recipe: recipe,
            onTap: () => open(Routes.recipeDetails(recipe.id), recipe),
          ),
        ],
        if (plan && recipes.length < 3) note(strings.shortPlan),
        if (plan)
          DinnerGroceries(
            dinners: recipes,
            openList: () => open(Routes.shoppingList),
          ),
        _RecipeChoices(
          dinnersOnly: plan,
          featured: {for (final meal in recipes.take(plan ? 3 : 1)) meal.id},
        ),
      ],
    ]);
  }
}

class _DueItems extends StatefulWidget {
  const _DueItems(this.items, {required this.limit, required super.key});
  final List<InventoryItem> items;
  final int limit;

  @override
  State<_DueItems> createState() => _DueItemsState();
}

class _DueItemsState extends State<_DueItems> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final hidden = widget.items.length - widget.limit;
    final visible = _expanded ? widget.items : widget.items.take(widget.limit);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final item in visible)
          ListTile(
            key: ValueKey(item.id),
            contentPadding: EdgeInsets.zero,
            title: Text(strings.productName(item.displayName)),
            subtitle: Text(
              [
                [
                  strings.stockAmount(item),
                  strings.storage(item.storageLocation),
                  if (item.trackedDate != null) strings.remaining(item),
                ].join(' · '),
                strings.trackedDateLabel(item),
              ].join('\n'),
            ),
            trailing: const Icon(Icons.chevron_right, size: 20),
            onTap: () =>
                Navigator.pop(context, (Routes.itemDetails(item.id), null)),
          ),
        if (hidden > 0)
          TextButton(
            onPressed: () => setState(() => _expanded = !_expanded),
            child: Text(
              _expanded ? strings.showLess : strings.showMore(hidden),
            ),
          ),
      ],
    );
  }
}

/// When no meal matches the fridge, guests can still choose a local recipe
/// and see what to buy. Never relax the saved food or time preferences.
class _RecipeChoices extends ConsumerStatefulWidget {
  const _RecipeChoices({required this.dinnersOnly, this.featured = const {}});
  final bool dinnersOnly;
  final Set<String> featured;

  @override
  ConsumerState<_RecipeChoices> createState() => _RecipeChoicesState();
}

class _RecipeChoicesState extends ConsumerState<_RecipeChoices> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final choices = ref
        .watch(kitchenChatMealsProvider(true))
        .where(
          (meal) =>
              !widget.featured.contains(meal.id) &&
              (!widget.dinnersOnly || !meal.tags.contains('Breakfast')),
        );
    if (choices.isEmpty) return const SizedBox.shrink();
    final strings = context.strings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          expanded: _expanded,
          child: TextButton.icon(
            onPressed: () => setState(() => _expanded = !_expanded),
            icon: Icon(_expanded ? Icons.expand_less : Icons.expand_more),
            label: Text(
              _expanded
                  ? strings.showLess
                  : widget.dinnersOnly
                  ? strings.moreIdeas
                  : strings.allRecipes,
            ),
          ),
        ),
        if (_expanded)
          for (final meal in choices)
            RecipeCard(
              key: ValueKey(meal.id),
              recipe: meal,
              onTap: () =>
                  Navigator.pop(context, (Routes.recipeDetails(meal.id), meal)),
            ),
      ],
    );
  }
}
