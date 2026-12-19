import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show Bidi;

import '../../core/models/shopping_list_item.dart';
import '../../core/repositories/shopping_repository.dart';
import '../../l10n/strings.dart';
import '../../shared/motion/motion.dart';

Future<void> showShoppingEditor(
  BuildContext context,
  ShoppingListItem item,
  String? initialMeasure,
) {
  final strings = context.strings;
  final align = Directionality.of(context) == TextDirection.rtl
      ? TextAlign.right
      : TextAlign.left;
  TextDirection? direction(String input) {
    if (Bidi.startsWithLtr(input)) return TextDirection.ltr;
    if (Bidi.startsWithRtl(input)) return TextDirection.rtl;
    return null;
  }

  final list = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(shoppingListProvider.notifier);
  var name = item.name;
  var measure = initialMeasure ?? '';
  String? error;

  return showDialog<void>(
    context: context,
    animationStyle: reduceMotion(context) ? AnimationStyle.noAnimation : null,
    builder: (context) => StatefulBuilder(
      builder: (context, update) {
        void submit() {
          if (name.trim().isEmpty) {
            update(() => error = strings.enterName);
            return;
          }
          final saved = list.editNeed(
            item.id,
            name,
            measure: measure.trim() == (initialMeasure ?? '') ? null : measure,
          );
          if (saved) {
            Navigator.pop(context);
          } else {
            update(
              () => error = strings.alreadyOnList(
                strings.productName(name.trim()),
              ),
            );
          }
        }

        return AlertDialog(
          scrollable: true,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 16,
          ),
          title: Text(strings.editItem),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                initialValue: name,
                textDirection: direction(name),
                textAlign: align,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: strings.foodName,
                  errorText: error,
                  errorMaxLines: 3,
                ),
                onChanged: (value) => update(() {
                  name = value;
                  error = null;
                }),
              ),
              const SizedBox(height: 16),
              TextFormField(
                initialValue: measure,
                textDirection: direction(measure),
                textAlign: align,
                decoration: InputDecoration(labelText: strings.quantity),
                textInputAction: TextInputAction.done,
                onChanged: (value) => update(() => measure = value),
                onFieldSubmitted: (_) => submit(),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(strings.cancel),
            ),
            FilledButton(onPressed: submit, child: Text(strings.save)),
          ],
        );
      },
    ),
  );
}
