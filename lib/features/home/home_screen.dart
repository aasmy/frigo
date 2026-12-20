import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../core/models/enums.dart';
import '../../core/models/inventory_item.dart';
import '../../core/models/recipe.dart';
import '../../core/repositories/inventory_repository.dart';
import '../../core/repositories/preferences_repository.dart';
import '../../core/repositories/recipe_repository.dart';
import '../../core/repositories/shopping_repository.dart';
import '../../core/routing/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../l10n/strings.dart';
import '../../shared/motion/motion.dart';
import '../../shared/widgets/food_image.dart';
import '../../shared/widgets/frigo_illustration.dart';
import '../../shared/widgets/frigo_logo.dart';
import '../../shared/widgets/recipe_card.dart';
import '../../shared/widgets/reminder_switch.dart';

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
    final now = DateTime.now();
    final strings = context.strings;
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
                              DateFormat.yMMMd(
                                strings.localeName,
                              ).format(now).toUpperCase(),
                              style: AppTypography.caption.copyWith(
                                color: AppColors.clay,
                              ),
                            ),
                    ),
                    if (compact)
                      IconButton(
                        tooltip: strings.askFrigo,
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
                        label: Text(strings.askFrigo),
                      ),
                    IconButton(
                      tooltip: strings.reminderSettings,
                      onPressed: () => showReminders(context),
                      icon: const Icon(CupertinoIcons.bell, size: 23),
                    ),
                    IconButton(
                      tooltip:
                          '${strings.shoppingList}, ${strings.needToBuy(need)}',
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
                    strings.greeting(now, name),
                    style: compact
                        ? AppTypography.display(33)
                        : text.displaySmall,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (soon.isNotEmpty) ...[
                  _Heading(
                    title:
                        soon.any(
                          (item) => item.status == FreshnessStatus.expired,
                        )
                        ? strings.worthChecking.replaceAll('\n', ' ')
                        : strings.useSoon,
                    action: strings.rescuePlan,
                    onTap: () => context.push(Routes.rescue),
                  ),
                  _UseSoon(items: soon.take(8).toList()),
                  const SizedBox(height: 16),
                ],
                _Heading(
                  title: strings.mealIdeasToday,
                  action: strings.recipes,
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
                          label: Text(strings.loadRecipeError),
                        ),
                        data: (recipes) {
                          if (recipes.isEmpty) {
                            return const _MealHelp();
                          }
                          return _MealIdea(
                            homeMealChoices(recipes, hour: now.hour),
                          );
                        },
                      ),
                ),
                const SizedBox(height: 24),
                _KitchenSummary(items: inventory),
                const SizedBox(height: 10),
                const Padding(padding: _margin, child: _ShoppingPreview()),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MealHelp extends ConsumerWidget {
  const _MealHelp();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    // Adding groceries cannot help when every local dish is filtered out.
    final filtered = ref.watch(kitchenChatMealsProvider(true)).isEmpty;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
      decoration: const BoxDecoration(
        color: AppColors.primarySoft,
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(28),
          bottomRight: Radius.circular(28),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(strings.noMatchingMeals, style: AppTypography.display(25)),
          if (!filtered) ...[
            const SizedBox(height: 6),
            Text(strings.recipeHint),
          ],
          TextButton.icon(
            style: TextButton.styleFrom(padding: EdgeInsets.zero),
            onPressed: () =>
                context.push(filtered ? Routes.preferences : Routes.manualAdd),
            icon: Icon(
              filtered
                  ? CupertinoIcons.slider_horizontal_3
                  : CupertinoIcons.add,
              size: 18,
            ),
            label: Text(
              filtered ? strings.viewPreferences : strings.addManually,
            ),
          ),
        ],
      ),
    );
  }
}

class _MealIdea extends StatefulWidget {
  const _MealIdea(this.recipes);
  final List<Recipe> recipes;

  @override
  State<_MealIdea> createState() => _MealIdeaState();
}

class _MealIdeaState extends State<_MealIdea> {
  String? _selected;

  @override
  Widget build(BuildContext context) {
    final recipes = widget.recipes;
    final current = recipes.indexWhere((r) => r.id == _selected);
    final index = current < 0 ? 0 : current;
    final recipe = recipes[index];
    return Stack(
      children: [
        Semantics(
          liveRegion: true,
          child: SwapFade(
            child: RecipeHeroCard(
              key: ValueKey(recipe.id),
              recipe: recipe,
              onTap: () =>
                  context.push(Routes.recipeDetails(recipe.id), extra: recipe),
            ),
          ),
        ),
        if (recipes.length > 1)
          PositionedDirectional(
            top: 10,
            end: 12,
            child: TextButton.icon(
              style: TextButton.styleFrom(
                backgroundColor: AppColors.background,
                foregroundColor: AppColors.ink,
                textStyle: Theme.of(context).textTheme.labelMedium,
              ),
              onPressed: () => setState(() {
                _selected = recipes[(index + 1) % recipes.length].id;
              }),
              icon: const Icon(CupertinoIcons.shuffle, size: 18),
              label: Text(context.strings.anotherMealIdea),
            ),
          ),
      ],
    );
  }
}

class _ShoppingPreview extends ConsumerWidget {
  const _ShoppingPreview();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final needs = ref.watch(openShoppingItemsProvider);
    final names = needs.isEmpty
        ? ref.watch(shoppingIdeasProvider)
        : needs.map((i) => i.name);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      onTap: () => context.push(Routes.shoppingList),
      title: Text(strings.shoppingList),
      subtitle: Text(
        names.isEmpty
            ? strings.nextTrip
            : [
                needs.isEmpty
                    ? strings.worthChecking.replaceAll('\n', ' ')
                    : strings.needToBuy(needs.length),
                ...names.take(2).map(strings.productName),
              ].join(' · '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      leading: const Icon(CupertinoIcons.bag),
      trailing: const Icon(Icons.arrow_forward_rounded),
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
                Text(context.strings.stockKitchen, style: text.displaySmall),
                const SizedBox(height: 12),
                Text(
                  context.strings.stockHint,
                  style: text.bodyLarge?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 28),
                FilledButton.icon(
                  onPressed: () => context.push(Routes.scan),
                  icon: const Icon(CupertinoIcons.viewfinder),
                  label: Text(context.strings.scanAReceipt),
                ),
                const SizedBox(height: 6),
                TextButton.icon(
                  onPressed: () => context.push(Routes.manualAdd),
                  icon: const Icon(Icons.add_rounded),
                  label: Text(context.strings.addByHand),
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
    padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 12, 6),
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
    final hasPast = items.any((item) => item.status == FreshnessStatus.expired);
    return SizedBox(
      height:
          104 + scale.scale(17) * 2.6 + scale.scale(13) * (hasPast ? 3 : 1.6),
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
                      photoPath: item.photoPath,
                      size: 76,
                      framed: false,
                      radius: 16,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    context.strings.productName(item.displayName),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: text.titleMedium,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    context.strings.remaining(item),
                    maxLines: past ? 2 : 1,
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
                    context.strings.inKitchen,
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
                      '${context.strings.freshness(status)} · ${counts[status]}',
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
    child: Text(context.strings.findingRecipe),
  );
}
