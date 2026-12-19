import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/models/recipe.dart';
import '../../core/theme/app_colors.dart';

import '../../l10n/strings.dart';

class IngredientStatusRow extends StatelessWidget {
  const IngredientStatusRow({
    super.key,
    required this.ingredient,
    required this.name,
    this.add,
  });
  final RecipeIngredient ingredient;
  final String name;
  final VoidCallback? add;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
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
              child: Text(
                context.strings.productName(name),
                style: text.bodyLarge,
              ),
            ),
          ),
          if (measure.isNotEmpty)
            Flexible(
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: 10),
                child: Text(
                  measure,
                  textAlign: TextAlign.end,
                  style: text.labelMedium,
                ),
              ),
            ),
          if (ingredient.useSoon && available)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 12),
              child: Text(
                context.strings.useSoon,
                style: text.labelMedium?.copyWith(
                  color: AppColors.useSoon,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          if (!available)
            IconButton(
              tooltip: add == null
                  ? context.strings.onList(name)
                  : context.strings.addIngredient(name),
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
