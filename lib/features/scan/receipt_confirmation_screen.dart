import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/receipt_item.dart';
import '../../core/repositories/inventory_repository.dart';
import '../../core/theme/app_colors.dart';
import '../../l10n/strings.dart';
import '../../core/theme/app_typography.dart';
import '../../shared/motion/motion.dart';
import '../../shared/widgets/receipt_item_row.dart';
import '../../shared/widgets/receipt_photo.dart';
import '../inventory/edit_item_sheet.dart';
import 'controller/scan_controller.dart';

class ReceiptConfirmationScreen extends ConsumerStatefulWidget {
  const ReceiptConfirmationScreen({super.key});

  @override
  ConsumerState<ReceiptConfirmationScreen> createState() => _ReviewState();
}

class _ReviewState extends ConsumerState<ReceiptConfirmationScreen> {
  bool compare = false;
  @override
  Widget build(BuildContext context) {
    final state = ref.watch(scanControllerProvider);
    if (state is! ScanReview) return const SizedBox.shrink();
    final controller = ref.read(scanControllerProvider.notifier);
    final draft = state.draft;
    final money = context.strings.receiptMoney(draft.currency);
    final food = draft.items.where((i) => i.isFood).toList();
    final other = draft.items.where((i) => !i.isFood).toList();
    final count = food.where((i) => i.included).length;
    final allSelected = count == food.length;
    final text = Theme.of(context).textTheme;
    ref.watch(inventoryProvider);
    final inventory = ref.read(inventoryProvider.notifier);

    final matches = <String, String>{};
    for (final item in food) {
      final existing = context.strings.stockQuantities(
        inventory.matching(item.normalizedName),
      );
      if (existing.isNotEmpty) matches[item.id] = existing;
    }
    Future<void> editLine([ReceiptItem? item]) async {
      final result = await showModalBottomSheet<ReceiptItem>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        sheetAnimationStyle: reduceMotion(context)
            ? AnimationStyle.noAnimation
            : null,
        builder: (context) => SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: ItemEditor.review(
              item,
              draft.purchaseDate,
              currency: draft.currency,
            ),
          ),
        ),
      );

      if (result == null || !context.mounted) return;
      if (item == null) {
        controller.addItem(result);
      } else {
        controller.updateItem(result);
      }
    }

    Widget line(ReceiptItem item) {
      return ReceiptItemRow(
        key: ValueKey(item.id),
        item: item,
        price: item.price == null ? null : money.format(item.price!),
        existing: compare || matches.length <= 2 ? matches[item.id] : null,
        onChanged: controller.updateItem,
        onEdit: () => editLine(item),
      );
    }

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.only(bottom: 18),
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(20, 18, 12, 12),
                decoration: const BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: BorderRadius.only(
                    bottomRight: Radius.circular(42),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            onTap: () =>
                                _store(context, controller, draft.merchant),
                            child: Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    draft.merchant,
                                    style: AppTypography.display(36),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                const Icon(CupertinoIcons.pencil, size: 20),
                              ],
                            ),
                          ),
                        ),
                        ReceiptPhoto(draft.imagePath),
                      ],
                    ),
                    TextButton.icon(
                      style: TextButton.styleFrom(padding: EdgeInsets.zero),
                      onPressed: () async {
                        final now = DateTime.now();
                        final initial = draft.purchaseDate.isAfter(now)
                            ? now
                            : draft.purchaseDate;
                        final date = await showDialog<DateTime>(
                          context: context,
                          animationStyle: reduceMotion(context)
                              ? AnimationStyle.noAnimation
                              : null,
                          builder: (_) => DatePickerDialog(
                            helpText: context.strings.purchaseDate,
                            initialDate: initial,
                            firstDate: DateTime(initial.year - 10),
                            lastDate: now,
                          ),
                        );
                        if (context.mounted && date != null) {
                          controller.setPurchaseDate(date);
                        }
                      },
                      icon: const Icon(CupertinoIcons.calendar, size: 18),
                      label: Text(
                        context.strings.dateLabel(draft.purchaseDate),
                      ),
                    ),
                  ],
                ),
              ),
              if (state.fellBack)
                Container(
                  color: AppColors.useSoonSoft,
                  padding: const EdgeInsets.fromLTRB(20, 12, 16, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          context.strings.localRead,
                          style: text.bodyMedium,
                        ),
                      ),
                      if (!state.edited)
                        TextButton(
                          onPressed: controller.retry,
                          child: Text(context.strings.retry),
                        ),
                    ],
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.strings.groceries,
                          style: AppTypography.display(26),
                        ),
                        AnimatedCounter(
                          count,
                          format: (value) =>
                              context.strings.selectedOf(value, food.length),
                          style: text.labelMedium,
                        ),
                      ],
                    ),
                    if (food.length > 1)
                      TextButton(
                        style: TextButton.styleFrom(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(64, 44),
                        ),
                        onPressed: () =>
                            controller.selectGroceries(!allSelected),
                        child: Text(
                          allSelected
                              ? context.strings.deselectGroceries
                              : context.strings.selectAllGroceries,
                        ),
                      ),
                  ],
                ),
              ),
              if (matches.length > 2)
                TextButton.icon(
                  style: TextButton.styleFrom(
                    alignment: AlignmentDirectional.centerStart,
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                  ),
                  icon: Icon(
                    compare
                        ? CupertinoIcons.chevron_up
                        : CupertinoIcons.chevron_down,
                    size: 14,
                  ),
                  onPressed: () => setState(() => compare = !compare),
                  label: Text(
                    compare
                        ? context.strings.hideKitchen
                        : context.strings.kitchenMatches(matches.length),
                  ),
                ),
              for (final item in food) line(item),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                  ),
                  icon: const Icon(CupertinoIcons.plus_circle, size: 21),
                  label: Text(context.strings.addMissedItem),
                  onPressed: () => editLine(),
                ),
              ),
              if (other.isNotEmpty) ...[
                const Divider(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 2),
                  child: Text(
                    context.strings.leftOff,
                    style: AppTypography.caption,
                  ),
                ),
                for (final item in other) line(item),
              ],
            ],
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: count > 0 ? controller.confirm : null,
              child: Text(
                count == 0
                    ? context.strings.selectGroceries
                    : context.strings.addCount(count),
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _store(
    BuildContext context,
    ScanController controller,
    String current,
  ) async {
    var name = current;
    final result = await showDialog<String>(
      context: context,
      animationStyle: reduceMotion(context) ? AnimationStyle.noAnimation : null,
      builder: (context) => AlertDialog(
        title: Text(context.strings.storeName),
        content: TextFormField(
          initialValue: name,
          autofocus: true,
          onChanged: (s) => name = s,
          onFieldSubmitted: (s) => Navigator.pop(context, s.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.strings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, name.trim()),
            child: Text(context.strings.save),
          ),
        ],
      ),
    );
    if (context.mounted && result != null && result.isNotEmpty) {
      controller.setMerchant(result);
    }
  }
}
