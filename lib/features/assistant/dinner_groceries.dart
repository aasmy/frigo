import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/recipe.dart';
import '../../core/repositories/shopping_repository.dart';
import '../../core/services/recipes/ingredients.dart';
import '../../core/theme/app_colors.dart';
import '../../l10n/recipe_strings.dart';
import '../../l10n/strings.dart';

/// One shopping decision per ingredient, even when several dinners use it.
/// Presence in the kitchen or list never establishes how much is available.
class DinnerGroceries extends ConsumerStatefulWidget {
  const DinnerGroceries({
    super.key,
    required this.dinners,
    required this.openList,
  });

  final List<Recipe> dinners;
  final VoidCallback openList;

  @override
  ConsumerState<DinnerGroceries> createState() => _DinnerGroceriesState();
}

class _DinnerGroceriesState extends ConsumerState<DinnerGroceries> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final style = Theme.of(context).textTheme;
    final needs = <String, ({String name, Set<int> nights})>{};
    for (final (index, recipe) in widget.dinners.indexed) {
      for (final missing in recipe.missingIngredients) {
        final name = strings.ingredientFor(recipe, missing.name);
        final entry = needs.putIfAbsent(
          shoppingKey(name),
          () => (name: name, nights: <int>{}),
        );
        entry.nights.add(index + 1);
      }
    }
    if (needs.isEmpty) return const SizedBox.shrink();
    final listed = listedIngredients(ref.watch(openShoppingItemsProvider));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        Semantics(
          expanded: _expanded,
          child: OutlinedButton.icon(
            icon: Icon(_expanded ? Icons.expand_less : Icons.expand_more),
            label: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(strings.dinnerGroceries, textAlign: TextAlign.center),
            ),
            onPressed: () => setState(() => _expanded = !_expanded),
          ),
        ),
        if (_expanded) ...[
          const SizedBox(height: 14),
          Text(strings.dinnerGroceriesHint, style: style.bodyMedium),
          const SizedBox(height: 8),
          for (final MapEntry(key: key, value: item) in needs.entries)
            Row(
              key: ValueKey('plan-$key'),
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(item.name, style: style.titleMedium),
                        Text(
                          item.nights.map(strings.planNight).join(' · '),
                          style: style.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
                if (listed.contains(key))
                  IconButton(
                    onPressed: null,
                    disabledColor: AppColors.primary,
                    tooltip: strings.onList(item.name),
                    icon: const Icon(CupertinoIcons.checkmark_circle_fill),
                  )
                else
                  IconButton(
                    tooltip: strings.addIngredient(item.name),
                    icon: const Icon(CupertinoIcons.plus_circle),
                    onPressed: () => ref
                        .read(shoppingListProvider.notifier)
                        .addNeed(item.name),
                  ),
              ],
            ),
          const SizedBox(height: 10),
          FilledButton(
            onPressed: widget.openList,
            child: Text(strings.viewShopping),
          ),
        ],
      ],
    );
  }
}
