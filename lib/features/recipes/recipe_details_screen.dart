import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/recipe.dart';
import '../../core/models/shopping_list_item.dart';
import '../../core/repositories/shopping_repository.dart';
import '../../core/routing/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../shared/motion/motion.dart';
import '../../shared/widgets/ingredient_status_row.dart';
import '../../shared/widgets/primary_button.dart';
import '../../shared/widgets/recipe_card.dart';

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
    final recipe = widget.recipe;
    if (recipe == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: TextButton(
            onPressed: () => context.go(Routes.recipes),
            child: const Text('Browse recipes'),
          ),
        ),
      );
    }
    final onList = ref
        .watch(shoppingListProvider)
        .where((i) => !i.completed && i.section == ShoppingSection.need)
        .map((i) => i.name.trim().toLowerCase())
        .toSet();
    bool needed(RecipeIngredient ing) =>
        !onList.contains(ing.name.trim().toLowerCase());
    final missing = recipe.missingIngredients;
    final pending = missing.where(needed).toList();
    final have = recipe.availableIngredients;
    final shopping = ref.read(shoppingListProvider.notifier);
    return Scaffold(
      body: SingleChildScrollView(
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
                      Text(recipe.description, style: text.bodyLarge),
                    if (recipe.steps.isNotEmpty)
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
                        label: const Text('Jump to method'),
                      ),
                    if (have.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text('In your kitchen', style: AppTypography.display(27)),
                      const SizedBox(height: 10),
                      for (final ing in have)
                        IngredientStatusRow(ingredient: ing),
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
                    Text('To buy', style: AppTypography.display(27)),
                    const SizedBox(height: 6),
                    for (final ing in missing)
                      IngredientStatusRow(
                        ingredient: ing,
                        add: needed(ing)
                            ? () => shopping.addNeed(ing.name)
                            : null,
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
                            shopping.addNeed(ing.name);
                          }
                        },
                        label: Text('Add ${pending.length} to shopping list'),
                      )
                    else
                      TextButton.icon(
                        icon: const Icon(CupertinoIcons.bag, size: 19),
                        label: const Text('View shopping list'),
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
                    if (recipe.steps.isNotEmpty) ...[
                      Padding(
                        key: _method,
                        padding: EdgeInsets.only(
                          top: MediaQuery.paddingOf(context).top + 24,
                          bottom: 10,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Method',
                                style: AppTypography.display(31),
                              ),
                            ),
                            AnimatedCounter(
                              _done.length,
                              suffix: ' of ${recipe.steps.length} done',
                              style: text.labelMedium,
                            ),
                          ],
                        ),
                      ),
                      for (final (index, step) in recipe.steps.indexed) ...[
                        _Step(
                          index: index + 1,
                          step: step,
                          done: _done.contains(index),
                          onTap: () => setState(() {
                            if (!_done.add(index)) _done.remove(index);
                          }),
                        ),
                        const Divider(height: 1),
                      ],
                    ],
                    const SizedBox(height: 24),
                    PrimaryButton(
                      label: 'I cooked this',
                      icon: CupertinoIcons.checkmark_alt,
                      onPressed: () =>
                          context.push(Routes.cookUpdate, extra: recipe),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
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
    label: 'Step $index',
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 44,
              child: ExcludeSemantics(
                child: done
                    ? const Align(
                        alignment: Alignment.centerLeft,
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
                recipe.title,
                style: AppTypography.display(38, color: AppColors.onInk),
              ),
              const SizedBox(height: 14),
              Text(
                [
                  '${recipe.cookingMinutes} min',
                  ...recipe.tags.take(2),
                ].join('   ·   '),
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
              child: const BackButton(),
            ),
          ),
        ),
      ],
    );
  }
}
