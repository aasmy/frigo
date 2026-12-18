import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/enums.dart';
import '../../core/models/inventory_item.dart';
import '../../core/repositories/inventory_repository.dart';
import '../../core/repositories/shopping_repository.dart';
import '../../core/routing/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../shared/motion/motion.dart';
import '../../shared/widgets/frigo_illustration.dart';
import '../../shared/widgets/inventory_item_tile.dart';
import '../../shared/widgets/kitchen_search_bar.dart';
import '../../shared/widgets/swipe_actions.dart';
import 'edit_item_sheet.dart';

class KitchenScreen extends ConsumerStatefulWidget {
  const KitchenScreen({super.key});

  @override
  ConsumerState<KitchenScreen> createState() => _KitchenScreenState();
}

class _KitchenScreenState extends ConsumerState<KitchenScreen> {
  final _search = TextEditingController();
  final _expanded = <StorageLocation>{};
  FreshnessStatus? _status;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _delete(InventoryItem item) {
    final inventory = ref.read(inventoryProvider.notifier);
    inventory.removeItem(item.id);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Removed ${item.displayName}'),
          action: SnackBarAction(
            label: 'Undo',
            textColor: AppColors.butter,
            onPressed: () => inventory.addItem(item),
          ),
        ),
      );
  }

  Widget _row(InventoryItem item, {bool location = false}) => SwipeActions(
    key: ValueKey(item.id),
    onEdit: () => showEditItemSheet(context, ref, item),
    onDelete: () => _delete(item),
    child: InventoryItemTile(
      item: item,
      showLocation: location,
      onTap: () => context.push(Routes.itemDetails(item.id)),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(inventoryProvider);
    final need = ref.watch(shoppingNeedCountProvider);
    final query = _search.text.toLowerCase().trim();
    final counts = <FreshnessStatus, int>{};
    for (final item in all) {
      counts.update(item.status, (n) => n + 1, ifAbsent: () => 1);
    }
    final selected = counts.containsKey(_status) ? _status : null;
    final filtered = selected != null || query.isNotEmpty;
    final matches =
        all
            .where(
              (item) =>
                  (selected == null || item.status == selected) &&
                  (query.isEmpty ||
                      [
                        item.displayName,
                        item.name,
                        item.category.label,
                        item.storageLocation.label,
                      ].any((value) => value.toLowerCase().contains(query))),
            )
            .toList()
          ..sort((a, b) {
            final date = (a.daysUntilExpiration ?? 99999).compareTo(
              b.daysUntilExpiration ?? 99999,
            );
            return date != 0
                ? date
                : a.displayName.toLowerCase().compareTo(
                    b.displayName.toLowerCase(),
                  );
          });
    final groups = {
      for (final loc in StorageLocation.values)
        loc: matches.where((item) => item.storageLocation == loc).toList(),
    };

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: SlidableAutoCloseBehavior(
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(0, 18, 0, 36),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 12, 16),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'My Kitchen',
                        style: AppTypography.display(
                          MediaQuery.sizeOf(context).width < 370 ? 27 : 32,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Shopping list',
                      icon: Badge.count(
                        count: need,
                        isLabelVisible: need > 0,
                        child: const Icon(CupertinoIcons.bag),
                      ),
                      onPressed: () => context.push(Routes.shoppingList),
                    ),
                    IconButton(
                      tooltip: 'Receipt history',
                      icon: const Icon(CupertinoIcons.doc_text),
                      onPressed: () => context.push(Routes.receiptHistory),
                    ),
                    IconButton.filled(
                      tooltip: 'Add an item',
                      icon: const Icon(Icons.add_rounded),
                      style: IconButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: AppColors.onPrimary,
                      ),
                      onPressed: () => context.push(Routes.manualAdd),
                    ),
                  ],
                ),
              ),
              if (all.isEmpty)
                const _EmptyKitchen()
              else ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: KitchenSearchBar(
                    controller: _search,
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(height: 16),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final status in [
                            null,
                            FreshnessStatus.expired,
                            FreshnessStatus.useSoon,
                            FreshnessStatus.fresh,
                            FreshnessStatus.frozen,
                            FreshnessStatus.unknown,
                          ])
                            if (status == null || counts.containsKey(status))
                              _Count(
                                status: status,
                                value: counts[status] ?? all.length,
                                selected: selected == status,
                                onTap: () => setState(
                                  () => _status = selected == status
                                      ? null
                                      : status,
                                ),
                              ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (filtered) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 14, 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            matches.isEmpty
                                ? 'No matches'
                                : '${matches.length} ${matches.length == 1 ? 'item' : 'items'}',
                            style: AppTypography.display(24),
                          ),
                        ),
                        TextButton(
                          onPressed: () => setState(() {
                            _status = null;
                            _search.clear();
                          }),
                          child: const Text('Clear filters'),
                        ),
                      ],
                    ),
                  ),
                  if (matches.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 20),
                      child: Text(
                        'Try the item name, category or storage location.',
                      ),
                    ),
                  for (final item in matches) _row(item, location: true),
                ] else
                  for (final entry in groups.entries)
                    if (entry.value.isNotEmpty) ...[
                      _ShelfTitle(
                        location: entry.key,
                        count: entry.value.length,
                      ),
                      for (final item in entry.value.take(
                        _expanded.contains(entry.key) ? entry.value.length : 4,
                      ))
                        _row(item),
                      if (entry.value.length > 4)
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                              ),
                            ),
                            onPressed: () => setState(() {
                              if (!_expanded.remove(entry.key)) {
                                _expanded.add(entry.key);
                              }
                            }),
                            label: Text(
                              _expanded.contains(entry.key)
                                  ? 'Show less'
                                  : 'Show ${entry.value.length - 4} more',
                            ),
                            icon: Icon(
                              _expanded.contains(entry.key)
                                  ? Icons.expand_less
                                  : Icons.expand_more,
                            ),
                          ),
                        ),
                    ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Count extends StatelessWidget {
  const _Count({
    required this.status,
    required this.value,
    required this.selected,
    required this.onTap,
  });
  final FreshnessStatus? status;
  final int value;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected
        ? AppColors.onPrimary
        : status?.color ?? AppColors.ink;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected
            ? (status?.color ?? AppColors.primary)
            : status?.softColor ?? AppColors.surfaceSunken,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minWidth: 84),
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedCounter(
                  value,
                  style: AppTypography.display(30, color: color),
                ),
                const SizedBox(height: 2),
                Text(
                  status?.label ?? 'All food',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ShelfTitle extends StatelessWidget {
  const _ShelfTitle({required this.location, required this.count});
  final StorageLocation location;
  final int count;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 24, 20, 6),
    child: Row(
      children: [
        Text(location.label, style: AppTypography.display(24)),
        const SizedBox(width: 12),
        const Expanded(child: Divider()),
        const SizedBox(width: 12),
        Text('$count', style: Theme.of(context).textTheme.labelLarge),
      ],
    ),
  );
}

class _EmptyKitchen extends StatelessWidget {
  const _EmptyKitchen();
  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const FrigoIllustration(FrigoArt.emptyKitchen),
          const SizedBox(height: 26),
          Text('Make room for your first shop', style: text.headlineLarge),
          const SizedBox(height: 12),
          Text(
            'Scan a receipt to sort groceries into the fridge, freezer and pantry.',
            style: text.bodyLarge,
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: () => context.push(Routes.scan),
            icon: const Icon(CupertinoIcons.viewfinder),
            label: const Text('Scan a receipt'),
          ),
        ],
      ),
    );
  }
}
