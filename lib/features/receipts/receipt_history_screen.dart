import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/models/receipt.dart';
import '../../core/repositories/receipt_repository.dart';
import '../../core/routing/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../l10n/strings.dart';
import '../../core/theme/app_typography.dart';
import '../../shared/widgets/loading_receipt_state.dart';
import '../../shared/widgets/route_back_button.dart';

class ReceiptHistoryScreen extends ConsumerWidget {
  const ReceiptHistoryScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final receipts = ref.watch(receiptsProvider);
    final text = Theme.of(context).textTheme;
    final month = DateFormat.yMMMM(context.strings.localeName);
    void scan() => context.push(Routes.scan);
    return Scaffold(
      appBar: AppBar(
        leading: const RouteBackButton(Routes.kitchen),
        backgroundColor: receipts.isEmpty ? AppColors.useSoonSoft : null,
        title: Text(
          context.strings.receiptHistory.toUpperCase(),
          style: AppTypography.caption,
        ),
        actions: [
          if (receipts.isNotEmpty)
            IconButton(
              tooltip: context.strings.scanAReceipt,
              onPressed: scan,
              icon: const Icon(CupertinoIcons.viewfinder),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: receipts.isEmpty
            ? ListView(
                children: [
                  const ReceiptGuide(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 28, 20, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.strings.groceryTrips,
                          style: AppTypography.display(36),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          context.strings.historyHint,
                          style: text.bodyLarge,
                        ),
                        const SizedBox(height: 20),
                        FilledButton(
                          onPressed: scan,
                          child: Text(context.strings.scanAReceipt),
                        ),
                      ],
                    ),
                  ),
                ],
              )
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 30),
                itemCount: receipts.length,
                itemBuilder: (context, index) {
                  final receipt = receipts[index];
                  final date = receipt.purchaseDate;
                  final heading =
                      index == 0 ||
                      month.format(date) !=
                          month.format(receipts[index - 1].purchaseDate);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (heading)
                        Padding(
                          padding: EdgeInsets.only(
                            top: index == 0 ? 8 : 24,
                            bottom: 12,
                          ),
                          child: Text(
                            month.format(date),
                            style: AppTypography.display(index == 0 ? 34 : 26),
                          ),
                        ),
                      _Trip(receipt),
                      const Divider(height: 1),
                    ],
                  );
                },
              ),
      ),
    );
  }
}

class _Trip extends StatelessWidget {
  const _Trip(this.receipt);
  final Receipt receipt;
  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final date = receipt.purchaseDate;
    final total = receipt.total;
    final groceries = receipt.items
        .where((i) => i.isFood && i.included)
        .toList();
    return InkWell(
      onTap: () => context.push(Routes.receiptDetails(receipt.id)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Row(
          children: [
            SizedBox(
              width: 56,
              child: Column(
                children: [
                  Text(
                    DateFormat.E(
                      context.strings.localeName,
                    ).format(date).toUpperCase(),
                    style: AppTypography.caption,
                  ),
                  Text(
                    '${date.day}',
                    style: AppTypography.display(34, color: AppColors.clay),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(receipt.merchant, style: text.titleMedium),
                  if (total != null) ...[
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          context.strings
                              .receiptMoney(receipt.currency)
                              .format(total),
                          style: text.titleSmall?.copyWith(
                            color: AppColors.primary,
                          ),
                        ),
                        Text(
                          receipt.hasPartialTotal
                              ? context.strings.partialSubtotal
                              : context.strings.itemsSubtotal,
                          style: text.labelMedium,
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 3),
                  Text(
                    context.strings.itemsAdded(groceries.length),
                    style: text.labelMedium,
                  ),
                  if (groceries.isNotEmpty)
                    Text(
                      groceries
                          .take(4)
                          .map(
                            (i) =>
                                context.strings.productName(i.normalizedName),
                          )
                          .join(
                            context.strings.localeName == 'ar' ? '، ' : ', ',
                          ),
                      style: text.bodyMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            const Icon(Icons.arrow_forward_ios_rounded, size: 16),
          ],
        ),
      ),
    );
  }
}
