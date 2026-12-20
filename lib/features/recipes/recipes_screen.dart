import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/recipe.dart';
import '../../core/models/user_preferences.dart';
import '../../core/repositories/preferences_repository.dart';
import '../../core/repositories/recipe_repository.dart';
import '../../core/routing/route_names.dart';
import '../../core/services/recipes/ingredients.dart';
import '../../core/services/recipes/recipe_diet.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/models/enums.dart';
import '../../core/repositories/inventory_repository.dart';
import '../../core/theme/app_typography.dart';
import '../../shared/motion/motion.dart';
import '../../shared/widgets/frigo_illustration.dart';
import '../../shared/widgets/primary_button.dart';
import '../../l10n/strings.dart';
import '../../shared/widgets/recipe_card.dart';
import '../../shared/widgets/skeleton.dart';

enum _RecipeFilter {
  all,
  quick,
  vegetarian,
  useSoon;

  String label(AppLocalizations strings) => switch (this) {
    all => strings.all,
    quick => strings.quick,
    vegetarian => strings.vegetarian,
    useSoon => strings.useSoon,
  };

  bool matches(Recipe r, Set<String> due) => switch (this) {
    _RecipeFilter.all => true,
    _RecipeFilter.quick => r.cookingMinutes <= 30,
    _RecipeFilter.vegetarian => RecipeDiet.matchesVegetarianFilter(r),
    _RecipeFilter.useSoon => r.ingredients.any(
      (item) => due.contains(recipeFoodKey(item.name)),
    ),
  };
}

class RecipesScreen extends ConsumerStatefulWidget {
  const RecipesScreen({super.key});

  @override
  ConsumerState<RecipesScreen> createState() => _RecipesScreenState();
}

class _RecipesScreenState extends ConsumerState<RecipesScreen> {
  _RecipeFilter _filter = _RecipeFilter.all;

  Future<void> _pickDiet() async {
    final current = ref.read(preferencesProvider).diet;
    final chosen = await showModalBottomSheet<DietPreference>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      sheetAnimationStyle: reduceMotion(context)
          ? AnimationStyle.noAnimation
          : null,
      builder: (sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          children: [
            const SizedBox(height: AppSpacing.sm),
            Text(context.strings.diet, style: AppTypography.display(32)),
            const SizedBox(height: AppSpacing.sm),
            for (final d in DietPreference.values)
              ListTile(
                title: Text(context.strings.dietLabel(d)),
                trailing: d == current
                    ? const Icon(Icons.check, color: AppColors.primary)
                    : null,
                onTap: () => Navigator.pop(sheet, d),
              ),
            const SizedBox(height: AppSpacing.sm),
          ],
        ),
      ),
    );
    if (mounted && chosen != null && chosen != current) {
      ref
          .read(preferencesProvider.notifier)
          .update((p) => p.copyWith(diet: chosen));
      setState(() {
        _filter = _RecipeFilter.all;
        _discover = false;
      });
    }
  }

  bool _discover = false;

  void _refresh() {
    ref.invalidate(recipeSuggestionsProvider);
    if (_discover) ref.invalidate(discoverMoreProvider);
  }

  @override
  Widget build(BuildContext context) {
    final results = ref.watch(recipeSuggestionsProvider);
    final diet = ref.watch(preferencesProvider).diet;
    final inv = ref.watch(inventoryProvider);
    final priority = recipeInventory(
      inv,
    ).where((i) => i.status == FreshnessStatus.useSoon);
    final soon = priority.length;
    final due = recipeStock(priority.map((item) => item.displayName));
    final text = Theme.of(context).textTheme;
    final all = results.valueOrNull ?? const <Recipe>[];
    final recipes = all.where((r) => _filter.matches(r, due)).toList();
    final more = _discover ? ref.watch(discoverMoreProvider) : null;
    final titles = all.map((r) => r.title.toLowerCase()).toSet();
    bool visible(Recipe r) =>
        _filter.matches(r, due) && !titles.contains(r.title.toLowerCase());
    final batch = more?.valueOrNull;
    final extras = batch?.recipes.where(visible).toList() ?? const <Recipe>[];
    final hasNewMatches = batch?.added.any(visible) ?? false;
    void open(Recipe recipe) =>
        context.push(Routes.recipeDetails(recipe.id), extra: recipe);

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 36),
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Text(context.strings.recipes, style: AppTypography.display(35)),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: TextButton.icon(
                        onPressed: _pickDiet,
                        icon: const Icon(
                          CupertinoIcons.slider_horizontal_3,
                          size: 17,
                        ),
                        label: Text(
                          diet == DietPreference.none
                              ? context.strings.diet
                              : context.strings.dietLabel(diet),
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: _refresh,
                      tooltip: context.strings.refreshRecipes,
                      icon: const Icon(CupertinoIcons.refresh, size: 22),
                    ),
                  ],
                ),
              ],
            ),
            if (all.isNotEmpty) ...[
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final filter in _RecipeFilter.values)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 22),
                        child: Semantics(
                          button: true,
                          selected: _filter == filter,
                          child: InkWell(
                            onTap: () => setState(() => _filter = filter),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              decoration: BoxDecoration(
                                border: Border(
                                  bottom: BorderSide(
                                    width: 3,
                                    color: _filter == filter
                                        ? AppColors.clay
                                        : Colors.transparent,
                                  ),
                                ),
                              ),
                              child: Text(
                                filter.label(context.strings),
                                style: text.titleSmall?.copyWith(
                                  color: _filter == filter
                                      ? AppColors.clay
                                      : AppColors.textSecondary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
            ],
            if (recipes.isNotEmpty)
              RecipeHeroCard(
                recipe: recipes.first,
                onTap: () => open(recipes.first),
              ),
            if (soon > 0) ...[
              const SizedBox(height: 14),
              Material(
                color: AppColors.useSoonSoft,
                borderRadius: BorderRadius.circular(16),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => context.push(Routes.rescue),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    child: Row(
                      children: [
                        AnimatedCounter(
                          soon,
                          style: AppTypography.display(
                            32,
                            color: AppColors.useSoon,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth:
                                      MediaQuery.sizeOf(context).width * .4,
                                ),
                                child: Text(
                                  context.strings.soonCaption(soon),
                                  style: text.titleSmall?.copyWith(
                                    color: AppColors.useSoon,
                                  ),
                                ),
                              ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Flexible(
                                    child: Text(
                                      context.strings.rescue,
                                      style: text.labelLarge?.copyWith(
                                        color: AppColors.useSoon,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  const Icon(
                                    Icons.arrow_forward_rounded,
                                    color: AppColors.useSoon,
                                    size: 18,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
            if (all.isEmpty && results.isLoading) ...[
              const SizedBox(height: 28),
              Text(context.strings.checkingKitchen, style: text.titleMedium),
              const SizedBox(height: 18),
              const RecipeCardSkeleton(),
            ] else if (all.isEmpty && results.hasError)
              _NoRecipes(
                art: FrigoArt.offline,
                title: context.strings.offlineRecipes,
                message: context.strings.recipeConnection,
                label: context.strings.tryAgain,
                onTap: _refresh,
              )
            else if (inv.isEmpty)
              _NoRecipes(
                art: FrigoArt.emptyRecipes,
                title: context.strings.whatInKitchen,
                message: context.strings.scanForRecipes,
                label: context.strings.scanAReceipt,
                onTap: () => context.push(Routes.scan),
                allowManualAdd: true,
              )
            else if (all.isEmpty)
              _NoRecipes(
                art: FrigoArt.emptyRecipes,
                title: context.strings.noMatchingMeals,
                message: context.strings.adjustMeals,
                label: context.strings.viewPreferences,
                onTap: () => context.push(Routes.preferences),
                allowManualAdd: true,
              )
            else if (recipes.isEmpty && extras.isEmpty)
              _NoRecipes(
                art: FrigoArt.emptyRecipes,
                title: context.strings.noMatchesHere,
                message: _filter == _RecipeFilter.useSoon
                    ? context.strings.noUseSoonRecipes
                    : context.strings.moreMealIdeas,
                label: context.strings.allRecipes,
                onTap: () => setState(() => _filter = _RecipeFilter.all),
              ),
            if (recipes.length > 1) ...[
              const SizedBox(height: 26),
              Text(context.strings.moreIdeas, style: AppTypography.display(25)),
              const SizedBox(height: 4),
              for (final recipe in recipes.skip(1))
                RecipeCard(recipe: recipe, onTap: () => open(recipe)),
            ],
            if (inv.isNotEmpty && all.isNotEmpty) ...[
              const SizedBox(height: 20),
              if (extras.isNotEmpty) ...[
                Text(
                  context.strings.discover,
                  style: AppTypography.display(26),
                ),
                const SizedBox(height: 6),
                for (final recipe in extras)
                  RecipeCard(recipe: recipe, onTap: () => open(recipe)),
              ],
              if (more != null &&
                  !more.isLoading &&
                  (more.hasError || !hasNewMatches))
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    more.hasError
                        ? context.strings.libraryUnavailable
                        : context.strings.noMoreMatches,
                    style: text.bodyMedium,
                  ),
                ),
              OutlinedButton(
                onPressed: more?.isLoading == true
                    ? null
                    : () {
                        if (!_discover) {
                          setState(() => _discover = true);
                        } else {
                          ref.read(discoverMoreProvider.notifier).loadMore();
                        }
                      },
                child: Text(
                  more?.isLoading == true
                      ? context.strings.lookingRecipes
                      : more?.hasError == true
                      ? context.strings.tryAgain
                      : _discover
                      ? context.strings.moreResults
                      : context.strings.discoverRecipes,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _NoRecipes extends StatelessWidget {
  const _NoRecipes({
    required this.art,
    required this.title,
    required this.message,
    required this.label,
    required this.onTap,
    this.allowManualAdd = false,
  });
  final bool allowManualAdd;
  final FrigoArt art;
  final String title, message, label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 28),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FrigoIllustration(art),
        const SizedBox(height: 24),
        Text(title, style: AppTypography.display(34)),
        const SizedBox(height: 12),
        Text(message, style: Theme.of(context).textTheme.bodyLarge),
        const SizedBox(height: 22),
        PrimaryButton(label: label, onPressed: onTap, expand: false),
        if (allowManualAdd)
          TextButton.icon(
            onPressed: () => context.push(Routes.manualAdd),
            icon: const Icon(CupertinoIcons.plus, size: 18),
            label: Text(context.strings.addManually),
          ),
      ],
    ),
  );
}
