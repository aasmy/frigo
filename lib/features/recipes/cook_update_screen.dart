import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/enums.dart';
import '../../core/models/inventory_item.dart';
import '../../core/models/recipe.dart';
import '../../core/repositories/inventory_repository.dart';
import '../../core/repositories/recipe_repository.dart';
import '../../core/routing/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../l10n/strings.dart';
import '../../shared/motion/motion.dart';
import '../../shared/widgets/food_image.dart';
import '../../shared/widgets/recipe_card.dart';
import '../../shared/widgets/route_back_button.dart';
import '../inventory/remaining_amount_button.dart';

class CookUpdateScreen extends ConsumerStatefulWidget {
  const CookUpdateScreen({super.key, required this.recipe});
  final Recipe? recipe;
  @override
  ConsumerState<CookUpdateScreen> createState() => _CookState();
}

class _CookState extends ConsumerState<CookUpdateScreen> {
  final _left = <String, double>{};
  late final _matched = ref
      .read(inventoryProvider.notifier)
      .forCooking(
        widget.recipe?.availableIngredients.map((i) => i.name) ??
            const <String>[],
      );
  bool _saved = false;

  void _save(Recipe recipe) {
    if (_saved) return;
    _saved = true;
    final used = _matched
        .where((item) => (_left[item.id] ?? item.quantity) < item.quantity)
        .toList();
    final restore = ref.read(inventoryProvider.notifier).applyConsumption([
      for (final item in used)
        ConsumptionChange(
          itemId: item.id,
          action: _left[item.id] == 0
              ? ConsumptionAction.usedAll
              : ConsumptionAction.usedSome,
          remainingQuantity: _left[item.id],
        ),
    ]);
    final forget = ref
        .read(recipeHistoryProvider.notifier)
        .record(recipe, used: used.map((i) => i.displayName).toList());
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            used.isEmpty
                ? context.strings.mealRecorded
                : context.strings.itemsUpdated(used.length),
          ),
          action: SnackBarAction(
            label: context.strings.undo,
            textColor: AppColors.butter,
            onPressed: () {
              restore();
              forget();
            },
          ),
        ),
      );
    context.go(Routes.home);
  }

  @override
  Widget build(BuildContext context) {
    final recipe = widget.recipe;
    if (recipe == null) {
      return Scaffold(
        appBar: AppBar(leading: const RouteBackButton(Routes.recipes)),
        body: Center(
          child: TextButton(
            onPressed: () => context.go(Routes.recipes),
            child: Text(context.strings.browseRecipes),
          ),
        ),
      );
    }
    final text = Theme.of(context).textTheme;
    final count = _matched
        .where((item) => (_left[item.id] ?? item.quantity) < item.quantity)
        .length;
    return Scaffold(
      appBar: AppBar(
        leading: const RouteBackButton(Routes.recipes),
        title: Text(
          context.strings.afterCooking.toUpperCase(),
          style: AppTypography.caption,
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                children: [
                  Row(
                    children: [
                      RecipePhoto(
                        recipe: recipe,
                        width: 72,
                        height: 72,
                        radius: BorderRadius.circular(36),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          context.strings.recipeTitle(recipe),
                          style: text.titleMedium,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Text(
                    _matched.isEmpty
                        ? context.strings.mealComplete
                        : context.strings.whatsLeft,
                    style: AppTypography.display(37),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _matched.isEmpty
                        ? context.strings.saveHistoryHint
                        : context.strings.portionHint,
                    style: text.bodyMedium,
                  ),
                  const SizedBox(height: 14),
                  for (final item in _matched) ...[
                    _Portion(
                      item: item,
                      left: _left[item.id],
                      onChange: (value) =>
                          setState(() => _left[item.id] = value),
                    ),
                    const Divider(height: 1),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => _save(recipe),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                  ),
                  child: DefaultTextStyle.merge(
                    textAlign: TextAlign.center,
                    child: count == 0
                        ? Text(context.strings.saveMeal)
                        : AnimatedCounter(
                            count,
                            format: context.strings.updateItems,
                          ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Portion extends StatelessWidget {
  const _Portion({
    required this.item,
    required this.left,
    required this.onChange,
  });
  final InventoryItem item;
  final double? left;
  final ValueChanged<double> onChange;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final amount = left ?? item.quantity;
    final remaining = !item.quantityKnown
        ? Text(context.strings.unknownAmount, style: text.labelMedium)
        : RemainingAmountButton(item: item, value: amount, onChanged: onChange);
    final name = Text(
      context.strings.productName(item.displayName),
      style: text.titleSmall,
    );
    final narrow =
        MediaQuery.sizeOf(context).width - 40 <
        MediaQuery.textScalerOf(context).scale(15) * 21;
    final selected = amount == 0
        ? (item.quantityKnown ? 2 : 1)
        : amount == item.quantity
        ? 0
        : 1;
    final values = [
      item.quantity,
      if (item.quantityKnown) item.halfPortion,
      0.0,
    ];
    final options = [
      context.strings.unchanged,
      if (item.quantityKnown) context.strings.portionSome,
      context.strings.usedAll,
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              FoodImage(
                name: item.displayName,
                category: item.category,
                imageUrl: item.imageUrl,
                photoPath: item.photoPath,
                size: 42,
                framed: false,
              ),
              const SizedBox(width: 10),
              if (narrow)
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [name, remaining],
                  ),
                )
              else ...[
                Expanded(child: name),
                const SizedBox(width: 8),
                Flexible(child: remaining),
              ],
            ],
          ),
          const SizedBox(height: 12),
          DecoratedBox(
            decoration: BoxDecoration(
              color: AppColors.surfaceSunken,
              borderRadius: BorderRadius.circular(18),
            ),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, label) in options.indexed)
                    Expanded(
                      flex: i == 0 ? 5 : 4,
                      child: Semantics(
                        selected: selected == i,
                        button: true,
                        child: Material(
                          color: selected != i
                              ? Colors.transparent
                              : i == 0
                              ? AppColors.primary
                              : AppColors.clay,
                          borderRadius: BorderRadius.circular(18),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () {
                              if (i != selected) onChange(values[i]);
                            },
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 46),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 6,
                                ),
                                child: Center(
                                  child: Text(
                                    label,
                                    textAlign: TextAlign.center,
                                    style: text.labelMedium?.copyWith(
                                      fontWeight: FontWeight.bold,
                                      color: selected == i
                                          ? AppColors.onPrimary
                                          : AppColors.ink,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (item.quantityKnown && selected == 1)
            Slider(
              value: amount,
              max: item.quantity,
              divisions: item.portionDivisions,
              semanticFormatterCallback: (value) =>
                  context.strings.quantityLeft(
                    context.strings.quantityLabel(value, item.unit),
                  ),
              onChanged: onChange,
            ),
        ],
      ),
    );
  }
}
