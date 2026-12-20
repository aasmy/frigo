import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/models/receipt_item.dart';
import '../../core/theme/app_colors.dart';
import '../../l10n/strings.dart';
import 'food_image.dart';

class ReceiptItemRow extends StatelessWidget {
  const ReceiptItemRow({
    super.key,
    required this.item,
    required this.onEdit,
    required this.onChanged,
    this.price,
    this.existing,
  });
  final ReceiptItem item;
  final String? price;
  final VoidCallback onEdit;
  final ValueChanged<ReceiptItem> onChanged;
  final String? existing;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final selected = item.isFood && item.included;
    final check = item.isFood && item.isLowConfidence;
    final owned = existing;
    final amount = price;
    final stackPrice =
        MediaQuery.sizeOf(context).width < 360 ||
        MediaQuery.textScalerOf(context).scale(14) > 17 ||
        (amount?.length ?? 0) > 10;
    final total = amount == null
        ? null
        : Text(
            amount,
            style: text.bodyMedium?.copyWith(
              color: selected ? AppColors.ink : AppColors.textSecondary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          );
    return Material(
      color: check && selected ? AppColors.useSoonSoft : AppColors.background,
      child: Row(
        children: [
          const SizedBox(width: 6),
          if (item.isFood)
            Checkbox(
              value: selected,
              semanticLabel: context.strings.includeFood(item.normalizedName),
              shape: const CircleBorder(),
              activeColor: AppColors.primary,
              onChanged: (v) => onChanged(item.copyWith(included: v)),
            )
          else
            const SizedBox(
              width: 48,
              child: Icon(
                CupertinoIcons.minus_circle,
                color: AppColors.textSecondary,
              ),
            ),
          Expanded(
            child: InkWell(
              onTap: onEdit,
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(0, 12, 18, 12),
                child: Row(
                  children: [
                    if (item.isFood) ...[
                      FoodImage(
                        localOnly: true,
                        name: item.normalizedName,
                        category: item.category,
                        size: 45,
                        framed: false,
                      ),
                      const SizedBox(width: 11),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            context.strings.productName(item.normalizedName),
                            style: text.titleSmall?.copyWith(
                              color: selected
                                  ? AppColors.ink
                                  : AppColors.textSecondary,
                              decoration: item.isFood && !selected
                                  ? TextDecoration.lineThrough
                                  : null,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            item.isFood
                                ? '${item.quantityKnown ? context.strings.quantityLabel(item.quantity, item.unit) : context.strings.unknownAmount}  ·  ${context.strings.storage(item.effectiveStorage)}'
                                : context.strings.notFood,
                            style: text.labelMedium,
                          ),
                          if (stackPrice && total != null) ...[
                            const SizedBox(height: 3),
                            total,
                          ],
                          if (selected && item.packageDate != null) ...[
                            const SizedBox(height: 3),
                            Text(
                              '${context.strings.packageDate} · ${context.strings.dateLabel(item.packageDate!)}',
                              style: text.labelMedium?.copyWith(
                                color: AppColors.primary,
                              ),
                            ),
                          ],
                          if (selected && check) ...[
                            const SizedBox(height: 3),
                            Text(
                              context.strings.checkRaw(item.rawName),
                              style: text.labelMedium?.copyWith(
                                color: AppColors.useSoon,
                              ),
                            ),
                          ],
                          if (selected && owned != null) ...[
                            const SizedBox(height: 3),
                            Text(
                              context.strings.alreadyHave(owned),
                              style: text.labelMedium?.copyWith(
                                color: AppColors.primary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (!stackPrice && total != null) ...[
                      const SizedBox(width: 8),
                      total,
                    ],
                    const SizedBox(width: 8),
                    const Icon(
                      CupertinoIcons.pencil,
                      size: 19,
                      color: AppColors.textTertiary,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
