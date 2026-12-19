import 'package:flutter/material.dart';

import '../../core/models/inventory_item.dart';
import '../../core/theme/app_typography.dart';
import '../../l10n/strings.dart';
import '../../shared/motion/motion.dart';
import 'item_draft.dart';

extension PortionSteps on InventoryItem {
  bool get _wholePieces =>
      unit == 'piece' &&
      quantity >= 2 &&
      quantity <= 100 &&
      quantity == quantity.roundToDouble();

  int get portionDivisions => _wholePieces ? quantity.round() : 20;

  double get halfPortion =>
      _wholePieces ? (quantity / 2).ceilToDouble() : quantity / 2;
}

class RemainingAmountButton extends StatelessWidget {
  const RemainingAmountButton({
    super.key,
    required this.item,
    required this.value,
    required this.onChanged,
    this.prominent = false,
  });

  final InventoryItem item;
  final double value;
  final ValueChanged<double> onChanged;
  final bool prominent;

  Future<void> _edit(BuildContext context) async {
    final strings = context.strings;
    final form = GlobalKey<FormState>();
    double? amount;
    final result = await showDialog<double>(
      context: context,
      animationStyle: reduceMotion(context) ? AnimationStyle.noAnimation : null,
      builder: (context) {
        void submit() {
          if (form.currentState!.validate()) Navigator.pop(context, amount);
        }

        return AlertDialog(
          scrollable: true,
          title: Text(strings.howMuchLeft),
          content: Form(
            key: form,
            child: TextFormField(
              initialValue: strings.amountLabel(value),
              autofocus: true,
              selectAllOnFocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                labelText: strings.productName(item.displayName),
                suffixText: strings.unitName(item.unit),
                errorMaxLines: 3,
              ),
              validator: (input) {
                amount = ItemDraft.remaining(input ?? '', item.quantity);
                return amount == null
                    ? strings.remainingRange(
                        strings.quantityLabel(item.quantity, item.unit),
                      )
                    : null;
              },
              onFieldSubmitted: (_) => submit(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(strings.cancel),
            ),
            FilledButton(onPressed: submit, child: Text(strings.done)),
          ],
        );
      },
    );
    if (context.mounted && result != null) onChanged(result);
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final amount = strings
        .quantityLabel(value, item.unit)
        .replaceFirst(' ', '\u00a0');
    return TextButton.icon(
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 4),
      ),
      onPressed: () => _edit(context),
      icon: const Icon(Icons.edit_outlined, size: 17),
      label: Text(
        prominent
            ? amount
            : value == 0
            ? strings.finishedFood
            : strings.quantityLeft(amount),
        textAlign: TextAlign.start,
        style: prominent ? AppTypography.display(36) : null,
      ),
    );
  }
}
