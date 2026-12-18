import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../core/models/enums.dart';
import '../../core/models/inventory_item.dart';
import '../../core/models/receipt_item.dart';
import '../../core/repositories/inventory_repository.dart';
import '../../core/repositories/barcode_repository.dart';
import '../../core/services/barcode_reader.dart';
import '../../core/routing/route_names.dart';
import '../../core/services/images/image_resolver.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/formatting.dart';
import '../../shared/motion/motion.dart';
import '../../shared/widgets/food_image.dart';
import '../../shared/widgets/unit_field.dart';
import 'item_draft.dart';

Future<void> showEditItemSheet(
  BuildContext context,
  WidgetRef ref,
  InventoryItem item,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  sheetAnimationStyle: reduceMotion(context)
      ? AnimationStyle.noAnimation
      : null,
  builder: (context) => SafeArea(
    top: false,
    child: Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ItemEditor(item: item),
    ),
  ),
);

class ItemEditor extends ConsumerStatefulWidget {
  const ItemEditor({super.key, this.item}) : line = null;

  ItemEditor.review(ReceiptItem row, DateTime bought, {super.key})
    : line = row,
      item = InventoryItem(
        id: row.id,
        name: row.normalizedName,
        category: row.category,
        quantity: row.quantity,
        unit: row.unit,
        storageLocation: row.effectiveStorage,
        purchaseDate: bought,
        imageUrl: ImageResolver.instance.quick(row.normalizedName),
      );
  final ReceiptItem? line;
  final InventoryItem? item;
  @override
  ConsumerState<ItemEditor> createState() => _ItemEditorState();
}

class _ItemEditorState extends ConsumerState<ItemEditor> {
  late final draft = ItemDraft(widget.item);
  final _form = GlobalKey<FormState>();
  late final _amount = TextEditingController(
    text: Fmt.quantity(widget.item?.quantity ?? 1, ''),
  );
  late bool _isFood = widget.line?.isFood ?? true;
  bool get editing => widget.item != null;

  late final _name = TextEditingController(text: draft.name);
  String? _barcode;
  String? _problem;
  bool _scanning = false;

  Future<void> _scan(BarcodeReader read) async {
    if (_scanning) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _scanning = true;
      _problem = null;
    });
    try {
      final code = await read();
      if (!mounted || code == null) return;
      final name = ref.read(barcodeNamesProvider)[code];
      _barcode = code;
      if (name != null && _name.text.trim().isEmpty) {
        _name.text = name;
        draft.rename(name);
      }
    } on BarcodeProblem catch (problem) {
      _problem = problem == BarcodeProblem.multiple
          ? 'Several barcodes found. Photograph just one.'
          : 'No product code found. Fit the entire barcode in the photo or enter the name below.';
    } catch (_) {
      _problem =
          'Couldn’t read the barcode. Check camera access or enter the name below.';
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  Widget _barcodeAction(BarcodeReader read) {
    final code = _barcode;
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (code == null)
            OutlinedButton.icon(
              icon: const Icon(CupertinoIcons.barcode_viewfinder),
              label: Text(_scanning ? 'Reading barcode…' : 'Scan a barcode'),
              onPressed: _scanning ? null : () => _scan(read),
            )
          else
            Row(
              children: [
                const Icon(CupertinoIcons.barcode, color: AppColors.primary),
                const SizedBox(width: 10),
                Expanded(child: Text(code, style: text.titleMedium)),
                IconButton(
                  icon: const Icon(CupertinoIcons.xmark_circle),
                  tooltip: 'Detach barcode',
                  onPressed: () => setState(() => _barcode = null),
                ),
              ],
            ),
          if (_problem != null)
            Semantics(
              liveRegion: true,
              child: Text(
                _problem!,
                style: text.bodySmall?.copyWith(color: AppColors.expired),
              ),
            )
          else if (code != null)
            Semantics(
              liveRegion: true,
              child: Text(
                ref.watch(barcodeNamesProvider).containsKey(code)
                    ? 'Check the name. Saving updates this barcode on your device.'
                    : 'Name it once and Frigo will remember it on this device.',
                style: text.bodySmall,
              ),
            ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    super.dispose();
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    final inventory = ref.read(inventoryProvider.notifier);
    final row = widget.line;
    final previous = row != null
        ? widget.item
        : editing
        ? inventory.byId(widget.item!.id)
        : null;
    final quantity =
        previous != null && _amount.text == Fmt.quantity(previous.quantity, '')
        ? previous.quantity
        : ItemDraft.amount(_amount.text)!;
    final now = DateTime.now();
    final url = draft.sameFood
        ? previous?.imageUrl
        : ImageResolver.instance.quick(draft.name);
    final status = draft.storage == StorageLocation.freezer
        ? FreshnessStatus.frozen
        : null;
    final unit = draft.unit.trim().isEmpty ? 'piece' : draft.unit.trim();
    if (row != null) {
      Navigator.pop(
        context,
        row.copyWith(
          normalizedName: draft.name,
          quantity: quantity,
          unit: unit,
          category: draft.category,
          storageLocation: draft.storage,
          isFood: _isFood,
          included: _isFood && (!row.isFood || row.included),
          confidence: 1,
        ),
      );
      return;
    }
    if (previous != null) {
      inventory.updateItem(
        previous.copyWith(
          name: draft.sameFood ? previous.name : draft.name,
          normalizedName: draft.name,
          category: draft.category,
          quantity: quantity,
          unit: unit,
          storageLocation: draft.storage,
          imageUrl: url,
          manualStatus: status,
          estimatedExpirationDate: draft.estimate(now),
        ),
      );
    } else if (!editing) {
      inventory.addItem(
        InventoryItem(
          id: const Uuid().v4(),
          name: draft.name,
          category: draft.category,
          quantity: quantity,
          unit: unit,
          storageLocation: draft.storage,
          purchaseDate: now,
          imageUrl: url,
          manualStatus: status,
          estimatedExpirationDate: draft.estimate(now),
        ),
      );
      final code = _barcode;
      if (code != null) {
        ref.read(barcodeNamesProvider.notifier).remember(code, draft.name);
      }
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text('Added ${draft.name} to your kitchen')),
        );
    }
    if (editing) {
      Navigator.pop(context);
    } else if (context.canPop()) {
      context.pop();
    } else {
      context.go(Routes.kitchen);
    }
  }

  Future<void> _pickCategory() async {
    FocusScope.of(context).unfocus();
    final selection = await showModalBottomSheet<FoodCategory>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      sheetAnimationStyle: reduceMotion(context)
          ? AnimationStyle.noAnimation
          : null,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          children: [
            Text('Category', style: AppTypography.display(30)),
            const SizedBox(height: 10),
            for (final category in FoodCategory.values)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: FoodImage(
                  name: '',
                  category: category,
                  framed: false,
                  size: 40,
                ),
                title: Text(category.label),
                selected: category == draft.category,
                trailing: category == draft.category
                    ? const Icon(CupertinoIcons.checkmark_alt)
                    : null,
                onTap: () => Navigator.pop(context, category),
              ),
          ],
        ),
      ),
    );
    if (mounted && selection != null) {
      setState(() => draft.chosenCategory = selection);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final reader = editing ? null : ref.watch(barcodeReaderProvider);
    final date = draft.estimate(DateTime.now());
    final wide =
        MediaQuery.sizeOf(context).width >= 370 &&
        MediaQuery.textScalerOf(context).scale(14) <= 15;
    final qty = TextFormField(
      controller: _amount,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: const InputDecoration(
        labelText: 'Quantity',
        errorMaxLines: 2,
      ),
      autovalidateMode: AutovalidateMode.onUserInteraction,
      validator: (s) =>
          ItemDraft.amount(s ?? '') == null ? 'Enter more than 0' : null,
      onTapOutside: (_) => FocusScope.of(context).unfocus(),
    );
    final unit = UnitField(
      value: draft.unit,
      onChanged: (v) => setState(() => draft.chosenUnit = v),
    );
    return Column(
      mainAxisSize: editing ? MainAxisSize.min : MainAxisSize.max,
      children: [
        Flexible(
          fit: editing ? FlexFit.loose : FlexFit.tight,
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    decoration: BoxDecoration(
                      color: editing ? null : AppColors.primarySoft,
                      borderRadius: const BorderRadius.only(
                        bottomRight: Radius.circular(56),
                      ),
                    ),
                    padding: EdgeInsets.fromLTRB(20, 0, 20, editing ? 2 : 16),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.line?.rawName ?? 'MY KITCHEN',
                                style: AppTypography.caption,
                              ),
                              const SizedBox(height: 7),
                              Text(
                                editing ? 'Edit item' : 'Add food',
                                style: AppTypography.display(editing ? 32 : 39),
                              ),
                            ],
                          ),
                        ),
                        FoodImage(
                          name: '',
                          category: draft.category,
                          imageUrl: draft.sameFood
                              ? widget.item?.imageUrl
                              : ImageResolver.instance.quick(draft.name),
                          photoPath: draft.sameFood
                              ? widget.item?.photoPath
                              : null,
                          framed: false,
                          size: editing ? 72 : 104,
                          radius: 28,
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 24, 20, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (reader != null) _barcodeAction(reader),
                        TextFormField(
                          controller: _name,
                          textCapitalization: TextCapitalization.sentences,
                          textInputAction: TextInputAction.next,
                          onChanged: (v) => setState(() => draft.rename(v)),
                          validator: (s) => s == null || s.trim().isEmpty
                              ? 'Enter a food name'
                              : null,
                          decoration: const InputDecoration(
                            labelText: 'Food name',
                            hintText: 'e.g. Baby spinach',
                          ),
                          onTapOutside: (_) => FocusScope.of(context).unfocus(),
                        ),
                        const SizedBox(height: 18),
                        if (MediaQuery.textScalerOf(context).scale(14) >
                            18) ...[
                          qty,
                          const SizedBox(height: 16),
                          unit,
                        ] else
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: qty),
                              const SizedBox(width: 12),
                              Expanded(child: unit),
                            ],
                          ),
                        const SizedBox(height: 10),
                        InkWell(
                          onTap: _pickCategory,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Category',
                                    style: text.bodyMedium,
                                  ),
                                ),
                                Expanded(
                                  child: Text(
                                    draft.category.label,
                                    textAlign: TextAlign.end,
                                    style: text.titleMedium,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                const Icon(
                                  CupertinoIcons.chevron_down,
                                  size: 16,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const Divider(height: 1),
                        const SizedBox(height: 24),
                        const Text('STORED IN', style: AppTypography.caption),
                        const SizedBox(height: 10),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final columns = wide ? 4 : 2;
                            return Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final shelf in StorageLocation.values)
                                  SizedBox(
                                    width:
                                        (constraints.maxWidth -
                                            6 * (columns - 1)) /
                                        columns,
                                    child: _ShelfButton(
                                      shelf: shelf,
                                      selected: draft.storage == shelf,
                                      onTap: () => setState(
                                        () => draft.chosenStorage = shelf,
                                      ),
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: 20),
                        if (widget.line != null)
                          SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('This is food'),
                            subtitle: const Text(
                              'Only food goes into your kitchen.',
                            ),
                            value: _isFood,
                            onChanged: (value) =>
                                setState(() => _isFood = value),
                          )
                        else if (draft.name.isNotEmpty)
                          Text(
                            draft.storage == StorageLocation.freezer
                                ? 'Frozen items stay out of freshness reminders.'
                                : date == null
                                ? 'No freshness estimate yet.'
                                : 'Estimated freshness until ${Fmt.date(date)}',
                            style: text.bodyMedium,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _scanning ? null : _save,
              child: Text(editing ? 'Save changes' : 'Add to kitchen'),
            ),
          ),
        ),
      ],
    );
  }
}

class _ShelfButton extends StatelessWidget {
  const _ShelfButton({
    required this.shelf,
    required this.selected,
    required this.onTap,
  });
  final StorageLocation shelf;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final ink = selected ? AppColors.onPrimary : AppColors.textSecondary;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? AppColors.primary : AppColors.surfaceSunken,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              children: [
                Icon(shelf.icon, size: 22, color: ink),
                const SizedBox(height: 6),
                Text(
                  shelf.label,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: ink,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
