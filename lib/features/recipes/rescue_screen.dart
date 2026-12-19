import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/enums.dart';
import '../../core/models/inventory_item.dart';
import '../../core/repositories/inventory_repository.dart';
import '../../core/repositories/recipe_repository.dart';
import '../../core/routing/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../shared/widgets/food_image.dart';
import '../../shared/widgets/frigo_illustration.dart';
import '../../l10n/strings.dart';
import '../../shared/widgets/recipe_card.dart';
import '../../shared/widgets/route_back_button.dart';

class RescueScreen extends ConsumerWidget {
  const RescueScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final urgent = ref.watch(useSoonProvider);
    final soon = urgent
        .where((i) => i.status == FreshnessStatus.useSoon)
        .toList();
    final past = urgent
        .where((i) => i.status == FreshnessStatus.expired)
        .toList();
    final results = ref.watch(rescueRecipesProvider);
    final text = Theme.of(context).textTheme;
    final color = soon.isNotEmpty
        ? AppColors.useSoonSoft
        : past.isNotEmpty
        ? AppColors.expiredSoft
        : AppColors.background;

    return Scaffold(
      appBar: AppBar(
        leading: const RouteBackButton(Routes.recipes),
        backgroundColor: color,
        title: Text(
          context.strings.rescuePlan.toUpperCase(),
          style: AppTypography.caption,
        ),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            if (soon.isNotEmpty)
              _Group(
                items: soon,
                title: context.strings.useFirst,
                color: color,
              ),
            if (past.isNotEmpty)
              _Group(
                items: past,
                title: context.strings.pastEstimate,
                color: AppColors.expiredSoft,
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 26, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (urgent.isEmpty) ...[
                    const FrigoIllustration(FrigoArt.emptyRecipes),
                    const SizedBox(height: 22),
                    Text(
                      context.strings.noRush,
                      style: AppTypography.display(34),
                    ),
                    const SizedBox(height: 10),
                    Text(context.strings.rescueHint, style: text.bodyLarge),
                    const SizedBox(height: 22),
                    FilledButton(
                      onPressed: () => context.go(Routes.kitchen),
                      child: Text(context.strings.seeKitchen),
                    ),
                  ],
                  if (soon.isNotEmpty) ...[
                    Text(
                      context.strings.cookNext,
                      style: AppTypography.display(29),
                    ),
                    const SizedBox(height: 16),
                    results.when(
                      loading: () => Text(
                        context.strings.matchingSoon,
                        style: text.bodyMedium,
                      ),
                      error: (_, _) => TextButton.icon(
                        onPressed: () => ref.invalidate(rescueRecipesProvider),
                        icon: const Icon(CupertinoIcons.refresh),
                        label: Text(context.strings.mealRetry),
                      ),
                      data: (recipes) {
                        if (recipes.isEmpty) {
                          return Text(
                            context.strings.noRescue,
                            style: text.bodyLarge,
                          );
                        }
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final (i, r) in recipes.indexed) ...[
                              if (i == 0)
                                RecipeHeroCard(
                                  recipe: r,
                                  onTap: () => context.push(
                                    Routes.recipeDetails(r.id),
                                    extra: r,
                                  ),
                                )
                              else
                                RecipeCard(
                                  recipe: r,
                                  onTap: () => context.push(
                                    Routes.recipeDetails(r.id),
                                    extra: r,
                                  ),
                                ),
                              if (i == 0) const SizedBox(height: 10),
                              Text(
                                context.strings.usesFoods(
                                  rescueMatches(r, soon)
                                      .map(
                                        (i) => context.strings.productName(
                                          i.displayName,
                                        ),
                                      )
                                      .join(context.strings.foodSeparator),
                                ),
                                style: text.labelMedium?.copyWith(
                                  color: AppColors.primary,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 16),
                              const Divider(height: 1),
                            ],
                          ],
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.items, required this.title, required this.color});
  final List<InventoryItem> items;
  final String title;
  final Color color;
  @override
  Widget build(BuildContext context) {
    final past = items.first.status == FreshnessStatus.expired;
    final text = Theme.of(context).textTheme;
    return Material(
      color: color,
      borderRadius: const BorderRadius.only(bottomRight: Radius.circular(48)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: AppTypography.display(
                past ? 28 : 39,
                color: items.first.status.color,
              ),
            ),
            const SizedBox(height: 10),
            if (past)
              Text(context.strings.checkSeparately, style: text.bodyMedium),
            for (final item in items)
              InkWell(
                onTap: () => context.push(Routes.itemDetails(item.id)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  child: Row(
                    children: [
                      FoodImage(
                        name: item.displayName,
                        category: item.category,
                        imageUrl: item.imageUrl,
                        photoPath: item.photoPath,
                        framed: false,
                        size: 52,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              context.strings.productName(item.displayName),
                              style: text.titleSmall,
                            ),
                            Text(
                              '${context.strings.quantityLabel(item.quantity, item.unit)}  ·  ${context.strings.storage(item.storageLocation)}',
                              style: text.labelMedium,
                            ),
                            if (!past)
                              Text(
                                context.strings.remaining(item),
                                style: text.labelMedium?.copyWith(
                                  color: item.status.color,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Icon(Icons.arrow_forward_ios_rounded, size: 15),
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
