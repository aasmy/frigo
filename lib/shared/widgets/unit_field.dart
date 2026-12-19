import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../l10n/strings.dart';
import '../../core/theme/app_spacing.dart';

/// A unit picker: a dropdown of the common grocery units plus a "Custom…" entry
/// that reveals a free-text field. Value is always a plain [String].
class UnitField extends StatefulWidget {
  const UnitField({
    super.key,
    required this.value,
    required this.onChanged,
    this.label,
  });

  final String value;
  final ValueChanged<String> onChanged;
  final String? label;

  static const common = <String>[
    'piece',
    'g',
    'kg',
    'mL',
    'L',
    'oz',
    'lb',
    'dozen',
    'bunch',
    'bag',
    'box',
    'can',
    'jar',
    'bottle',
    'carton',
    'pack',
    'package',
    'loaf',
    'bulb',
    'head',
    'block',
    'tub',
    'stick',
    'clove',
    'slice',
    'cup',
  ];

  @override
  State<UnitField> createState() => _UnitFieldState();
}

class _UnitFieldState extends State<UnitField> {
  static const _customKey = '__custom__';
  late final TextEditingController _custom;
  late bool _isCustom;

  @override
  void initState() {
    super.initState();
    _isCustom =
        !UnitField.common.contains(widget.value) &&
        widget.value.trim().isNotEmpty;
    _custom = TextEditingController(text: _isCustom ? widget.value : '');
  }

  @override
  void didUpdateWidget(UnitField old) {
    super.didUpdateWidget(old);
    if (widget.value != old.value && widget.value != _custom.text) {
      _isCustom =
          !UnitField.common.contains(widget.value) &&
          widget.value.trim().isNotEmpty;
      _custom.text = _isCustom ? widget.value : '';
    }
  }

  @override
  void dispose() {
    _customFocus.dispose();
    _custom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dropdownValue = _isCustom
        ? _customKey
        : (UnitField.common.contains(widget.value) ? widget.value : _customKey);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButtonFormField<String>(
          initialValue: dropdownValue,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: widget.label ?? context.strings.unit,
          ),
          borderRadius: AppRadii.cardMd,
          items: [
            for (final u in UnitField.common)
              DropdownMenuItem(
                value: u,
                child: Text(context.strings.unitName(u)),
              ),
            DropdownMenuItem(
              value: _customKey,
              child: Text(
                context.strings.custom,
                style: const TextStyle(color: AppColors.primary),
              ),
            ),
          ],
          onChanged: (v) {
            if (v == null) return;
            if (v == _customKey) {
              setState(() => _isCustom = true);
              widget.onChanged(_custom.text.trim());
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _customFocus.requestFocus();
              });
            } else {
              setState(() => _isCustom = false);
              widget.onChanged(v);
            }
          },
        ),
        if (_isCustom) ...[
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: _custom,
            focusNode: _customFocus,
            textCapitalization: TextCapitalization.none,
            decoration: InputDecoration(
              labelText: context.strings.customUnit,
              hintText: context.strings.customHint,
            ),
            onChanged: (v) => widget.onChanged(v.trim()),
          ),
        ],
      ],
    );
  }

  final _customFocus = FocusNode();
}
