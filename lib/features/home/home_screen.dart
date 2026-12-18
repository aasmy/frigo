import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/enums.dart';
import '../../core/models/inventory_item.dart';
import '../../core/providers/service_providers.dart';
import '../../core/repositories/inventory_repository.dart';
import '../../core/repositories/preferences_repository.dart';
import '../../core/repositories/recipe_repository.dart';
import '../../core/repositories/shopping_repository.dart';
import '../../core/routing/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/formatting.dart';
import '../../shared/motion/motion.dart';
import '../../shared/widgets/food_image.dart';
import '../../shared/widgets/frigo_illustration.dart';
import '../../shared/widgets/frigo_logo.dart';
import '../../shared/widgets/recipe_card.dart';

const _margin = EdgeInsets.symmetric(horizontal: 20);

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final compact =
        MediaQuery.sizeOf(context).width <
        370 * MediaQuery.textScalerOf(context).scale(1);
    final inventory = ref.watch(inventoryProvider);
    final soon = ref.watch(useSoonProvider);
    final name = ref
        .watch(preferencesProvider.select((p) => p.displayName))
        ?.trim();
    final text = Theme.of(context).textTheme;
    final need = ref.watch(shoppingNeedCountProvider);
    final empty = inventory.isEmpty;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () async {
            if (!empty) ref.invalidate(recipeSuggestionsProvider);
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(top: 16, bottom: 36),
            children: [
              Padding(
                padding: _margin,
                child: Row(
                  children: [
                    Expanded(
                      child: empty
                          ? const FrigoWordmark()
                          : Text(
                              Fmt.date(DateTime.now()).toUpperCase(),
                              style: AppTypography.caption.copyWith(
                                color: AppColors.clay,
                              ),
                            ),
                    ),
                    if (ref.watch(assistantAvailableProvider))
                      if (compact)
                        IconButton(
                          tooltip: 'Ask Frigo',
                          icon: const Icon(
                            CupertinoIcons.chat_bubble_2,
                            size: 22,
                          ),
                          onPressed: () => context.push(Routes.assistant),
                        )
                      else
                        TextButton.icon(
                          onPressed: () => context.push(Routes.assistant),
                          icon: const Icon(
                            CupertinoIcons.chat_bubble_2,
                            size: 19,
                          ),
                          label: const Text('Ask Frigo'),
                        ),
                    IconButton(
                      tooltip: 'Reminder settings',
                      onPressed: () => context.go(Routes.settings),
                      icon: const Icon(CupertinoIcons.bell, size: 23),
                    ),
                    IconButton(
                      tooltip: 'Shopping list, $need to buy',
                      onPressed: () => context.push(Routes.shoppingList),
                      icon: Badge(
                        isLabelVisible: need > 0,
                        backgroundColor: AppColors.clay,
                        label: AnimatedCounter(
                          need,
                          style: text.labelSmall?.copyWith(
                            color: AppColors.onPrimary,
                          ),
                        ),
                        child: const Icon(CupertinoIcons.bag, size: 23),
                      ),
                    ),
                  ],
                ),
              ),
              if (empty)
                const _FirstShop()
              else ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                  child: Text(
                    name == null || name.isEmpty
                        ? Fmt.greeting()
                        : '${Fmt.greeting()}, $name',
                    style: compact
                        ? AppTypography.display(33)
                        : text.displaySmall,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (soon.isNotEmpty) ...[
                  _Heading(
                    title: 'Use soon',
                    action: 'Rescue plan',
                    onTap: () => context.push(Routes.rescue),
                  ),
                  _UseSoon(items: soon.take(8).toList()),
                  const SizedBox(height: 16),
                ],
                _Heading(
                  title: 'What to cook tonight?',
                  action: 'Recipes',
                  onTap: () => context.go(Routes.recipes),
                ),
                Padding(
                  padding: _margin,
                  child: ref
                      .watch(recipeSuggestionsProvider)
                      .when(
                        loading: () => const _FindingRecipe(),
                        error: (_, _) => TextButton.icon(
                          icon: const Icon(Icons.refresh_rounded),
                          onPressed: () =>
                              ref.invalidate(recipeSuggestionsProvider),
                          label: const Text(
                            'Couldn’t load a recipe. Try again',
                          ),
                        ),
                        data: (recipes) {
                          if (recipes.isEmpty) {
                            return const Text(
                              'Add a few groceries to find recipes that fit your kitchen.',
                            );
                          }
                          final recipe = recipes.first;
                          return RecipeHeroCard(
                            recipe: recipe,
                            onTap: () => context.push(
                              Routes.recipeDetails(recipe.id),
                              extra: recipe,
                            ),
                          );
                        },
                      ),
                ),
                const SizedBox(height: 24),
                _KitchenSummary(items: inventory),
                const SizedBox(height: 10),
                Padding(
                  padding: _margin,
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    onTap: () => context.push(Routes.shoppingList),
                    title: const Text('Shopping list'),
                    subtitle: Text(
                      need == 0
                          ? 'Add something for your next trip'
                          : '$need to buy',
                    ),
                    leading: const Icon(CupertinoIcons.bag),
                    trailing: const Icon(Icons.arrow_forward_rounded),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _FirstShop extends StatelessWidget {
  const _FirstShop();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 28, 0, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(64),
              bottomRight: Radius.circular(64),
            ),
            child: AspectRatio(
              aspectRatio: 1.42,
              child: Image.asset(
                FrigoArt.emptyKitchen.path,
                fit: BoxFit.cover,
                cacheWidth:
                    (MediaQuery.sizeOf(context).width *
                            MediaQuery.devicePixelRatioOf(context) *
                            1.26)
                        .ceil()
                        .clamp(1, 1200),
                excludeFromSemantics: true,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 32, 24, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Stock your kitchen', style: text.displaySmall),
                const SizedBox(height: 12),
                Text(
                  'Add your groceries to see what’s fresh, what to use first and what to cook.',
                  style: text.bodyLarge?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 28),
                FilledButton.icon(
                  onPressed: () => context.push(Routes.scan),
                  icon: const Icon(CupertinoIcons.viewfinder),
                  label: const Text('Scan a receipt'),
                ),
                const SizedBox(height: 6),
                TextButton.icon(
                  onPressed: () => context.push(Routes.manualAdd),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Add by hand'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading({
    required this.title,
    required this.action,
    required this.onTap,
  });
  final String title;
  final String action;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 0, 12, 6),
    child: Row(
      children: [
        Expanded(child: Text(title, style: AppTypography.display(23))),
        TextButton(
          onPressed: onTap,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                action,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: AppColors.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 4),
              const Icon(Icons.arrow_outward_rounded, size: 15),
            ],
          ),
        ),
      ],
    ),
  );
}

class _UseSoon extends StatelessWidget {
  const _UseSoon({required this.items});
  final List<InventoryItem> items;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scale = MediaQuery.textScalerOf(context);
    return SizedBox(
      height: 104 + scale.scale(17) * 2.6 + scale.scale(13) * 1.6,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: _margin,
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, index) {
          final item = items[index];
          final status = item.status;
          final past = status == FreshnessStatus.expired;
          return PressableScale(
            onTap: () => context.push(Routes.itemDetails(item.id)),
            child: Container(
              width: scale.scale(140).clamp(140, 216),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                color: past
                    ? status.softColor
                    : item.daysUntilExpiration == 0
                    ? AppColors.apricot
                    : AppColors.useSoonSoft,
              ),
              padding: const EdgeInsets.fromLTRB(14, 6, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Align(
                    alignment: Alignment.center,
                    child: FoodImage(
                      name: item.displayName,
                      category: item.category,
                      imageUrl: item.imageUrl,
                      photoPath: item.photoPath,
                      size: 76,
                      framed: false,
                      radius: 16,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    item.displayName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: text.titleMedium,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    past ? status.label : item.daysLeftLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: status.color,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _KitchenSummary extends StatelessWidget {
  const _KitchenSummary({required this.items});
  final List<InventoryItem> items;

  @override
  Widget build(BuildContext context) {
    final counts = <FreshnessStatus, int>{};
    for (final item in items) {
      counts.update(item.status, (v) => v + 1, ifAbsent: () => 1);
    }
    return Padding(
      padding: _margin,
      child: PressableScale(
        onTap: () => context.go(Routes.kitchen),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'In your kitchen',
                    style: AppTypography.display(23),
                  ),
                ),
                AnimatedCounter(items.length, style: AppTypography.display(30)),
                const SizedBox(width: 6),
                const Icon(Icons.arrow_outward_rounded, size: 18),
              ],
            ),
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Row(
                children: [
                  for (final status in FreshnessStatus.values)
                    if (counts.containsKey(status))
                      Expanded(
                        flex: counts[status]!,
                        child: Container(height: 9, color: status.color),
                      ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 16,
              runSpacing: 8,
              children: [
                for (final status in FreshnessStatus.values)
                  if (counts.containsKey(status))
                    Text(
                      '${counts[status]} ${status.label.toLowerCase()}',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: status.color,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _FindingRecipe extends StatelessWidget {
  const _FindingRecipe();

  @override
  Widget build(BuildContext context) => Container(
    height: 220,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(26),
      color: AppColors.surfaceTint,
    ),
    alignment: Alignment.center,
    child: const Text('Finding a recipe for your kitchen…'),
  );
}
