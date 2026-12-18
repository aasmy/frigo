import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/recipe.dart';
import '../../core/models/user_preferences.dart';
import '../../core/repositories/preferences_repository.dart';
import '../../core/repositories/recipe_repository.dart';
import '../../core/routing/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/models/enums.dart';
import '../../core/repositories/inventory_repository.dart';
import '../../core/theme/app_typography.dart';
import '../../shared/motion/motion.dart';
import '../../shared/widgets/frigo_illustration.dart';
import '../../shared/widgets/primary_button.dart';
import '../../shared/widgets/recipe_card.dart';
import '../../shared/widgets/skeleton.dart';

enum _RecipeFilter {
  all('All'),
  quick('≤ 30 min'),
  vegetarian('Vegetarian'),
  highProtein('High protein');

  const _RecipeFilter(this.label);
  final String label;

  bool matches(Recipe r) => switch (this) {
    _RecipeFilter.all => true,
    _RecipeFilter.quick => r.cookingMinutes <= 30,
    _RecipeFilter.vegetarian => r.tags.any(
      (t) => t.toLowerCase().contains('vegetarian'),
    ),
    _RecipeFilter.highProtein => r.tags.any(
      (t) => t.toLowerCase().contains('protein'),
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
      isScrollControlled: true,
      useSafeArea: true,
      sheetAnimationStyle: reduceMotion(context)
          ? AnimationStyle.noAnimation
          : null,
      builder: (_) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          children: [
            const SizedBox(height: AppSpacing.sm),
            Text('Diet', style: AppTypography.display(32)),
            const SizedBox(height: AppSpacing.sm),
            for (final d in DietPreference.values)
              ListTile(
                title: Text(d.label),
                trailing: d == current
                    ? const Icon(Icons.check, color: AppColors.primary)
                    : null,
                onTap: () => Navigator.pop(context, d),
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
    final soon = inv.where((i) => i.status == FreshnessStatus.useSoon).length;
    final text = Theme.of(context).textTheme;
    final all = results.valueOrNull ?? const <Recipe>[];
    final recipes = all.where(_filter.matches).toList();
    final more = _discover ? ref.watch(discoverMoreProvider) : null;
    final titles = all.map((r) => r.title.toLowerCase()).toSet();
    final extras = (more?.valueOrNull ?? const <Recipe>[])
        .where(
          (r) => _filter.matches(r) && !titles.contains(r.title.toLowerCase()),
        )
        .toList();
    void open(Recipe recipe) =>
        context.push(Routes.recipeDetails(recipe.id), extra: recipe);

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 36),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('Recipes', style: AppTypography.display(35)),
                ),
                TextButton.icon(
                  onPressed: _pickDiet,
                  icon: const Icon(
                    CupertinoIcons.slider_horizontal_3,
                    size: 17,
                  ),
                  label: Text(
                    diet == DietPreference.none ? 'Diet' : diet.label,
                  ),
                ),
                IconButton(
                  onPressed: _refresh,
                  tooltip: 'Refresh recipes',
                  icon: const Icon(CupertinoIcons.refresh, size: 22),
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
                        padding: const EdgeInsets.only(right: 22),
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
                                filter.label,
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
                          child: Text(
                            soon == 1
                                ? 'item to use soon'
                                : 'items to use soon',
                            style: text.titleSmall?.copyWith(
                              color: AppColors.useSoon,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Rescue',
                          style: text.labelLarge?.copyWith(
                            color: AppColors.useSoon,
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(
                          CupertinoIcons.arrow_up_right,
                          color: AppColors.useSoon,
                          size: 18,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
            if (all.isEmpty && results.isLoading) ...[
              const SizedBox(height: 28),
              Text('Checking your kitchen…', style: text.titleMedium),
              const SizedBox(height: 18),
              const RecipeCardSkeleton(),
            ] else if (all.isEmpty && results.hasError)
              _NoRecipes(
                art: FrigoArt.offline,
                title: 'Recipes are offline',
                message:
                    'Your kitchen is saved. Check your connection to look for more recipes.',
                label: 'Try again',
                onTap: _refresh,
              )
            else if (inv.isEmpty)
              _NoRecipes(
                art: FrigoArt.emptyRecipes,
                title: 'What’s in your kitchen?',
                message:
                    'Scan your groceries to find a meal you can make with them.',
                label: 'Scan a receipt',
                onTap: () => context.push(Routes.scan),
              )
            else if (all.isEmpty)
              _NoRecipes(
                art: FrigoArt.emptyRecipes,
                title: 'No matching meals',
                message:
                    'Try adjusting your diet or cooking time, or add another ingredient.',
                label: 'View preferences',
                onTap: () => context.push(Routes.preferences),
              )
            else if (recipes.isEmpty && extras.isEmpty)
              _NoRecipes(
                art: FrigoArt.emptyRecipes,
                title: 'No matches here',
                message:
                    'Show all your meal ideas to see what else you can cook.',
                label: 'Show all recipes',
                onTap: () => setState(() => _filter = _RecipeFilter.all),
              ),
            if (recipes.length > 1) ...[
              const SizedBox(height: 26),
              Text('More ideas', style: AppTypography.display(25)),
              const SizedBox(height: 4),
              for (final recipe in recipes.skip(1))
                RecipeCard(recipe: recipe, onTap: () => open(recipe)),
            ],
            if (inv.isNotEmpty && all.isNotEmpty) ...[
              const SizedBox(height: 20),
              if (extras.isNotEmpty) ...[
                Text('Discover more', style: AppTypography.display(26)),
                const SizedBox(height: 6),
                for (final recipe in extras)
                  RecipeCard(recipe: recipe, onTap: () => open(recipe)),
              ] else if (more != null && !more.isLoading)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    more.hasError
                        ? 'Couldn’t reach the recipe library.'
                        : 'No more matches in this batch.',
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
                      ? 'Looking for recipes…'
                      : _discover
                      ? 'Try another batch'
                      : 'Discover more recipes',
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
  });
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
      ],
    ),
  );
}
