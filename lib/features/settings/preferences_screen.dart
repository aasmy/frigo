import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/user_preferences.dart';
import '../../core/repositories/preferences_repository.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../shared/widgets/kitchen_choices.dart';

class PreferencesScreen extends ConsumerWidget {
  const PreferencesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(preferencesProvider);
    final notifier = ref.read(preferencesProvider.notifier);
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('FOOD PREFERENCES', style: AppTypography.caption),
      ),
      body: SafeArea(
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('Your recipes', style: AppTypography.display(38)),
                ),
                Image.asset(
                  'assets/categories/produce.webp',
                  width: 68,
                  height: 68,
                  excludeFromSemantics: true,
                  cacheWidth: (68 * MediaQuery.devicePixelRatioOf(context))
                      .ceil(),
                ),
              ],
            ),
            Text(
              'Suggestions update as you make changes.',
              style: text.bodyMedium,
            ),
            const SizedBox(height: 26),
            KitchenChoices(
              title: 'Diet',
              options: DietPreference.values,
              selection: prefs.diet,
              label: (d) => d.label,
              select: (d) => notifier.update((p) => p.copyWith(diet: d)),
            ),
            const SizedBox(height: 24),
            KitchenChoices(
              title: 'Cooking time limit',
              options: MaxCookingTime.values,
              selection: prefs.maxCookingTime,
              label: (t) => t.minutes == null ? 'Any' : '${t.minutes} min',
              select: (t) =>
                  notifier.update((p) => p.copyWith(maxCookingTime: t)),
            ),
            const SizedBox(height: 24),
            _ExcludedEditor(
              values: prefs.excludedIngredients,
              onChanged: (list) =>
                  notifier.update((p) => p.copyWith(excludedIngredients: list)),
            ),
          ],
        ),
      ),
    );
  }
}

class _ExcludedEditor extends StatefulWidget {
  const _ExcludedEditor({required this.values, required this.onChanged});
  final List<String> values;
  final ValueChanged<List<String>> onChanged;

  @override
  State<_ExcludedEditor> createState() => _ExcludedEditorState();
}

class _ExcludedEditorState extends State<_ExcludedEditor> {
  final _controller = TextEditingController();
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _add() {
    final next = UserPreferences.exclusions([
      ...widget.values,
      _controller.text,
    ]);
    if (next.length > widget.values.length) {
      widget.onChanged(next);
    } else if (_controller.text.trim().isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No new ingredients to add.')),
      );
    }
    _controller.clear();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.useSoonSoft,
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(8),
          topRight: Radius.circular(24),
          bottomLeft: Radius.circular(24),
          bottomRight: Radius.circular(24),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(16, 17, 16, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Ingredients to avoid', style: AppTypography.display(24)),
          const SizedBox(height: 6),
          Text('Separate names with commas.', style: text.bodyMedium),
          const SizedBox(height: 14),
          TextField(
            controller: _controller,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _add(),
            decoration: InputDecoration(
              hintText: 'e.g. olives, mushrooms',
              fillColor: AppColors.surface,
              suffixIcon: IconButton(
                onPressed: _add,
                tooltip: 'Add ingredients',
                icon: const Icon(
                  CupertinoIcons.plus_circle_fill,
                  color: AppColors.primary,
                  size: 27,
                ),
              ),
            ),
          ),
          for (final value in widget.values)
            Row(
              children: [
                Expanded(child: Text(value, style: text.titleSmall)),
                IconButton(
                  onPressed: () => widget.onChanged(
                    widget.values.where((e) => e != value).toList(),
                  ),
                  icon: const Icon(CupertinoIcons.xmark, size: 16),
                  tooltip: 'Remove $value',
                ),
              ],
            ),
          const SizedBox(height: 10),
          Text(
            'Frigo filters by name. Check each recipe for allergens.',
            style: text.bodySmall?.copyWith(color: AppColors.useSoon),
          ),
        ],
      ),
    );
  }
}
