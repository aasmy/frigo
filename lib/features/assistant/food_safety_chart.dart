import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../shared/motion/motion.dart';
import 'assistant_controller.dart';
import 'english_storage.dart';

// Transcribed reference rows. These never come from reply text, a predicted
// food, a saved date, or a calculation. Show the whole chart so the reader
// can check the food and preparation category before using a value.
enum FoodSafetyChart {
  cooking(
    'Check safe temperatures',
    'Internal temperatures',
    'US guidance for cooking. Use a food thermometer. These are minimum '
        'temperatures inside the food. Check oven settings separately.',
    [
      ('Poultry, including ground poultry', '165°F / 74°C'),
      ('Stuffing and casseroles', '165°F / 74°C'),
      ('Ground beef, pork, veal or lamb', '160°F / 71°C'),
      (
        'Beef, pork, veal or lamb steaks, chops and roasts',
        '145°F / 63°C, then rest for 3 minutes',
      ),
      ('Whole fish and fish fillets', '145°F / 63°C'),
      ('Egg dishes such as quiche', '160°F / 71°C'),
      ('Reheated leftovers', '165°F / 74°C'),
    ],
    'Use the full chart for foods or preparations that aren’t listed.',
    'https://www.foodsafety.gov/food-safety-charts/safe-minimum-internal-temperatures',
  ),
  cold(
    'Check cold storage limits',
    'Cold storage',
    'US guidance for food kept continuously cold. Check with an appliance thermometer.',
    [
      ('Refrigerator', '40°F / 4°C or colder'),
      ('Freezer', '0°F / −18°C or colder'),
      ('Refrigerated cooked meat, poultry, soups and stews', '3–4 days'),
      ('Refrigerated raw chicken or turkey', '1–2 days'),
      ('Refrigerated raw ground meat or poultry', '1–2 days'),
      (
        'Refrigerated raw beef, pork, veal or lamb steaks, chops and roasts',
        '3–5 days',
      ),
      ('Refrigerated raw bacon', '1 week'),
    ],
    'These limits assume prompt refrigeration. If food was left out too '
        'long or its storage history is uncertain, discard it. For other '
        'foods, check the label and the full chart.',
    'https://www.foodsafety.gov/food-safety-charts/cold-food-storage-charts',
  );

  const FoodSafetyChart(
    this.action,
    this.title,
    this.intro,
    this.rows,
    this.note,
    this.source,
  );

  final String action;
  final String title;
  final String intro;
  final List<(String, String)> rows;
  final String note;
  final String source;

  static FoodSafetyChart? forMessage(ChatMessage message) {
    if (!message.local ||
        message.fromUser ||
        message.failed ||
        message.pending) {
      return null;
    }
    if (message.doneness) return cooking;
    return switch (message.storageConcern) {
      StorageConcern.fridgeSetting ||
      StorageConcern.leftovers ||
      StorageConcern.shelfLife => cold,
      _ => null,
    };
  }
}

class SafetyReferenceButton extends StatelessWidget {
  const SafetyReferenceButton(this.chart, {super.key});

  final FoodSafetyChart chart;

  @override
  Widget build(BuildContext context) => TextButton.icon(
    icon: const Icon(Icons.menu_book_outlined, size: 18),
    label: Text(chart.action),
    onPressed: () {
      FocusScope.of(context).unfocus();
      showModalBottomSheet<void>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        showDragHandle: true,
        backgroundColor: AppColors.background,
        sheetAnimationStyle: reduceMotion(context)
            ? AnimationStyle.noAnimation
            : null,
        builder: (_) => _ReferenceSheet(chart),
      );
    },
  );
}

class _ReferenceSheet extends StatelessWidget {
  const _ReferenceSheet(this.chart);

  final FoodSafetyChart chart;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 0, 22, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(chart.title, style: AppTypography.display(30)),
                  ),
                ),
                const CloseButton(),
              ],
            ),
            const SizedBox(height: 8),
            Text(chart.intro, style: text.bodyLarge),
            const SizedBox(height: 16),
            for (final (food, value) in chart.rows) ...[
              const Divider(height: 1),
              MergeSemantics(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(food, style: text.bodyMedium),
                      const SizedBox(height: 3),
                      Text(
                        value,
                        style: text.titleMedium?.copyWith(
                          color: AppColors.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const Divider(height: 1),
            const SizedBox(height: 16),
            Text(chart.note, style: text.bodyMedium),
            const SizedBox(height: 16),
            Text('Source · FoodSafety.gov', style: text.labelLarge),
            const SizedBox(height: 4),
            SelectableText(chart.source, style: text.bodySmall),
          ],
        ),
      ),
    );
  }
}
