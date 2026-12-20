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
import '../../core/services/expiration/expiration_estimator.dart';
import '../../core/services/nutrition.dart';
import '../../core/services/recipes/ingredients.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_typography.dart';
import '../../l10n/strings.dart';
import '../../shared/motion/motion.dart';
import '../../shared/widgets/food_image.dart';
import '../../shared/widgets/route_back_button.dart';
import 'edit_item_sheet.dart';
import 'item_heading.dart';
import 'remaining_amount_button.dart';

class InventoryItemDetailsScreen extends StatelessWidget {
  const InventoryItemDetailsScreen({super.key, required this.itemId});

  final String itemId;

  @override
  Widget build(BuildContext context) {
    final kitchenMessenger = ScaffoldMessenger.of(context);
    // An undo for a partial purchase belongs to this item only. Finishing
    // the item closes this route, so its undo belongs on the previous one.
    return ScaffoldMessenger(
      key: ValueKey(itemId),
      child: Consumer(
        builder: (context, ref, _) => _details(context, ref, kitchenMessenger),
      ),
    );
  }

  Widget _details(
    BuildContext context,
    WidgetRef ref,
    ScaffoldMessengerState kitchenMessenger,
  ) {
    final strings = context.strings;
    ref.watch(inventoryProvider);
    final item = ref.read(inventoryProvider.notifier).byId(itemId);
    final text = Theme.of(context).textTheme;

    if (item == null) {
      return Scaffold(
        appBar: AppBar(leading: const RouteBackButton(Routes.kitchen)),
        body: Center(child: Text(strings.itemGone)),
      );
    }

    final notifier = ref.read(inventoryProvider.notifier);
    final receipt = item.receiptId == null
        ? null
        : ref.read(receiptsProvider.notifier).byId(item.receiptId!);

    final facts = ref
        .watch(nutritionProvider)
        .valueOrNull
        ?.lookup(item.displayName);
    final status = item.status;
    final estimate = item.trackedDate;
    final frozen = status == FreshnessStatus.frozen;
    final messenger = ScaffoldMessenger.of(context);
    void remove() {
      notifier.removeItem(item.id);
      context.popOrGo(Routes.kitchen);
      kitchenMessenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(strings.removedItem(item.displayName)),
            action: SnackBarAction(
              label: strings.undo,
              textColor: AppColors.butter,
              onPressed: () => notifier.addItem(item),
            ),
          ),
        );
    }

    final shelf = strings.storage(item.storageLocation);
    final category = strings.foodCategory(item.category);
    final undated = !frozen && estimate == null;
    final warm = ExpirationEstimator.unchilledMeat(
      item.category,
      item.storageLocation,
    );
    final note = switch (status) {
      _ when warm => strings.keepMeatCold,
      _ when undated && needsCanLabel(item.displayName) =>
        strings.coconutCanNote,
      _ when undated => null,
      _ when frozen || item.packageDate == null => strings.freshnessNote,
      FreshnessStatus.expired => strings.pastLabelNote,
      _ => strings.trackingLabelDate,
    };
    return Scaffold(
      appBar: AppBar(
        leading: const RouteBackButton(Routes.kitchen),
        backgroundColor: status.softColor,
        actions: [
          TextButton.icon(
            onPressed: () => showEditItemSheet(context, ref, item),
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: Text(strings.edit),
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
                borderRadius: const BorderRadiusDirectional.only(
                  bottomEnd: Radius.circular(60),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 4, 20, 28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ItemHeading(
                      caption: Text(
                        (status == FreshnessStatus.expired
                                ? strings.remaining(item)
                                : strings.freshness(status))
                            .toUpperCase(),
                        style: AppTypography.caption.copyWith(
                          color: status.color,
                        ),
                      ),
                      title: switch (status) {
                        FreshnessStatus.frozen => strings.inFreezer,
                        FreshnessStatus.unknown => strings.noDate,
                        FreshnessStatus.expired => strings.checkFirst,
                        _ when (item.daysUntilExpiration ?? 0) > 60 =>
                          strings.overTwoMonths,
                        _ => strings.remaining(item),
                      },
                      style: AppTypography.display(36, color: status.color),
                      imageSize: (MediaQuery.sizeOf(context).width * .4).clamp(
                        100,
                        190,
                      ),
                      image: (size) => FoodImage(
                        name: item.displayName,
                        category: item.category,
                        photoPath: item.photoPath,
                        framed: false,
                        size: size,
                        radius: 38,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      context.strings.productName(item.displayName),
                      style: text.displaySmall,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      [
                        strings.stockAmount(item),
                        shelf,
                        if (category != shelf) category,
                      ].join('   ·   '),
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
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final usedSome = OutlinedButton(
                        onPressed: () => item.quantityKnown
                            ? _usedSome(context, notifier, item, remove)
                            : showEditItemSheet(context, ref, item),
                        child: Text(
                          item.quantityKnown
                              ? strings.usedSome
                              : strings.addAmount,
                          textAlign: TextAlign.center,
                        ),
                      );
                      final finished = FilledButton.icon(
                        icon: const Icon(Icons.check_rounded, size: 19),
                        onPressed: remove,
                        label: Text(
                          strings.finished,
                          textAlign: TextAlign.center,
                        ),
                      );
                      final fontSize = MediaQuery.textScalerOf(
                        context,
                      ).scale(text.labelLarge!.fontSize!);
                      final buttonWidth =
                          (constraints.maxWidth - AppSpacing.md) / 2;
                      if (buttonWidth < 2 * AppSpacing.xl + 7 * fontSize) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            usedSome,
                            const SizedBox(height: AppSpacing.sm),
                            finished,
                          ],
                        );
                      }
                      return Row(
                        children: [
                          Expanded(child: usedSome),
                          const SizedBox(width: AppSpacing.md),
                          Expanded(child: finished),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 24),
                  _InfoRow(
                    label: strings.purchased,
                    value: strings.dateLabel(item.purchaseDate),
                  ),
                  if (!frozen && estimate != null)
                    _InfoRow(
                      label: item.packageDate == null
                          ? strings.estimatedFreshness
                          : strings.packageDate,
                      value: strings.dateLabel(estimate),
                    ),
                  if (receipt != null)
                    _InfoRow(
                      label: strings.receipt,
                      value: receipt.merchant,
                      onTap: () =>
                          context.push(Routes.receiptDetails(receipt.id)),
                    ),
                  if (note != null) ...[
                    const SizedBox(height: 10),
                    Text(note, style: text.labelMedium),
                  ],
                  if (undated && !warm)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton.icon(
                        icon: const Icon(CupertinoIcons.calendar, size: 18),
                        label: Text(strings.usePackageDate),
                        onPressed: () => _addPackageDate(context, notifier),
                      ),
                    ),
                  if (facts != null) ...[
                    const SizedBox(height: 24),
                    _Nutrition(facts, key: ValueKey(facts.id)),
                  ],
                  const SizedBox(height: 18),
                  const Divider(),
                  if (notifier.canMoveToFreezer(item))
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(
                        CupertinoIcons.snow,
                        color: AppColors.freezer,
                      ),
                      title: Text(strings.moveToFreezer),
                      onTap: () {
                        if (!notifier.moveToFreezer(item.id)) return;
                        messenger
                          ..hideCurrentSnackBar()
                          ..showSnackBar(
                            SnackBar(
                              content: Text(
                                strings.movedToFreezer(item.displayName),
                              ),
                              action: SnackBarAction(
                                label: strings.undo,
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
                    title: Text(strings.addToList),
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
                                  ? strings.addedToList(item.displayName)
                                  : strings.alreadyOnList(item.displayName),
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
                    title: Text(
                      strings.removeFromKitchen,
                      style: const TextStyle(color: AppColors.expired),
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

  Future<void> _addPackageDate(
    BuildContext context,
    InventoryNotifier notifier,
  ) async {
    final date = await pickPackageDate(context);
    if (!context.mounted || date == null) return;
    final current = notifier.byId(itemId);
    if (current == null || current.trackedDate != null) return;
    notifier.updateItem(current.copyWith(packageDate: date));
    final strings = context.strings;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('${strings.packageDate} · ${strings.dateLabel(date)}'),
          action: SnackBarAction(
            label: strings.undo,
            textColor: AppColors.butter,
            onPressed: () {
              final latest = notifier.byId(itemId);
              if (latest != null && latest.packageDate == date) {
                notifier.updateItem(latest.copyWith(packageDate: null));
              }
            },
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
    final strings = context.strings;
    double value = item.halfPortion;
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
                    strings.howMuchLeft,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  RemainingAmountButton(
                    item: item,
                    value: value,
                    prominent: true,
                    onChanged: (v) => setState(() => value = v),
                  ),
                  Slider(
                    value: value.clamp(0, item.quantity),
                    max: item.quantity,
                    divisions: item.portionDivisions,
                    semanticFormatterCallback: (v) => strings.quantityLeft(
                      strings.quantityLabel(v, item.unit),
                    ),
                    onChanged: (v) => setState(() => value = v),
                  ),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () => Navigator.pop(context, value),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary,
                      ),
                      child: Text(strings.save),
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
      } else if (result < item.quantity) {
        final undo = notifier.applyConsumption([
          ConsumptionChange(
            itemId: item.id,
            action: ConsumptionAction.usedSome,
            remainingQuantity: result,
          ),
        ]);
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                '${strings.productName(item.displayName)} · '
                '${strings.quantityLeft(strings.quantityLabel(result, item.unit))}',
              ),
              action: SnackBarAction(
                label: strings.undo,
                textColor: AppColors.butter,
                onPressed: undo,
              ),
            ),
          );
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

class _Nutrition extends StatefulWidget {
  const _Nutrition(this.facts, {super.key});
  final FoodFacts facts;

  @override
  State<_Nutrition> createState() => _NutritionState();
}

class _NutritionState extends State<_Nutrition> {
  bool _open = false;
  FoodFacts get facts => widget.facts;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final text = Theme.of(context).textTheme;
    String grams(double value) =>
        strings.quantityLabel((value * 10).round() / 10, 'g');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          expanded: _open,
          child: InkWell(
            onTap: () => setState(() => _open = !_open),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      strings.perHundredGrams,
                      style: text.titleMedium,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Icon(
                    _open
                        ? CupertinoIcons.chevron_up
                        : CupertinoIcons.chevron_down,
                    size: 18,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (_open) ...[
          Table(
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            border: const TableBorder(
              horizontalInside: BorderSide(color: AppColors.divider),
            ),
            children: [
              for (final (label, value) in [
                (
                  strings.foodEnergy,
                  strings.recipeText('${facts.energy} kcal'),
                ),
                (strings.foodProtein, grams(facts.protein)),
                (strings.foodCarbs, grams(facts.carbs)),
                (strings.foodFat, grams(facts.fat)),
                if (facts.fiber case final fiber?)
                  (strings.foodFiber, grams(fiber)),
                if (facts.sodiumMg case final sodium?)
                  (strings.foodSodium, '$sodium ${strings.milligramUnit}'),
                if (facts.potassiumMg case final potassium?)
                  (
                    strings.foodPotassium,
                    '$potassium ${strings.milligramUnit}',
                  ),
              ])
                TableRow(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Text(label, style: text.bodyMedium),
                    ),
                    Text(
                      value,
                      textAlign: TextAlign.end,
                      style: text.titleMedium?.copyWith(
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            [
              if (facts.id == 171077)
                strings.rawChickenReference
              else if (facts.raw)
                strings.rawReference,
              'USDA · FDC ${facts.id}',
            ].join(' · '),
            style: text.bodySmall,
          ),
        ],
      ],
    );
  }
}
