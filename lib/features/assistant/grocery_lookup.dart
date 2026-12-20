import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/inventory_item.dart';
import '../../core/repositories/inventory_repository.dart';
import '../../core/repositories/shopping_repository.dart';
import '../../core/routing/route_names.dart';
import '../../core/services/recipes/ingredients.dart';
import '../../core/theme/app_colors.dart';
import '../../l10n/strings.dart';
import 'lookup_sheet.dart';

class GroceryLookup extends ConsumerStatefulWidget {
  const GroceryLookup({super.key});

  @override
  ConsumerState<GroceryLookup> createState() => _GroceryLookupState();
}

class _GroceryLookupState extends ConsumerState<GroceryLookup> {
  final _query = TextEditingController();
  String? _selected;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _choose(String? id) {
    FocusScope.of(context).unfocus();
    setState(() => _selected = id);
  }

  void _open(String path) => Navigator.pop(context, (path, null));

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final items = ref.watch(inventoryProvider);
    final query = kitchenSearchKey(_query.text);
    final matches =
        items.where((item) => strings.matchesFood(item, query)).toList()..sort(
          (a, b) => a.displayName.toLowerCase().compareTo(
            b.displayName.toLowerCase(),
          ),
        );
    return LookupSheet(
      child: _selected != null
          ? _details(items.where((item) => item.id == _selected).firstOrNull)
          : LookupList(
              title: strings.checkGrocery,
              query: _query,
              onChanged: (_) => setState(() {}),
              count: matches.length,
              empty: items.isEmpty
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(strings.stockHint),
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed: () => _open(Routes.manualAdd),
                          child: Text(strings.addItem),
                        ),
                      ],
                    )
                  : null,
              itemBuilder: (_, index) {
                final item = matches[index];
                return ListTile(
                  key: ValueKey(item.id),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 22,
                    vertical: 4,
                  ),
                  title: Text(item.displayName),
                  subtitle: Text(
                    [
                      strings.stockAmount(item),
                      strings.storage(item.storageLocation),
                      strings.remaining(item),
                    ].join(' · '),
                  ),
                  trailing: const Icon(
                    Icons.chevron_right,
                    color: AppColors.clay,
                  ),
                  onTap: () => _choose(item.id),
                );
              },
            ),
    );
  }

  Widget _details(InventoryItem? item) {
    final strings = context.strings;
    final text = Theme.of(context).textTheme;
    final date = item?.trackedDate;
    final list = ref
        .watch(openShoppingItemsProvider)
        .where(
          (need) =>
              item != null &&
              shoppingKey(need.name) == shoppingKey(item.displayName),
        );
    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 0, 22, 24),
      children: [
        LookupHeading(item?.displayName ?? strings.itemGone),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () => _choose(null),
            icon: const Icon(Icons.arrow_back, size: 18),
            label: Text(strings.searchKitchen),
          ),
        ),
        if (item != null) ...[
          const SizedBox(height: 14),
          Text(
            '${strings.stockAmount(item)} · ${strings.storage(item.storageLocation)}',
            style: text.titleLarge,
          ),
          const SizedBox(height: 16),
          Text(strings.trackedDateLabel(item), style: text.titleMedium),
          if (date != null) Text(strings.remaining(item)),
          const SizedBox(height: 8),
          if (date != null)
            Text(
              item.packageDate == null
                  ? strings.freshnessNote
                  : (item.daysUntilExpiration ?? 0) < 0
                  ? strings.pastLabelNote
                  : strings.trackingLabelDate,
              style: text.bodySmall,
            ),
          const SizedBox(height: 16),
          const Divider(),
          const SizedBox(height: 12),
          Text(strings.shoppingList, style: text.titleMedium),
          const SizedBox(height: 6),
          if (list.isEmpty)
            Text(strings.noOpenMatch)
          else
            for (final need in list)
              Text([need.name, ?need.quantityLabel].join(' · ')),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: () => _open(Routes.itemDetails(item.id)),
            child: Text(strings.openGrocery),
          ),
          TextButton(
            onPressed: () => _open(Routes.shoppingList),
            child: Text(strings.viewShopping),
          ),
        ],
      ],
    );
  }
}
