import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/models/recipe.dart';
import '../../core/theme/app_colors.dart';

class IngredientStatusRow extends StatelessWidget {
  const IngredientStatusRow({super.key, required this.ingredient, this.add});
  final RecipeIngredient ingredient;
  final VoidCallback? add;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final name = ingredient.name;
    final measure = ingredient.quantityLabel?.trim() ?? '';
    final available = ingredient.available;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          if (available) ...[
            const Icon(
              CupertinoIcons.checkmark_alt,
              color: AppColors.primary,
              size: 19,
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(name, style: text.bodyLarge),
            ),
          ),
          if (measure.isNotEmpty)
            Flexible(
              child: Padding(
                padding: const EdgeInsets.only(left: 10),
                child: Text(
                  measure,
                  textAlign: TextAlign.end,
                  style: text.labelMedium,
                ),
              ),
            ),
          if (ingredient.useSoon && available)
            Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Text(
                'Use soon',
                style: text.labelMedium?.copyWith(
                  color: AppColors.useSoon,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          if (!available)
            IconButton(
              tooltip: add == null
                  ? '$name is on your list'
                  : 'Add $name to shopping list',
              onPressed: add,
              disabledColor: AppColors.primary,
              icon: Icon(
                add == null
                    ? CupertinoIcons.checkmark_circle_fill
                    : CupertinoIcons.plus_circle,
                size: 24,
              ),
            ),
        ],
      ),
    );
  }
}
