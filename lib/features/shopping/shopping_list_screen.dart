import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/shopping_list_item.dart';
import '../../core/repositories/shopping_repository.dart';
import '../../core/routing/route_names.dart';
import '../../core/services/shopping/shopping_suggestions.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/haptics.dart';
import '../../l10n/strings.dart';
import '../../shared/motion/motion.dart';
import '../../shared/widgets/frigo_illustration.dart';
import '../../shared/widgets/route_back_button.dart';
import 'shopping_editor.dart';

class ShoppingListScreen extends ConsumerStatefulWidget {
  const ShoppingListScreen({super.key});

  @override
  ConsumerState<ShoppingListScreen> createState() => _ShoppingListScreenState();
}

class _ShoppingListScreenState extends ConsumerState<ShoppingListScreen> {
  final _controller = TextEditingController();
  final _scroll = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _show(String message, {VoidCallback? undo}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          action: undo == null
              ? null
              : SnackBarAction(
                  label: context.strings.undo,
                  textColor: AppColors.butter,
                  onPressed: undo,
                ),
        ),
      );
  }

  void _add([String? suggestion]) {
    final name = (suggestion ?? _controller.text).trim();
    if (name.isEmpty) return;
    if (!ref.read(shoppingListProvider.notifier).addNeed(name)) {
      _show(context.strings.alreadyOnList(name));
      return;
    }
    Haptics.light();
    if (suggestion == null) _controller.clear();
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final entries = ref.watch(shoppingListProvider);
    final notifier = ref.read(shoppingListProvider.notifier);
    final needs = notifier.section(ShoppingSection.need);
    final done = needs.where((i) => i.completed).toList();
    final recent = notifier.section(ShoppingSection.recentlyBought);
    final saved = notifier
        .section(ShoppingSection.suggested)
        .take(ShoppingSuggestionEngine.limit)
        .toList();
    final ideas = ref
        .watch(shoppingSuggestionsProvider)
        .take(ShoppingSuggestionEngine.limit - saved.length)
        .toList();
    final text = Theme.of(context).textTheme;
    final empty = entries.isEmpty && ideas.isEmpty;

    void remove(ShoppingListItem item) {
      final undo = notifier.remove(item.id);
      _show(context.strings.removedItem(item.name), undo: undo);
    }

    return Scaffold(
      appBar: AppBar(
        leading: const RouteBackButton(Routes.kitchen),
        actions: [
          if (done.isNotEmpty)
            TextButton(
              onPressed: () {
                final undo = notifier.clearCompleted();
                _show(context.strings.clearedCount(done.length), undo: undo);
              },
              child: Text(context.strings.clearDone),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          controller: _scroll,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 36),
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Text(
                    context.strings.shoppingList,
                    style: AppTypography.display(36),
                  ),
                ),
                if (needs.isNotEmpty)
                  Semantics(
                    label: context.strings.boughtOf(done.length, needs.length),
                    excludeSemantics: true,
                    child: Row(
                      textDirection: TextDirection.ltr,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AnimatedCounter(
                          done.length,
                          style: AppTypography.display(
                            24,
                            color: AppColors.primary,
                          ),
                        ),
                        Text(
                          ' / ${needs.length}',
                          textDirection: TextDirection.ltr,
                          style: text.labelLarge,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            if (needs.isNotEmpty) ...[
              const SizedBox(height: 16),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: done.length / needs.length,
                  minHeight: 5,
                  color: AppColors.primary,
                  backgroundColor: AppColors.surfaceSunken,
                ),
              ),
            ],
            const SizedBox(height: 22),
            TextField(
              controller: _controller,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _add(),
              decoration: InputDecoration(
                hintText: context.strings.addItem,
                suffixIcon: Padding(
                  padding: const EdgeInsets.all(6),
                  child: IconButton.filled(
                    tooltip: context.strings.shoppingAdd,
                    onPressed: () => _add(),
                    icon: const Icon(Icons.add_rounded),
                    style: IconButton.styleFrom(
                      foregroundColor: AppColors.onPrimary,
                      backgroundColor: AppColors.primary,
                    ),
                  ),
                ),
              ),
            ),
            if (empty) ...[
              const SizedBox(height: 32),
              ClipRRect(
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(50),
                  topRight: Radius.circular(18),
                  bottomRight: Radius.circular(50),
                  bottomLeft: Radius.circular(18),
                ),
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Image.asset(
                    FrigoArt.emptyShopping.path,
                    fit: BoxFit.cover,
                    cacheWidth:
                        (MediaQuery.sizeOf(context).width *
                                MediaQuery.devicePixelRatioOf(context))
                            .ceil()
                            .clamp(1, 1200),
                    excludeFromSemantics: true,
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Text(context.strings.whatToBuy, style: text.headlineMedium),
              const SizedBox(height: 8),
              Text(
                context.strings.shoppingHint,
                style: text.bodyLarge?.copyWith(color: AppColors.textSecondary),
              ),
            ],
            if (needs.isNotEmpty) ...[
              const SizedBox(height: 12),
              for (final item in needs)
                _ListLine(
                  key: ValueKey(item.id),
                  item: item,
                  toggle: () => notifier.toggleComplete(item.id),
                  remove: () => remove(item),
                ),
            ],
            if (saved.isNotEmpty || ideas.isNotEmpty) ...[
              const SizedBox(height: 28),
              DecoratedBox(
                decoration: const BoxDecoration(
                  color: Color(0xFFF6EAE2),
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(8),
                    topRight: Radius.circular(32),
                    bottomRight: Radius.circular(8),
                    bottomLeft: Radius.circular(24),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const _SuggestionHeader(),
                      const SizedBox(height: 8),
                      for (final item in saved)
                        _Idea(
                          name: item.name,
                          reason: item.reason ?? context.strings.fromRecipe,
                          add: () => _add(item.name),
                          dismiss: () => remove(item),
                        ),
                      for (final idea in ideas)
                        _Idea(
                          name: idea.name,
                          reason: _reason(context.strings, idea.reason),
                          add: () => _add(idea.name),
                        ),
                    ],
                  ),
                ),
              ),
            ],
            if (recent.isNotEmpty) ...[
              const SizedBox(height: 26),
              Text(context.strings.recentlyBought, style: text.headlineSmall),
              for (final item in recent)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(item.name),
                  trailing: IconButton(
                    tooltip: context.strings.buyAgain(item.name),
                    icon: const Icon(Icons.add_rounded),
                    onPressed: () => _add(item.name),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

enum _ShoppingAction { addToKitchen, edit, remove }

class _ListLine extends StatelessWidget {
  const _ListLine({
    super.key,
    required this.item,
    required this.toggle,
    required this.remove,
  });
  final ShoppingListItem item;
  final VoidCallback toggle;
  final VoidCallback remove;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final measure = item.quantity == null
        ? item.recipeMeasure
        : context.strings.quantityLabel(item.quantity!, item.unit ?? '');
    final strings = context.strings;
    final name = strings.productName(item.name);
    final motion = !reduceMotion(context);
    return Dismissible(
      movementDuration: motion
          ? const Duration(milliseconds: 200)
          : Duration.zero,
      resizeDuration: motion ? const Duration(milliseconds: 300) : null,
      key: ValueKey(item.id),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => remove(),
      background: const ColoredBox(
        color: AppColors.expiredSoft,
        child: Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Padding(
            padding: EdgeInsetsDirectional.only(end: 18),
            child: Icon(Icons.delete_outline_rounded, color: AppColors.expired),
          ),
        ),
      ),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: AppColors.divider)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                checked: item.completed,
                child: InkWell(
                  onTap: () {
                    Haptics.tap();
                    toggle();
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Row(
                      children: [
                        Icon(
                          item.completed
                              ? Icons.check_circle_rounded
                              : Icons.circle_outlined,
                          color: item.completed
                              ? AppColors.primary
                              : AppColors.textSecondary,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name,
                                style: text.bodyLarge?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  decoration: item.completed
                                      ? TextDecoration.lineThrough
                                      : null,
                                  color: item.completed
                                      ? AppColors.textTertiary
                                      : AppColors.textPrimary,
                                ),
                              ),
                              if (measure != null)
                                Text(
                                  strings.productName(measure),
                                  style: text.labelMedium,
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            PopupMenuButton<_ShoppingAction>(
              tooltip:
                  '${MaterialLocalizations.of(context).showMenuTooltip} · $name',
              popUpAnimationStyle: motion ? null : AnimationStyle.noAnimation,
              icon: const Icon(
                Icons.more_horiz_rounded,
                color: AppColors.textSecondary,
              ),
              onSelected: (action) {
                switch (action) {
                  case _ShoppingAction.addToKitchen:
                    context.push(Routes.manualAdd, extra: item);
                  case _ShoppingAction.edit:
                    showShoppingEditor(context, item, measure);
                  case _ShoppingAction.remove:
                    remove();
                }
              },
              itemBuilder: (context) => [
                if (item.completed)
                  PopupMenuItem(
                    value: _ShoppingAction.addToKitchen,
                    child: Row(
                      children: [
                        const Icon(
                          Icons.kitchen_outlined,
                          color: AppColors.primary,
                          size: 20,
                        ),
                        const SizedBox(width: 12),
                        Flexible(
                          child: Text(
                            strings.addToKitchen,
                            style: text.labelLarge,
                          ),
                        ),
                      ],
                    ),
                  ),
                PopupMenuItem(
                  value: _ShoppingAction.edit,
                  child: Row(
                    children: [
                      const Icon(
                        Icons.edit_outlined,
                        color: AppColors.primary,
                        size: 20,
                      ),
                      const SizedBox(width: 12),
                      Flexible(
                        child: Text(strings.edit, style: text.labelLarge),
                      ),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: _ShoppingAction.remove,
                  child: Row(
                    children: [
                      const Icon(
                        Icons.delete_outline_rounded,
                        color: AppColors.expired,
                        size: 20,
                      ),
                      const SizedBox(width: 12),
                      Flexible(
                        child: Text(
                          strings.delete,
                          style: text.labelLarge?.copyWith(
                            color: AppColors.expired,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Idea extends StatelessWidget {
  const _Idea({
    required this.name,
    required this.reason,
    required this.add,
    this.dismiss,
  });
  final String name;
  final String reason;
  final VoidCallback add;
  final VoidCallback? dismiss;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 7, 10, 7),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(context.strings.productName(name), style: text.titleSmall),
                const SizedBox(height: 2),
                Text(reason, style: text.labelMedium),
              ],
            ),
          ),
          if (dismiss != null)
            IconButton(
              onPressed: dismiss,
              tooltip: context.strings.dismissName(name),
              icon: const Icon(Icons.close_rounded, size: 19),
            ),
          IconButton(
            onPressed: add,
            tooltip: context.strings.addName(name),
            icon: const Icon(
              Icons.add_circle_outline_rounded,
              color: AppColors.primary,
            ),
          ),
        ],
      ),
    );
  }
}

class _SuggestionHeader extends StatelessWidget {
  const _SuggestionHeader();

  @override
  Widget build(BuildContext context) {
    const rose = Color(0xFFE7C7BB);
    final narrow =
        MediaQuery.sizeOf(context).width - 40 <
        MediaQuery.textScalerOf(context).scale(27) * 9;
    final artWidth = narrow ? 156.0 : 216.0;
    return ClipRRect(
      borderRadius: const BorderRadius.only(
        topLeft: Radius.circular(8),
        topRight: Radius.circular(32),
      ),
      child: ColoredBox(
        color: rose,
        child: Stack(
          children: [
            Positioned.fill(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (rect) =>
                      LinearGradient(
                        begin: AlignmentDirectional.centerStart,
                        end: AlignmentDirectional.centerEnd,
                        colors: const [Colors.black, Colors.transparent],
                        stops: const [.48, .82],
                      ).createShader(
                        rect,
                        textDirection: Directionality.of(context),
                      ),
                  child: Image.asset(
                    FrigoArt.emptyShopping.path,
                    matchTextDirection: true,
                    height: double.infinity,
                    width: artWidth,
                    fit: BoxFit.cover,
                    alignment: Alignment.topLeft,
                    cacheWidth:
                        (artWidth * MediaQuery.devicePixelRatioOf(context))
                            .ceil()
                            .clamp(1, 1200),
                    excludeFromSemantics: true,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(18, 28, 8, 28),
              child: Row(
                children: [
                  Spacer(flex: narrow ? 4 : 5),
                  Expanded(
                    flex: 6,
                    child: Text(
                      context.strings.worthChecking,
                      style: AppTypography.display(narrow ? 24 : 27),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _reason(AppLocalizations strings, ShoppingReason reason) {
  switch (reason) {
    case RepeatPurchase(:final interval, :final elapsed):
      final pattern = switch (interval) {
        7 => strings.weekly,
        14 => strings.fortnightly,
        _ => strings.everyDays(interval),
      };
      return '$pattern · ${strings.sincePurchase(elapsed)}';
    case PastEstimate(:final days):
      return strings.pastBy(days);
    case UseSoon(:final item, :final days):
      final amount = strings.quantityLabel(item.quantity, item.unit);
      return '$amount · ${days == 0 ? strings.today : strings.daysLeft(days)}';
    case LowStock(:final item):
      return strings.leftIn(
        strings.quantityLabel(item.quantity, item.unit),
        strings.localeName == 'en'
            ? strings.storage(item.storageLocation).toLowerCase()
            : strings.storage(item.storageLocation),
      );
  }
}
