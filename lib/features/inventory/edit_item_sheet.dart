import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/models/enums.dart';
import '../../core/models/inventory_item.dart';
import '../../core/models/receipt_item.dart';
import '../../core/models/shopping_list_item.dart';
import '../../core/repositories/inventory_repository.dart';
import '../../core/repositories/barcode_repository.dart';
import '../../core/services/ai/label_classifier.dart';
import '../../core/services/barcode_reader.dart';
import '../../core/services/expiration/cooked_rice.dart';
import '../../core/services/images/image_resolver.dart';
import '../../core/services/recipes/ingredients.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../l10n/strings.dart';
import '../../shared/motion/motion.dart';
import '../../shared/widgets/food_image.dart';
import '../../shared/widgets/unit_field.dart';
import 'item_draft.dart';
import 'item_heading.dart';

Future<DateTime?> pickPackageDate(BuildContext context, [DateTime? date]) {
  FocusScope.of(context).unfocus();
  final initial = date ?? DateTime.now();
  return showDialog<DateTime>(
    context: context,
    animationStyle: reduceMotion(context) ? AnimationStyle.noAnimation : null,
    builder: (context) => DatePickerDialog(
      helpText: context.strings.packageDate,
      initialDate: initial,
      firstDate: DateTime(initial.year - 20),
      lastDate: DateTime(initial.year + 30),
    ),
  );
}

Future<void> showEditItemSheet(
  BuildContext context,
  WidgetRef ref,
  InventoryItem item,
) => showModalBottomSheet<void>(
  context: context,
  useRootNavigator: true,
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
  const ItemEditor({super.key, required InventoryItem this.item})
    : purchase = null,
      currency = null,
      reviewDate = null,
      line = null,
      onAdded = null;

  const ItemEditor.add({
    super.key,
    this.purchase,
    required ValueChanged<String> this.onAdded,
  }) : reviewDate = null,
       currency = null,
       line = null,
       item = null;

  ItemEditor.review(
    ReceiptItem? row,
    DateTime bought, {
    required String this.currency,
    super.key,
  }) : purchase = null,
       onAdded = null,
       reviewDate = bought,
       line = row,
       item = row == null
           ? null
           : InventoryItem(
               id: row.id,
               name: row.normalizedName,
               category: row.category,
               quantity: row.quantity,
               quantityKnown: row.quantityKnown,
               unit: row.unit,
               storageLocation: row.effectiveStorage,
               purchaseDate: bought,
               packageDate: row.packageDate,
               imageUrl: ImageResolver.instance.quick(row.normalizedName),
             );
  final ShoppingListItem? purchase;
  final ValueChanged<String>? onAdded;
  final DateTime? reviewDate;
  final String? currency;
  final ReceiptItem? line;
  final InventoryItem? item;
  @override
  ConsumerState<ItemEditor> createState() => _ItemEditorState();
}

class _ItemEditorState extends ConsumerState<ItemEditor> {
  late final draft = _initialDraft();

  ItemDraft _initialDraft() {
    final draft = ItemDraft(widget.item);
    final purchase = widget.purchase;
    if (purchase != null) {
      draft.rename(purchase.name);
      if (purchase.unit?.trim().isNotEmpty == true) {
        draft.chosenUnit = purchase.unit;
      }
    }
    return draft;
  }

  late DateTime? _packageDate = widget.item?.packageDate;
  final _form = GlobalKey<FormState>();
  bool get _unknown => widget.item?.quantityKnown == false;
  late final _initialAmount = _unknown
      ? ''
      : context.strings.amountLabel(
          widget.item?.quantity ?? widget.purchase?.quantity ?? 1,
        );
  late final _amount = TextEditingController(text: _initialAmount);
  late final _originalPrice = widget.line?.price == null
      ? ''
      : context.strings.amountLabel(widget.line!.price!);
  late final _priceDigits = context.strings
      .receiptMoney(widget.currency!)
      .maximumFractionDigits;
  late String _priceText = _originalPrice;
  double? get _linePrice => _priceText == _originalPrice
      ? widget.line?.price
      : ItemDraft.linePrice(_priceText, _priceDigits);
  late bool _isFood = widget.line?.isFood ?? true;
  bool get editing => widget.item != null;
  bool get inSheet => widget.onAdded == null;

  late final _name = TextEditingController(text: draft.name);
  String? _barcode;
  String Function(AppLocalizations)? _problem;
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
      _problem = (strings) => problem == BarcodeProblem.multiple
          ? strings.manyBarcodes
          : strings.missingBarcode;
    } catch (_) {
      _problem = (strings) => strings.barcodeError;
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
              label: Text(
                _scanning
                    ? context.strings.readingBarcode
                    : context.strings.scanBarcode,
              ),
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
                  tooltip: context.strings.detachBarcode,
                  onPressed: () => setState(() => _barcode = null),
                ),
              ],
            ),
          if (_problem != null)
            Semantics(
              liveRegion: true,
              child: Text(
                _problem!(context.strings),
                style: text.bodySmall?.copyWith(color: AppColors.expired),
              ),
            )
          else if (code != null)
            Semantics(
              liveRegion: true,
              child: Text(
                ref.watch(barcodeNamesProvider).containsKey(code)
                    ? context.strings.checkBarcodeName
                    : context.strings.rememberBarcode,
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

  DateTime? get _pastFreezerDate => _isFood
      ? draft.pastDateBeforeFreezing(DateTime.now(), _packageDate)
      : null;

  void _save() {
    if (_pastFreezerDate != null) {
      setState(() {});
      return;
    }
    if (!_form.currentState!.validate()) return;
    final inventory = ref.read(inventoryProvider.notifier);
    final row = widget.line;
    final previous = row != null
        ? widget.item
        : editing
        ? inventory.byId(widget.item!.id)
        : null;
    final quantityKnown = !_unknown || _amount.text.trim().isNotEmpty;
    final quantity =
        previous != null && (!quantityKnown || _amount.text == _initialAmount)
        ? previous.quantity
        : ItemDraft.amount(_amount.text)!;
    final now = DateTime.now();
    final url = draft.sameFood
        ? previous?.imageUrl
        : ImageResolver.instance.quick(draft.name);
    final status = draft.storage == StorageLocation.freezer
        ? FreshnessStatus.frozen
        : null;
    final unit = draft.unit.trim();
    if (widget.reviewDate != null && row == null) {
      Navigator.pop(
        context,
        ReceiptItem(
          id: const Uuid().v4(),
          rawName: draft.name,
          normalizedName: draft.name,
          quantity: quantity,
          unit: unit,
          category: draft.category,
          storageLocation: draft.storage,
          isFood: true,
          price: _linePrice,
          packageDate: _packageDate,
          confidence: 1,
        ),
      );
      return;
    }
    if (row != null) {
      Navigator.pop(
        context,
        row.copyWith(
          quantityKnown: quantityKnown,
          normalizedName: draft.name,
          quantity: quantity,
          unit: unit,
          category: draft.category,
          storageLocation: draft.storage,
          isFood: _isFood,
          price: _linePrice,
          packageDate: _isFood ? _packageDate : null,
          included: _isFood && (!row.isFood || row.included),
          confidence: 1,
        ),
      );
      return;
    }
    if (previous != null) {
      inventory.updateItem(
        previous.copyWith(
          quantityKnown: quantityKnown,
          name: draft.sameFood ? previous.name : draft.name,
          normalizedName: draft.name,
          category: draft.category,
          quantity: quantity,
          unit: unit,
          storageLocation: draft.storage,
          imageUrl: url,
          manualStatus: status,
          estimatedExpirationDate: draft.estimate(now),
          packageDate: _packageDate,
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
          packageDate: _packageDate,
        ),
      );
      final code = _barcode;
      if (code != null) {
        ref.read(barcodeNamesProvider.notifier).remember(code, draft.name);
      }
      widget.onAdded!(draft.name);
      return;
    }
    Navigator.pop(context);
  }

  Future<void> _pickDate(DateTime? estimate) async {
    final date = await pickPackageDate(context, _packageDate ?? estimate);
    if (mounted && date != null) setState(() => _packageDate = date);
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
            Text(context.strings.category, style: AppTypography.display(30)),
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
                title: Text(context.strings.foodCategory(category)),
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
    final hint =
        draft.name.isNotEmpty &&
            _isFood &&
            draft.chosenCategory == null &&
            (draft.category == FoodCategory.other ||
                (widget.line?.confidence ?? 1) < .6)
        ? ref
              .watch(categoryClassifierProvider)
              .valueOrNull
              ?.category(groceryLookupName(draft.name))
        : null;
    final reader = inSheet ? null : ref.watch(barcodeReaderProvider);
    final purchase = widget.purchase;
    String? listAmount;
    String? stock;
    if (purchase != null) {
      ref.watch(inventoryProvider);
      final batches = ref.read(inventoryProvider.notifier).matching(draft.name);
      if (batches.isNotEmpty) {
        stock = context.strings.stockQuantities(batches);
      }
      if (shoppingKey(purchase.name) == shoppingKey(draft.name)) {
        listAmount = purchase.quantity == null
            ? purchase.recipeMeasure
            : context.strings.quantityLabel(
                purchase.quantity!,
                purchase.unit ?? '',
              );
      }
    }
    final date = draft.estimate(widget.reviewDate ?? DateTime.now());
    final past = _pastFreezerDate;
    final wide =
        MediaQuery.sizeOf(context).width >= 370 &&
        MediaQuery.textScalerOf(context).scale(14) <= 15;
    final qty = TextFormField(
      controller: _amount,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: context.strings.quantity,
        errorMaxLines: 2,
      ),
      autovalidateMode: AutovalidateMode.onUserInteraction,
      validator: (s) => _unknown && (s ?? '').trim().isEmpty
          ? null
          : ItemDraft.amount(s ?? '') == null
          ? context.strings.enterPositive
          : null,
      onTapOutside: (_) => FocusScope.of(context).unfocus(),
    );
    final unit = UnitField(
      value: draft.unit,
      onChanged: (v) => setState(() => draft.chosenUnit = v),
    );
    return Column(
      mainAxisSize: inSheet ? MainAxisSize.min : MainAxisSize.max,
      children: [
        Flexible(
          fit: inSheet ? FlexFit.loose : FlexFit.tight,
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    decoration: BoxDecoration(
                      color: inSheet ? null : AppColors.primarySoft,
                      borderRadius: const BorderRadiusDirectional.only(
                        bottomEnd: Radius.circular(56),
                      ),
                    ),
                    padding: EdgeInsets.fromLTRB(20, 0, 20, inSheet ? 2 : 16),
                    child: ItemHeading(
                      caption: Text(
                        widget.line?.rawName ??
                            (widget.reviewDate != null
                                    ? context.strings.checkReceipt
                                    : context.strings.myKitchen)
                                .toUpperCase(),
                        style: AppTypography.caption,
                      ),
                      title: editing
                          ? context.strings.editItem
                          : context.strings.addFood,
                      style: AppTypography.display(inSheet ? 32 : 39),
                      imageSize: inSheet ? 72 : 104,
                      image: (size) => FoodImage(
                        name: '',
                        category: draft.category,
                        imageUrl: draft.sameFood
                            ? widget.item?.imageUrl
                            : ImageResolver.instance.quick(draft.name),
                        photoPath: draft.sameFood
                            ? widget.item?.photoPath
                            : null,
                        framed: false,
                        size: size,
                        radius: 28,
                      ),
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
                              ? context.strings.enterName
                              : null,
                          decoration: InputDecoration(
                            labelText: context.strings.foodName,
                            hintText: context.strings.foodExample,
                          ),
                          onTapOutside: (_) => FocusScope.of(context).unfocus(),
                        ),
                        if (listAmount != null || stock != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: Wrap(
                              spacing: 16,
                              runSpacing: 4,
                              children: [
                                if (listAmount != null)
                                  Text(
                                    '${context.strings.shoppingList} · ${context.strings.productName(listAmount)}',
                                    style: text.bodySmall,
                                  ),
                                if (stock != null)
                                  Text(
                                    context.strings.alreadyHave(stock),
                                    style: text.labelMedium?.copyWith(
                                      color: AppColors.primary,
                                    ),
                                  ),
                              ],
                            ),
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
                        if (widget.currency != null) ...[
                          const SizedBox(height: 16),
                          TextFormField(
                            initialValue: _originalPrice,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: InputDecoration(
                              labelText: context.strings.linePrice,
                              suffixText: widget.currency!.trim().toUpperCase(),
                              errorMaxLines: 3,
                            ),
                            onChanged: (value) => _priceText = value,
                            validator: (value) {
                              final input = value?.trim() ?? '';
                              if (input.isEmpty || input == _originalPrice) {
                                return null;
                              }
                              return ItemDraft.linePrice(input, _priceDigits) ==
                                      null
                                  ? context.strings.invalidLinePrice
                                  : null;
                            },
                            onTapOutside: (_) =>
                                FocusScope.of(context).unfocus(),
                          ),
                        ],
                        const SizedBox(height: 10),
                        InkWell(
                          onTap: _pickCategory,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    context.strings.category,
                                    style: text.bodyMedium,
                                  ),
                                ),
                                Expanded(
                                  child: Text(
                                    context.strings.foodCategory(
                                      draft.category,
                                    ),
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
                        if (hint != null && hint != draft.category)
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: TextButton.icon(
                              icon: const Icon(CupertinoIcons.tag, size: 17),
                              onPressed: () =>
                                  setState(() => draft.chosenCategory = hint),
                              label: Text(
                                context.strings.suggestCategory(
                                  context.strings.foodCategory(hint),
                                ),
                              ),
                            ),
                          ),
                        const Divider(height: 1),
                        const SizedBox(height: 24),
                        Text(
                          context.strings.storedIn,
                          style: AppTypography.caption,
                        ),
                        const SizedBox(height: 10),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final columns =
                                wide && context.strings.localeName == 'en'
                                ? 4
                                : 2;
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
                            title: Text(context.strings.isFood),
                            subtitle: Text(context.strings.foodOnly),
                            value: _isFood,
                            onChanged: (value) =>
                                setState(() => _isFood = value),
                          ),
                        if (_isFood && draft.name.isNotEmpty)
                          if (past != null) ...[
                            Semantics(
                              liveRegion: true,
                              child: Text(
                                context.strings.pastFreezerDate(
                                  context.strings.dateLabel(past),
                                ),
                                style: text.bodyMedium?.copyWith(
                                  color: AppColors.expired,
                                ),
                              ),
                            ),
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: TextButton.icon(
                                onPressed: () => _pickDate(past),
                                icon: const Icon(
                                  CupertinoIcons.calendar,
                                  size: 18,
                                ),
                                label: Text(context.strings.usePackageDate),
                              ),
                            ),
                          ] else if (draft.storage == StorageLocation.freezer)
                            Text(
                              context.strings.noFrozenReminders,
                              style: text.bodyMedium,
                            )
                          else ...[
                            if (draft.unchilledMeat)
                              Text(
                                context.strings.keepMeatCold,
                                style: text.bodyMedium?.copyWith(
                                  color: AppColors.clay,
                                ),
                              )
                            else if (_packageDate != null)
                              Text(
                                context.strings.packageDate,
                                style: text.labelMedium,
                              )
                            else if (needsCanLabel(draft.name))
                              Text(
                                context.strings.coconutCanNote,
                                style: text.bodyMedium,
                              )
                            else if (isCookedRice(draft.name))
                              Text(
                                context.strings.cookedRiceNote,
                                style: text.bodyMedium,
                              )
                            else if (widget.line == null)
                              Text(
                                date == null
                                    ? context.strings.noEstimate
                                    : context.strings.freshUntil(
                                        context.strings.dateLabel(date),
                                      ),
                                style: text.bodyMedium,
                              ),
                            if (_packageDate == null &&
                                plantDrink(draft.name) != null)
                              Text(
                                context.strings.plantDrinkNote,
                                style: text.bodyMedium,
                              ),
                            Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              alignment: WrapAlignment.spaceBetween,
                              children: [
                                TextButton.icon(
                                  onPressed: () => _pickDate(date),
                                  icon: const Icon(
                                    CupertinoIcons.calendar,
                                    size: 18,
                                  ),
                                  label: Text(
                                    _packageDate == null
                                        ? context.strings.usePackageDate
                                        : context.strings.dateLabel(
                                            _packageDate!,
                                          ),
                                  ),
                                ),
                                if (_packageDate != null)
                                  TextButton(
                                    onPressed: () =>
                                        setState(() => _packageDate = null),
                                    child: Text(context.strings.useEstimate),
                                  ),
                              ],
                            ),
                          ],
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
              onPressed: _scanning || past != null ? null : _save,
              child: Text(
                editing
                    ? context.strings.saveChanges
                    : widget.reviewDate != null
                    ? context.strings.addToReceipt
                    : context.strings.addToKitchen,
              ),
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
                  context.strings.storage(shelf),
                  textAlign: TextAlign.center,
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
