import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/enums.dart';
import '../../core/models/inventory_item.dart';
import '../../core/repositories/inventory_repository.dart';
import '../../core/repositories/receipt_repository.dart';
import '../../core/repositories/shopping_repository.dart';
import '../../core/routing/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_typography.dart';
import '../../shared/motion/motion.dart';
import '../../core/utils/formatting.dart';
import '../../shared/widgets/food_image.dart';
import 'edit_item_sheet.dart';

class InventoryItemDetailsScreen extends ConsumerWidget {
  const InventoryItemDetailsScreen({super.key, required this.itemId});

  final String itemId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(inventoryProvider);
    final item = ref.read(inventoryProvider.notifier).byId(itemId);
    final text = Theme.of(context).textTheme;

    if (item == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(
          child: Text('This item is no longer in your kitchen.'),
        ),
      );
    }

    final notifier = ref.read(inventoryProvider.notifier);
    final receipt = item.receiptId == null
        ? null
        : ref.read(receiptsProvider.notifier).byId(item.receiptId!);

    final status = item.status;
    final estimate = item.estimatedExpirationDate;
    final frozen = status == FreshnessStatus.frozen;
    final messenger = ScaffoldMessenger.of(context);
    void remove() {
      notifier.removeItem(item.id);
      context.pop();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('Removed ${item.displayName}'),
            action: SnackBarAction(
              label: 'Undo',
              textColor: AppColors.butter,
              onPressed: () => notifier.addItem(item),
            ),
          ),
        );
    }

    final shelf = item.storageLocation.label;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: status.softColor,
        actions: [
          TextButton.icon(
            onPressed: () => showEditItemSheet(context, ref, item),
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: const Text('Edit'),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: status.softColor,
                borderRadius: const BorderRadius.only(
                  bottomRight: Radius.circular(60),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 4, 20, 28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                status.label.toUpperCase(),
                                style: AppTypography.caption.copyWith(
                                  color: status.color,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                switch (status) {
                                  FreshnessStatus.frozen => 'In the freezer',
                                  FreshnessStatus.unknown => 'No date',
                                  FreshnessStatus.expired => 'Check first',
                                  _ when (item.daysUntilExpiration ?? 0) > 60 =>
                                    'Over 2 months',
                                  _ => item.daysLeftLabel,
                                },
                                style: AppTypography.display(
                                  36,
                                  color: status.color,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        FoodImage(
                          name: item.displayName,
                          category: item.category,
                          imageUrl: item.imageUrl,
                          photoPath: item.photoPath,
                          framed: false,
                          size: (MediaQuery.sizeOf(context).width * .4).clamp(
                            100,
                            190,
                          ),
                          radius: 38,
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(item.displayName, style: text.displaySmall),
                    const SizedBox(height: 8),
                    Text(
                      '${item.quantityLabel}   ·   $shelf   ·   ${item.category.label}',
                      style: text.bodyMedium,
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () =>
                              _usedSome(context, notifier, item, remove),
                          child: const Text(
                            'Used some',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton.icon(
                          icon: const Icon(Icons.check_rounded, size: 19),
                          onPressed: remove,
                          label: const Text('Finished'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  _InfoRow(
                    label: 'Purchased',
                    value: Fmt.date(item.purchaseDate),
                  ),
                  if (!frozen)
                    _InfoRow(
                      label: 'Estimated freshness',
                      value: estimate == null ? 'No date' : Fmt.date(estimate),
                    ),
                  if (receipt != null)
                    _InfoRow(
                      label: 'Receipt',
                      value: receipt.merchant,
                      onTap: () =>
                          context.push(Routes.receiptDetails(receipt.id)),
                    ),
                  const SizedBox(height: 10),
                  Text(
                    'Freshness dates are estimates. Always check food before eating.',
                    style: text.labelMedium,
                  ),
                  const SizedBox(height: 18),
                  const Divider(),
                  if (!frozen)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(
                        CupertinoIcons.snow,
                        color: AppColors.freezer,
                      ),
                      title: const Text('Move to freezer'),
                      onTap: () {
                        notifier.updateItem(
                          item.copyWith(
                            storageLocation: StorageLocation.freezer,
                            manualStatus: FreshnessStatus.frozen,
                          ),
                        );
                        messenger
                          ..hideCurrentSnackBar()
                          ..showSnackBar(
                            SnackBar(
                              content: Text(
                                'Moved ${item.displayName} to freezer',
                              ),
                              action: SnackBarAction(
                                label: 'Undo',
                                textColor: AppColors.butter,
                                onPressed: () {
                                  final current = notifier.byId(item.id);
                                  if (current?.storageLocation ==
                                      StorageLocation.freezer) {
                                    notifier.updateItem(
                                      current!.copyWith(
                                        storageLocation: item.storageLocation,
                                        manualStatus: item.manualStatus,
                                      ),
                                    );
                                  }
                                },
                              ),
                            ),
                          );
                      },
                    ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(CupertinoIcons.bag_badge_plus),
                    title: const Text('Add to shopping list'),
                    onTap: () {
                      final added = ref
                          .read(shoppingListProvider.notifier)
                          .addNeed(item.displayName);
                      messenger
                        ..hideCurrentSnackBar()
                        ..showSnackBar(
                          SnackBar(
                            content: Text(
                              added
                                  ? '${item.displayName} added to your list'
                                  : '${item.displayName} is already on your list',
                            ),
                          ),
                        );
                    },
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(
                      CupertinoIcons.trash,
                      color: AppColors.expired,
                    ),
                    title: const Text(
                      'Remove from kitchen',
                      style: TextStyle(color: AppColors.expired),
                    ),
                    onTap: remove,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _usedSome(
    BuildContext context,
    InventoryNotifier notifier,
    InventoryItem item,
    VoidCallback remove,
  ) async {
    final wholePieces =
        item.unit == 'piece' &&
        item.quantity >= 2 &&
        item.quantity <= 100 &&
        item.quantity == item.quantity.roundToDouble();
    double value = wholePieces
        ? (item.quantity / 2).ceilToDouble()
        : item.quantity / 2;
    final result = await showModalBottomSheet<double>(
      context: context,
      sheetAnimationStyle: reduceMotion(context)
          ? AnimationStyle.noAnimation
          : null,
      builder: (_) => SafeArea(
        child: SingleChildScrollView(
          child: StatefulBuilder(
            builder: (context, setState) => Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'How much is left?',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    Fmt.quantity(value, item.unit),
                    style: AppTypography.display(36),
                  ),
                  Slider(
                    value: value.clamp(0, item.quantity),
                    max: item.quantity,
                    divisions: wholePieces ? item.quantity.round() : 20,
                    onChanged: (v) => setState(() => value = v),
                  ),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () => Navigator.pop(context, value),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary,
                      ),
                      child: const Text('Save'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (!context.mounted) return;
    if (result != null) {
      if (result <= 0) {
        remove();
      } else {
        notifier.updateItem(item.copyWith(quantity: result));
      }
    }
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value, this.onTap});
  final String label;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
        child: Row(
          children: [
            Expanded(child: Text(label, style: text.labelMedium)),
            Flexible(
              child: Text(
                value,
                textAlign: TextAlign.end,
                style: text.bodyMedium?.copyWith(
                  color: onTap != null
                      ? AppColors.primary
                      : AppColors.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
