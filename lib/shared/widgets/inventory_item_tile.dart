import 'package:flutter/material.dart';

import '../../core/models/enums.dart';
import '../../core/models/inventory_item.dart';
import '../../core/theme/app_colors.dart';
import '../../l10n/strings.dart';
import 'food_image.dart';

class InventoryItemTile extends StatelessWidget {
  const InventoryItemTile({
    super.key,
    required this.item,
    this.onTap,
    this.showLocation = false,
  });
  final InventoryItem item;
  final VoidCallback? onTap;
  final bool showLocation;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final status = item.status;
    final urgent =
        status == FreshnessStatus.useSoon || status == FreshnessStatus.expired;
    final quantity = context.strings.quantityLabel(item.quantity, item.unit);
    final label = status == FreshnessStatus.expired
        ? context.strings.pastEstimate
        : context.strings.remaining(item);
    return Material(
      color: urgent
          ? status.softColor.withValues(alpha: .56)
          : AppColors.background,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 20, 10),
          child: Row(
            children: [
              FoodImage(
                name: item.displayName,
                category: item.category,
                imageUrl: item.imageUrl,
                photoPath: item.photoPath,
                size: 52,
                framed: false,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.strings.productName(item.displayName),
                      style: text.titleMedium,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      showLocation
                          ? '$quantity · ${context.strings.storage(item.storageLocation)}'
                          : quantity,
                      style: text.labelMedium,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width * .28,
                ),
                child: Text(
                  label,
                  style: text.labelMedium?.copyWith(
                    color: status.color,
                    fontWeight: FontWeight.w700,
                  ),
                  textAlign: TextAlign.end,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
