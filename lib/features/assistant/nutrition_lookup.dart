import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/services/nutrition.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../l10n/strings.dart';
import 'portion_table.dart';

/// Selection and measurements stay on this sheet. No chat, inventory edits or
/// network requests are involved in looking up a portion.
class NutritionLookup extends ConsumerStatefulWidget {
  const NutritionLookup({super.key});

  @override
  ConsumerState<NutritionLookup> createState() => _NutritionLookupState();
}

class _NutritionLookupState extends ConsumerState<NutritionLookup> {
  final _query = TextEditingController();
  final _weight = TextEditingController();
  String? _food;
  bool _submitted = false;

  @override
  void dispose() {
    _query.dispose();
    _weight.dispose();
    super.dispose();
  }

  void _select(String? name) {
    FocusScope.of(context).unfocus();
    _weight.clear();
    setState(() {
      _submitted = false;
      _food = name;
    });
  }

  void _calculate() {
    FocusScope.of(context).unfocus();
    setState(() => _submitted = true);
  }

  String _title(String name) {
    if (name == 'apple' || name == 'apples') {
      return context.strings.appleWithSkin;
    }
    return name[0].toUpperCase() + name.substring(1);
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final reference = ref.watch(nutritionProvider);
    final food = _food;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: FractionallySizedBox(
        heightFactor: .88,
        child: SafeArea(
          top: false,
          child: reference.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, _) => Center(
              child: TextButton(
                onPressed: () => ref.invalidate(nutritionProvider),
                child: Text(strings.retry),
              ),
            ),
            data: (data) => food == null ? _choose(data) : _weigh(data, food),
          ),
        ),
      ),
    );
  }

  Widget _heading(String title) => Row(
    children: [
      Expanded(child: Text(title, style: AppTypography.display(30))),
      IconButton(
        tooltip: context.strings.close,
        onPressed: () => Navigator.pop(context),
        icon: const Icon(Icons.close),
      ),
    ],
  );

  Widget _choose(Nutrition data) {
    final strings = context.strings;
    final foods = data.rawFoods(_query.text.trim()).toList();
    return CustomScrollView(
      key: const ValueKey('lookup'),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 8),
          sliver: SliverList.list(
            children: [
              _heading(strings.checkNutrition),
              const SizedBox(height: 18),
              TextField(
                controller: _query,
                textInputAction: TextInputAction.search,
                autocorrect: false,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: strings.searchRawFoods,
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _query.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: MaterialLocalizations.of(
                            context,
                          ).deleteButtonTooltip,
                          icon: const Icon(Icons.clear),
                          onPressed: () => setState(_query.clear),
                        ),
                ),
              ),
              const SizedBox(height: 12),
              if (foods.isEmpty) Text(strings.noMatches),
            ],
          ),
        ),
        SliverList.builder(
          itemCount: foods.length,
          itemBuilder: (_, index) {
            final name = foods[index];
            return ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 22),
              title: Text(_title(name)),
              trailing: const Icon(Icons.chevron_right, color: AppColors.clay),
              onTap: () => _select(name),
            );
          },
        ),
      ],
    );
  }

  Widget _weigh(Nutrition data, String name) {
    final strings = context.strings;
    final raw = _weight.text.trim();
    final grams = RegExp(r'^[0-9]{1,4}$').hasMatch(raw)
        ? int.tryParse(raw)
        : null;
    final table = _submitted
        ? PortionTable.measure(data, name, grams, strings)
        : null;
    final text = Theme.of(context).textTheme;
    return ListView(
      key: const ValueKey('weigh'),
      padding: const EdgeInsets.fromLTRB(22, 0, 22, 24),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        _heading(_title(name)),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () => _select(null),
            icon: const Icon(Icons.arrow_back, size: 18),
            label: Text(strings.chooseAnotherFood),
          ),
        ),
        const SizedBox(height: 8),
        Text(strings.weighRawFood),
        const SizedBox(height: 18),
        TextField(
          controller: _weight,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _calculate(),
          onChanged: (_) {
            if (_submitted) setState(() => _submitted = false);
          },
          decoration: InputDecoration(
            labelText: strings.edibleWeightHint,
            errorMaxLines: 3,
            errorText: _submitted && table == null ? strings.gramsRange : null,
          ),
        ),
        const SizedBox(height: 16),
        if (table == null)
          FilledButton(
            onPressed: _calculate,
            child: Text(strings.showNutrition),
          )
        else ...[
          Semantics(
            liveRegion: true,
            child: Text('${table.basis} · $grams g', style: text.titleMedium),
          ),
          const SizedBox(height: 8),
          Table(
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            border: const TableBorder(
              horizontalInside: BorderSide(color: AppColors.divider),
            ),
            children: [
              for (final row in table.rows.values)
                TableRow(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Text(row.label),
                    ),
                    Text(
                      '≈ ${row.value}',
                      textAlign: TextAlign.end,
                      style: text.titleMedium,
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text('USDA · FDC ${table.id}', style: text.bodySmall),
        ],
      ],
    );
  }
}
