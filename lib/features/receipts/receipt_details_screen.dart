import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/receipt_item.dart';
import '../../core/repositories/receipt_repository.dart';
import '../../core/routing/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../l10n/strings.dart';
import '../../core/theme/app_typography.dart';
import '../../shared/widgets/receipt_photo.dart';
import '../../shared/widgets/route_back_button.dart';

class ReceiptDetailsScreen extends ConsumerWidget {
  const ReceiptDetailsScreen({super.key, required this.receiptId});
  final String receiptId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(receiptsProvider);
    final history = ref.read(receiptsProvider.notifier);
    final receipt = history.byId(receiptId);
    final text = Theme.of(context).textTheme;
    if (receipt == null) {
      return Scaffold(
        appBar: AppBar(leading: const RouteBackButton(Routes.receiptHistory)),
        body: Center(
          child: TextButton(
            onPressed: () => context.go(Routes.receiptHistory),
            child: Text(context.strings.seeHistory),
          ),
        ),
      );
    }
    final formatter = context.strings.receiptMoney(receipt.currency);
    final priced = receipt.pricedItemCount;
    final added = receipt.items.where((i) => i.isFood && i.included).length;
    return Scaffold(
      appBar: AppBar(
        leading: const RouteBackButton(Routes.receiptHistory),
        backgroundColor: AppColors.primarySoft,
        title: Text(context.strings.purchase, style: AppTypography.caption),
        actions: [ReceiptPhoto(receipt.imagePath)],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            Container(
              color: AppColors.primarySoft,
              padding: const EdgeInsets.fromLTRB(22, 8, 22, 26),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(receipt.merchant, style: AppTypography.display(38)),
                  const SizedBox(height: 10),
                  Text(
                    '${context.strings.dateLabel(receipt.purchaseDate)}   ·   ${context.strings.itemsAdded(added)}',
                    style: text.bodyMedium,
                  ),
                ],
              ),
            ),
            const _Edge(),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 22, 20, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final item in receipt.items)
                    _Line(
                      item: item,
                      price: item.price == null
                          ? null
                          : formatter.format(item.price!),
                    ),
                  if (receipt.total != null) ...[
                    const SizedBox(height: 8),
                    const Divider(),
                    const SizedBox(height: 12),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 14,
                      children: [
                        Text(
                          receipt.hasPartialTotal
                              ? context.strings.partialSubtotal
                              : context.strings.itemsSubtotal,
                          style: text.titleMedium,
                        ),
                        Text(
                          formatter.format(receipt.total!),
                          style: AppTypography.display(
                            28,
                            color: AppColors.primary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      context.strings.priceNote(priced, receipt.items.length),
                      style: text.labelMedium,
                    ),
                  ],
                  const SizedBox(height: 28),
                  TextButton.icon(
                    onPressed: () {
                      final messenger = ScaffoldMessenger.of(context);
                      history.delete(receipt.id, allowUndo: true);
                      final message = context.strings.receiptRemoved;
                      final undo = context.strings.undo;
                      context.popOrGo(Routes.receiptHistory);
                      messenger.hideCurrentSnackBar();
                      messenger
                          .showSnackBar(
                            SnackBar(
                              content: Text(message),
                              action: SnackBarAction(
                                label: undo,
                                textColor: AppColors.butter,
                                onPressed: () => history.save(receipt),
                              ),
                            ),
                          )
                          .closed
                          .then((_) => history.finishDelete(receipt));
                    },
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.expired,
                    ),
                    icon: const Icon(CupertinoIcons.trash, size: 19),
                    label: Text(context.strings.removeHistory),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.item, required this.price});
  final ReceiptItem item;
  final String? price;
  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final flag = !item.isFood
        ? context.strings.nonFood
        : !item.included
        ? context.strings.skipped
        : context.strings.storage(item.effectiveStorage);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.strings.productName(item.normalizedName),
                  style: text.titleSmall,
                ),
                const SizedBox(height: 2),
                Text(
                  '${item.quantityKnown ? context.strings.quantityLabel(item.quantity, item.unit) : context.strings.unknownAmount}  ·  $flag',
                  style: text.labelMedium,
                ),
              ],
            ),
          ),
          if (price != null) ...[
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                price!,
                textAlign: TextAlign.end,
                style: text.bodyLarge?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Edge extends StatelessWidget {
  const _Edge();
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => SizedBox(
      height: 9,
      child: ClipRect(
        child: OverflowBox(
          maxHeight: 18,
          minHeight: 18,
          alignment: Alignment.bottomCenter,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              for (int i = 0; i < (box.maxWidth / 18).floor(); i++)
                const SizedBox.square(
                  dimension: 18,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColors.primarySoft,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
