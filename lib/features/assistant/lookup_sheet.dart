import 'package:flutter/material.dart';

import '../../core/theme/app_typography.dart';
import '../../l10n/strings.dart';
import '../../shared/widgets/kitchen_search_bar.dart';

class LookupSheet extends StatelessWidget {
  const LookupSheet({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: FractionallySizedBox(
      heightFactor: .88,
      child: SafeArea(top: false, child: child),
    ),
  );
}

class LookupHeading extends StatelessWidget {
  const LookupHeading(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: Text(title, style: AppTypography.display(30))),
      IconButton(
        tooltip: context.strings.close,
        onPressed: () => Navigator.pop(context),
        icon: const Icon(Icons.close),
      ),
    ],
  );
}

class LookupList extends StatelessWidget {
  const LookupList({
    required this.title,
    required this.query,
    required this.onChanged,
    required this.count,
    required this.itemBuilder,
    this.hint,
    this.empty,
    super.key,
  });

  final String title;
  final TextEditingController query;
  final ValueChanged<String> onChanged;
  final String? hint;
  final int count;
  final IndexedWidgetBuilder itemBuilder;
  final Widget? empty;

  @override
  Widget build(BuildContext context) => CustomScrollView(
    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
    slivers: [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(22, 0, 22, 8),
        sliver: SliverList.list(
          children: [
            LookupHeading(title),
            const SizedBox(height: 18),
            KitchenSearchBar(
              controller: query,
              hintText: hint,
              onChanged: onChanged,
            ),
            const SizedBox(height: 12),
            if (count == 0) empty ?? Text(context.strings.noMatches),
          ],
        ),
      ),
      SliverList.builder(itemCount: count, itemBuilder: itemBuilder),
    ],
  );
}
