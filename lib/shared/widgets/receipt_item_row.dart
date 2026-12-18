import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/models/receipt_item.dart';
import '../../core/theme/app_colors.dart';
import 'food_image.dart';

class ReceiptItemRow extends StatelessWidget {
  const ReceiptItemRow({
    super.key,
    required this.item,
    required this.onEdit,
    required this.onChanged,
    this.existing,
  });
  final ReceiptItem item;
  final VoidCallback onEdit;
  final ValueChanged<ReceiptItem> onChanged;
  final String? existing;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final selected = item.isFood && item.included;
    final check = item.isFood && item.isLowConfidence;
    final caption = check
        ? 'Check “${item.rawName}”'
        : existing == null
        ? null
        : 'Already have $existing';
    return Material(
      color: check && selected ? AppColors.useSoonSoft : AppColors.background,
      child: Row(
        children: [
          const SizedBox(width: 6),
          if (item.isFood)
            Checkbox(
              value: selected,
              semanticLabel: 'Include ${item.normalizedName}',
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
                padding: const EdgeInsets.fromLTRB(0, 12, 18, 12),
                child: Row(
                  children: [
                    if (item.isFood) ...[
                      FoodImage(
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
                            item.normalizedName,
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
                                ? '${item.quantityLabel}  ·  ${item.effectiveStorage.label}'
                                : 'Not food',
                            style: text.labelMedium,
                          ),
                          if (selected && caption != null) ...[
                            const SizedBox(height: 3),
                            Text(
                              caption,
                              style: text.labelMedium?.copyWith(
                                color: check
                                    ? AppColors.useSoon
                                    : AppColors.primary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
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
