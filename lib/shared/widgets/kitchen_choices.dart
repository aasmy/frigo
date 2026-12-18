import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

class KitchenChoices<T> extends StatelessWidget {
  const KitchenChoices({
    required this.title,
    required this.options,
    required this.selection,
    required this.label,
    required this.select,
    super.key,
  });
  final String title;
  final List<T> options;
  final T selection;
  final String Function(T) label;
  final ValueChanged<T> select;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: text.titleMedium),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final option in options)
              Semantics(
                selected: selection == option,
                child: OutlinedButton(
                  onPressed: () => select(option),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 48),
                    backgroundColor: selection == option
                        ? AppColors.primary
                        : AppColors.surface,
                    foregroundColor: selection == option
                        ? AppColors.onPrimary
                        : AppColors.ink,
                    side: BorderSide(
                      color: selection == option
                          ? AppColors.primary
                          : AppColors.dividerStrong,
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 13),
                    textStyle: text.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: Text(label(option)),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
