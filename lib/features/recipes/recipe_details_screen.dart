import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/enums.dart';
import '../../core/models/recipe.dart';
import '../../core/repositories/inventory_repository.dart';
import '../../core/repositories/recipe_repository.dart';
import '../../core/repositories/shopping_repository.dart';
import '../../core/routing/route_names.dart';
import '../../core/services/recipes/ingredients.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/haptics.dart';
import '../../l10n/recipe_strings.dart';
import '../../l10n/strings.dart';
import '../../shared/motion/motion.dart';
import '../../shared/widgets/ingredient_status_row.dart';
import '../../shared/widgets/recipe_card.dart';
import '../../shared/widgets/route_back_button.dart';

class RecipeDetailsScreen extends ConsumerStatefulWidget {
  const RecipeDetailsScreen({super.key, required this.recipe});
  final Recipe? recipe;
  @override
  ConsumerState<RecipeDetailsScreen> createState() => _RecipeDetailsState();
}

class _RecipeDetailsState extends ConsumerState<RecipeDetailsScreen> {
  final _method = GlobalKey();
  final _done = <int>{};

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final original = widget.recipe;
    if (original == null) {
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
    final lots = recipeInventory(ref.watch(inventoryProvider)).toList();
    final recipe = recipeWithStock(
      original,
      recipeStock(lots.map((item) => item.displayName)),
      recipeStock([
        for (final item in lots)
          if (item.status == FreshnessStatus.useSoon) item.displayName,
      ]),
    );
    final strings = context.strings;
    final steps = strings.stepsFor(recipe);
    String nameOf(RecipeIngredient ingredient) =>
        strings.ingredientFor(recipe, ingredient.name);
    final onList = listedIngredients(ref.watch(shoppingListProvider));
    bool needed(RecipeIngredient ing) =>
        !onList.contains(shoppingKey(nameOf(ing)));
    final missing = recipe.missingIngredients;
    final pending = missing.where(needed).toList();
    final have = recipe.availableIngredients;
    void add(RecipeIngredient ingredient) {
      ref
          .read(shoppingListProvider.notifier)
          .addNeed(nameOf(ingredient), recipeMeasure: ingredient.quantityLabel);
    }

    final viewport = SafeArea(
      bottom: false,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Cover(recipe),
            SafeArea(
              top: false,
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (recipe.description.isNotEmpty)
                      Text(
                        strings.recipeText(strings.descriptionFor(recipe)),
                        style: text.bodyLarge,
                      ),
                    if (steps.isNotEmpty)
                      TextButton.icon(
                        style: TextButton.styleFrom(padding: EdgeInsets.zero),
                        icon: const Icon(CupertinoIcons.arrow_down, size: 17),
                        onPressed: () => Scrollable.ensureVisible(
                          _method.currentContext!,
                          duration: reduceMotion(context)
                              ? Duration.zero
                              : const Duration(milliseconds: 300),
                          curve: Curves.easeOut,
                        ),
                        label: Text(context.strings.jumpToMethod),
                      ),
                    if (have.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        context.strings.inKitchen,
                        style: AppTypography.display(27),
                      ),
                      const SizedBox(height: 10),
                      for (final ing in have)
                        IngredientStatusRow(ingredient: ing, name: nameOf(ing)),
                    ],
                  ],
                ),
              ),
            ),
            if (missing.isNotEmpty)
              Container(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 22),
                decoration: const BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(34),
                    bottomRight: Radius.circular(34),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      context.strings.toBuy,
                      style: AppTypography.display(27),
                    ),
                    const SizedBox(height: 6),
                    for (final ing in missing)
                      IngredientStatusRow(
                        ingredient: ing,
                        name: nameOf(ing),
                        add: needed(ing) ? () => add(ing) : null,
                      ),
                    const SizedBox(height: 14),
                    if (pending.isNotEmpty)
                      OutlinedButton.icon(
                        icon: const Icon(
                          CupertinoIcons.bag_badge_plus,
                          size: 20,
                        ),
                        onPressed: () {
                          for (final ing in pending) {
                            add(ing);
                          }
                        },
                        label: Text(strings.addMissing(pending.length)),
                      )
                    else
                      TextButton.icon(
                        icon: const Icon(CupertinoIcons.bag, size: 19),
                        label: Text(context.strings.viewShopping),
                        onPressed: () => context.push(Routes.shoppingList),
                      ),
                  ],
                ),
              ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (steps.isNotEmpty) ...[
                      Padding(
                        key: _method,
                        padding: const EdgeInsets.only(top: 24, bottom: 10),
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 12,
                          children: [
                            Text(
                              context.strings.method,
                              style: AppTypography.display(31),
                            ),
                            AnimatedCounter(
                              _done.length,
                              format: (count) =>
                                  strings.stepsDone(count, steps.length),
                              style: text.labelMedium,
                            ),
                          ],
                        ),
                      ),
                      for (final (index, step) in steps.indexed) ...[
                        _Step(
                          index: index + 1,
                          step: strings.methodStep(recipe, index, step),
                          done: _done.contains(index),
                          onTap: () => setState(() {
                            if (!_done.add(index)) _done.remove(index);
                          }),
                        ),
                        const Divider(height: 1),
                      ],
                    ],
                    const SizedBox(height: 24),
                    Row(
                      children: [
                        const Material(
                          shape: CircleBorder(),
                          color: AppColors.surfaceSunken,
                          child: SizedBox.square(
                            dimension: 48,
                            child: RouteBackButton(Routes.recipes),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                            ),
                            label: Text(
                              strings.cookedThis,
                              textAlign: TextAlign.center,
                            ),
                            icon: const Icon(
                              CupertinoIcons.checkmark_alt,
                              size: 20,
                            ),
                            onPressed: () {
                              Haptics.light();
                              context.push(Routes.cookUpdate, extra: recipe);
                            },
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return Scaffold(body: viewport);
  }
}

class _Step extends StatelessWidget {
  const _Step({
    required this.index,
    required this.step,
    required this.done,
    required this.onTap,
  });
  final int index;
  final String step;
  final bool done;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    checked: done,
    button: true,
    label: context.strings.recipeStep(index),
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              // Reserve two digits and a gap even after a step is checked.
              width: MediaQuery.textScalerOf(context).scale(25) * 1.4 + 10,
              child: ExcludeSemantics(
                child: done
                    ? const Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Icon(
                          CupertinoIcons.checkmark_circle_fill,
                          size: 26,
                          color: AppColors.primary,
                        ),
                      )
                    : Text(
                        index.toString().padLeft(2, '0'),
                        style: AppTypography.display(25, color: AppColors.clay),
                      ),
              ),
            ),
            Expanded(
              child: Text(
                step,
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: done ? AppColors.textTertiary : AppColors.ink,
                  height: 1.48,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Cover extends StatelessWidget {
  const _Cover(this.recipe);
  final Recipe recipe;
  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Stack(
      children: [
        Positioned.fill(
          child: RecipePhoto(
            recipe: recipe,
            height: 312,
            radius: BorderRadius.zero,
          ),
        ),
        Container(
          margin: EdgeInsets.only(top: MediaQuery.paddingOf(context).top + 104),
          padding: const EdgeInsets.fromLTRB(22, 78, 22, 26),
          width: double.infinity,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x00102319), Color(0xD5102319), Color(0xFF102319)],
              stops: [0, .29, 1],
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.strings.recipeTitle(recipe),
                style: AppTypography.display(38, color: AppColors.onInk),
              ),
              const SizedBox(height: 14),
              Text(
                context.strings.coverSummary(recipe),
                style: text.titleSmall?.copyWith(color: AppColors.butter),
              ),
            ],
          ),
        ),
        SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Material(
              color: AppColors.background,
              shape: const CircleBorder(),
              child: const RouteBackButton(Routes.recipes),
            ),
          ),
        ),
      ],
    );
  }
}
