import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show SliverMultiBoxAdaptorParentData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers/service_providers.dart';
import '../../core/repositories/inventory_repository.dart';
import '../../core/repositories/preferences_repository.dart';
import '../../core/repositories/recipe_repository.dart';
import '../../core/routing/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/repositories/entitlement_repository.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/utils/haptics.dart';
import '../paywall/paywall_screen.dart';
import '../../shared/motion/motion.dart';
import '../../shared/widgets/frigo_logo.dart';
import '../../l10n/strings.dart';
import '../../shared/widgets/route_back_button.dart';
import 'assistant_controller.dart';
import 'food_safety_chart.dart';
import 'kitchen_answers.dart';
import 'local_question_guide.dart';
import 'meal_answer.dart';
import 'stock_answer.dart';

class AssistantScreen extends ConsumerStatefulWidget {
  const AssistantScreen({super.key});

  @override
  ConsumerState<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends ConsumerState<AssistantScreen> {
  final _input = TextEditingController();
  final _food = TextEditingController();
  final _focus = FocusNode();
  bool _nutrition = false;
  bool _typing = false;
  final _scroll = ScrollController();
  final _latestReply = GlobalKey();

  @override
  void dispose() {
    _input.dispose();
    _food.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _tryFood() {
    if (_food.text.isEmpty) {
      final example = context.strings.localFoodExample;
      _food.value = TextEditingValue(
        text: example,
        selection: TextSelection.collapsed(offset: example.length),
      );
    }
    setState(() => _nutrition = true);
    _focus.requestFocus();
  }

  void _rephrase(String question) {
    // Restore a local question only to the local composer. Never submit it
    // automatically or displace a draft typed after the previous answer.
    if (_food.text.isNotEmpty) return;
    _food.value = TextEditingValue(
      text: question,
      selection: TextSelection.collapsed(offset: question.length),
    );
    _focus.requestFocus();
  }

  Widget _openGuide(LocalQuestionGuide guide) {
    final question = switch (guide) {
      LocalQuestionGuide.dates => KitchenQuestion.soon,
      LocalQuestionGuide.shopping => KitchenQuestion.shopping,
      LocalQuestionGuide.stock => KitchenQuestion.grocery,
      LocalQuestionGuide.meal => KitchenQuestion.dinner,
      LocalQuestionGuide.nutrition => KitchenQuestion.nutrition,
    };
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: FilledButton.icon(
        onPressed: () async {
          _focus.unfocus();
          await showKitchenAnswer(context, question);
        },
        icon: const Icon(Icons.arrow_forward_rounded, size: 18),
        label: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Text(question.prompt(context.strings)),
        ),
      ),
    );
  }

  Widget _example(String question, {bool intro = false}) =>
      ValueListenableBuilder(
        valueListenable: _food,
        builder: (_, value, _) {
          if (!intro && value.text.isNotEmpty) return const SizedBox.shrink();
          return Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton.icon(
              onPressed: value.text.isEmpty ? () => _rephrase(question) : null,
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: Padding(
                padding: const EdgeInsets.symmetric(vertical: 9),
                child: Text(question),
              ),
            ),
          );
        },
      );

  void _send({String? preset, String? localHelp}) {
    final input = localHelp == null ? _input : _food;
    final t = (preset ?? input.text).trim();
    final messages = ref.read(assistantProvider);
    if (t.isEmpty || (messages.isNotEmpty && messages.last.pending)) return;
    Haptics.light();
    if (preset == null) input.clear();
    ref
        .read(assistantProvider.notifier)
        .send(t, language: context.strings.localeName, localHelp: localHelp);
  }

  // A bare number could be a count. Keep it out of the conversation
  // until the person confirms both the food and the unit.
  Future<void> _confirmGrams(ChatMessage reply, String digits) async {
    final strings = context.strings;
    final valid = reply.weightRequest!.complete('$digits g') != null;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: Text(strings.edibleWeightHint),
        content: Text(
          valid
              ? strings.confirmFoodWeight(reply.weightRequest!.food)
              : strings.gramsRange,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(strings.edit),
          ),
          if (valid)
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(strings.useGrams(digits)),
            ),
        ],
      ),
    );
    if (!mounted ||
        !identical(ref.read(assistantProvider).lastOrNull, reply) ||
        _food.text.trim() != digits) {
      return;
    }
    if (accepted != true) {
      _focus.requestFocus();
      return;
    }
    _focus.unfocus();
    _food.clear();
    _send(preset: '$digits g', localHelp: strings.localFoodHelp);
  }

  Widget _mealQuestions() {
    final strings = context.strings;
    return ValueListenableBuilder(
      valueListenable: _food,
      builder: (_, value, _) {
        if (value.text.isNotEmpty) return const SizedBox.shrink();
        return Wrap(
          alignment: WrapAlignment.center,
          spacing: 6,
          children: [
            for (final (label, prompt) in [
              (strings.recipeIngredients, 'What are the ingredients?'),
              (strings.method, 'Show me the steps.'),
              (strings.toBuy, 'What do I need to buy for this recipe?'),
            ])
              TextButton(
                onPressed: () =>
                    _send(preset: prompt, localHelp: strings.localFoodHelp),
                child: Text(label),
              ),
          ],
        );
      },
    );
  }

  // A kept-alive reply can still be attached while the list is rebuilding.
  // Wait for a real layout offset before asking the viewport to reveal it.
  bool _hasListOffset(RenderObject reply) {
    for (RenderObject? node = reply; node != null; node = node.parent) {
      final data = node.parentData;
      if (data is SliverMultiBoxAdaptorParentData) {
        return data.layoutOffset != null;
      }
    }
    return false;
  }

  void _follow({bool retry = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final reply = _latestReply.currentContext?.findRenderObject();
      if (reply == null || !reply.attached || !_hasListOffset(reply)) {
        // The new message may still be outside the list's layout range.
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
        if (retry && ref.read(assistantProvider).isNotEmpty) {
          _follow(retry: false);
        }
        return;
      }
      // Start a long answer at its heading. Short answers still show the
      // question and the actions below the reply.
      _scroll.position.ensureVisible(
        reply,
        duration: reduceMotion(context) ? Duration.zero : AppMotion.base,
        curve: AppMotion.enter,
      );
    });
  }

  void _resumeReading() {
    if (!mounted) return;
    _focus.unfocus();
    _follow();
  }

  Future<void> _quickAnswers() async {
    _focus.unfocus();
    final question = await showModalBottomSheet<KitchenQuestion>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: AppColors.background,
      sheetAnimationStyle: reduceMotion(context)
          ? AnimationStyle.noAnimation
          : null,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 24),
          child: _Welcome(
            showIntro: false,
            onPick: (question) => Navigator.pop(sheet, question),
          ),
        ),
      ),
    );
    if (mounted && question != null) {
      await showKitchenAnswer(context, question);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Keep undo actions on the previous route, clear of the composer.
    return ScaffoldMessenger(child: _chat(context));
  }

  String _composerHint(ChatMessage? last, bool localOnly, bool preview) {
    final strings = context.strings;
    if (last?.weightRequest != null) return strings.edibleWeightHint;
    if (!localOnly) return preview ? strings.tipsHint : strings.chatHint;
    if (last?.meal != null) return strings.dishHint;
    if (last?.shopping == true) return strings.listHint;
    if (last?.stock?.food != null) return strings.itemHint;
    if (last?.portion != null) return strings.foodHint;
    return strings.localeName == 'en'
        ? strings.chatHint
        : strings.localFoodExample;
  }

  Widget _chat(BuildContext context) {
    final preview = ref.watch(localChatPreviewProvider);
    final available =
        ref.watch(assistantAvailableProvider) &&
        (!preview || const {'ar', 'en'}.contains(context.strings.localeName));
    final messages = ref.watch(assistantProvider);
    ref.listen(assistantProvider, (_, messages) {
      final reply = messages.lastOrNull;
      // Make room for actions on short screens. Keep the keyboard for an
      // expected weight, and never interrupt a new draft.
      if (reply != null &&
          reply.local &&
          (reply.meal != null ||
              reply.choices != null ||
              reply.canRephrase ||
              reply.example != null) &&
          reply.weightRequest == null &&
          _food.text.isEmpty &&
          _input.text.isEmpty) {
        _focus.unfocus();
      }
      _follow();
    });
    final ent = ref.watch(entitlementProvider).rolled();
    final left = ent.assistantRepliesLeft;
    final text = Theme.of(context).textTheme;
    final first = messages.isEmpty;
    final busy = messages.isNotEmpty && messages.last.pending;
    final blocked = !preview && !ent.canAskAssistant;
    final canChat = available && !blocked;
    final localOnly = !canChat || _nutrition;
    final offlineEnglish = !available && context.strings.localeName == 'en';
    final shortcutsOnly = first && offlineEnglish && !_typing;
    final starter =
        first &&
            localOnly &&
            !shortcutsOnly &&
            context.strings.localeName == 'en'
        ? StockQuestion.example(ref.watch(inventoryProvider))
        : null;
    final input = localOnly ? _food : _input;
    final showOptions = first || (!busy && !messages.last.local);
    void submit() {
      final reply = messages.lastOrNull;
      final digits = input.text.trim();
      if (offlineEnglish &&
          reply != null &&
          reply.weightRequest?.separate == false &&
          reply.weightRequest?.language == 'en' &&
          RegExp(r'^[0-9]+$').hasMatch(digits)) {
        _confirmGrams(reply, digits);
        return;
      }
      _send(localHelp: localOnly ? context.strings.localFoodHelp : null);
    }

    final compact =
        MediaQuery.sizeOf(context).width <
        MediaQuery.textScalerOf(context).scale(first ? 350 : 400);
    return Scaffold(
      appBar: AppBar(
        leading: const RouteBackButton(Routes.home),
        titleSpacing: 4,
        title: Text(
          context.strings.askFrigo.toUpperCase(),
          maxLines: 2,
          style: AppTypography.caption,
        ),
        actions: [
          if (preview)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: Icon(Icons.computer_outlined, size: 20),
            )
          else if (available && !ent.isPro && !blocked)
            Tooltip(
              message: [
                context.strings.repliesLeft(left),
                context.strings.seeFrigoPro,
              ].join(' · '),
              child: TextButton.icon(
                onPressed: () => PaywallScreen.show(context),
                iconAlignment: compact
                    ? IconAlignment.start
                    : IconAlignment.end,
                icon: Icon(
                  compact
                      ? CupertinoIcons.chat_bubble_text
                      : Icons.chevron_right_rounded,
                  size: 16,
                ),
                label: AnimatedCounter(
                  left,
                  format: compact ? null : context.strings.repliesLeft,
                  style: text.labelMedium,
                ),
              ),
            )
          else if (available ||
              ent.isPro ||
              ref.watch(
                billingProvider.select((billing) => billing.configured),
              ))
            TextButton(
              onPressed: () => PaywallScreen.show(
                context,
                reason: available && blocked
                    ? PaywallReason.outOfAssistant
                    : PaywallReason.browse,
              ),
              child: const Text('Frigo Pro'),
            )
          else if (!first && messages.last.meal != null)
            _OpenRecipe(
              meal: messages.last.meal!,
              onReturn: _resumeReading,
              compact: true,
            ),
          if (!first)
            IconButton(
              tooltip: context.strings.newChat,
              icon: const Icon(CupertinoIcons.square_pencil),
              onPressed: () {
                _input.clear();
                _food.clear();
                _focus.unfocus();
                setState(() {
                  _nutrition = false;
                  _typing = false;
                });
                ref.read(assistantProvider.notifier).reset();
              },
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                controller: _scroll,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
                children: [
                  if (first && !localOnly) ...[
                    _Welcome(
                      onSend: (q) => _send(preset: q),
                      preview: preview,
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton.icon(
                        onPressed: _tryFood,
                        icon: const Icon(Icons.eco_outlined, size: 18),
                        label: Text(
                          '${context.strings.localFoodLabel} · ${context.strings.tierFree}',
                        ),
                      ),
                    ),
                  ],
                  if (!first)
                    for (var i = 0; i < messages.length; i++)
                      _Message(
                        key: i == messages.length - 1 ? _latestReply : null,
                        message: messages[i],
                        onPick:
                            localOnly &&
                                i == messages.length - 1 &&
                                messages[i].choices != null &&
                                context.strings.localeName == 'en'
                            ? (prompt) {
                                // An action belongs to the visible list only.
                                if (ref.read(assistantProvider).lastOrNull !=
                                    messages[i]) {
                                  return;
                                }
                                _send(
                                  preset: prompt,
                                  localHelp: context.strings.localFoodHelp,
                                );
                              }
                            : null,
                        onRetry:
                            !busy &&
                                !blocked &&
                                available &&
                                i == messages.length - 1 &&
                                messages[i].failed
                            ? () => _send(preset: messages[i - 1].text)
                            : null,
                      ),
                  if (available && blocked && showOptions) ...[
                    const SizedBox(height: 16),
                    if (first)
                      const Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: FrigoLogo(size: 54),
                      ),
                    const SizedBox(height: 14),
                    Text(
                      context.strings.moreTomorrow,
                      style: AppTypography.display(33),
                    ),
                    const SizedBox(height: 12),
                    Text(context.strings.spentReplies, style: text.bodyLarge),
                    const SizedBox(height: 22),
                  ],
                  if ((localOnly && showOptions) ||
                      (!first && messages.last.failed))
                    _Welcome(
                      showIntro: first && (!available || !blocked),
                      shortcutsOnly: shortcutsOnly,
                      starter: starter == null
                          ? null
                          : _example(starter, intro: true),
                    ),
                  if (!first &&
                      messages.last.meal != null &&
                      messages.last.choices == null)
                    _OpenRecipe(
                      meal: messages.last.meal!,
                      onReturn: _resumeReading,
                      questions:
                          localOnly &&
                              messages.last.local &&
                              context.strings.localeName == 'en'
                          ? _mealQuestions()
                          : null,
                    ),
                  if (localOnly &&
                      !first &&
                      context.strings.localeName == 'en' &&
                      messages.last.guide != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _openGuide(messages.last.guide!),
                    ),
                  if (localOnly && !first && messages.last.example != null)
                    _example(messages.last.example!),
                  if (!first && messages.last.local)
                    Wrap(
                      spacing: 4,
                      children: [
                        if (localOnly &&
                            messages.length >= 2 &&
                            messages.last.canRephrase)
                          ValueListenableBuilder(
                            valueListenable: _food,
                            builder: (_, value, _) => value.text.isNotEmpty
                                ? const SizedBox.shrink()
                                : TextButton.icon(
                                    icon: const Icon(
                                      CupertinoIcons.pencil,
                                      size: 18,
                                    ),
                                    label: Text(context.strings.editQuestion),
                                    onPressed: () => _rephrase(
                                      messages[messages.length - 2].text,
                                    ),
                                  ),
                          ),
                        TextButton.icon(
                          icon: const Icon(
                            CupertinoIcons.list_bullet,
                            size: 18,
                          ),
                          label: Text(context.strings.quickAnswers),
                          onPressed: _quickAnswers,
                        ),
                      ],
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: shortcutsOnly
                  ? SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        label: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Text(
                            context.strings.tryTyping,
                            textAlign: TextAlign.center,
                          ),
                        ),
                        onPressed: () {
                          setState(() => _typing = true);
                          _focus.requestFocus();
                        },
                      ),
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: ValueListenableBuilder(
                            valueListenable: input,
                            builder: (_, value, _) => TextField(
                              textDirection: contentDirection(value.text),
                              controller: input,
                              focusNode: _focus,
                              minLines: 1,
                              maxLines: 4,
                              textInputAction: TextInputAction.send,
                              textCapitalization: TextCapitalization.sentences,
                              onSubmitted: (_) => submit(),
                              decoration: InputDecoration(
                                suffixIcon: _nutrition && canChat
                                    ? IconButton(
                                        tooltip: context.strings.close,
                                        onPressed: () =>
                                            setState(() => _nutrition = false),
                                        icon: const Icon(
                                          CupertinoIcons.xmark,
                                          size: 17,
                                        ),
                                      )
                                    : null,
                                labelText: !localOnly
                                    ? null
                                    : offlineEnglish
                                    ? context.strings.typedBeta
                                    : !canChat &&
                                          context.strings.localeName == 'en'
                                    ? context.strings.onDevice
                                    : context.strings.localFoodLabel,
                                floatingLabelBehavior:
                                    FloatingLabelBehavior.always,
                                hintText: _composerHint(
                                  messages.lastOrNull,
                                  localOnly,
                                  preview,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        ValueListenableBuilder(
                          valueListenable: input,
                          builder: (_, value, _) => IconButton.filled(
                            style: IconButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              minimumSize: const Size(50, 50),
                            ),
                            tooltip: context.strings.sendChat,
                            onPressed: busy || value.text.trim().isEmpty
                                ? null
                                : submit,
                            icon: const Icon(CupertinoIcons.arrow_up),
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

class _OpenRecipe extends ConsumerWidget {
  const _OpenRecipe({
    required this.meal,
    required this.onReturn,
    this.questions,
    this.compact = false,
  });
  final MealRequest meal;
  final VoidCallback onReturn;
  final Widget? questions;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recipe = meal.current(
      ref.watch(conversationMealsProvider(true)),
      ref.watch(preferencesProvider),
    );
    if (recipe == null) return const SizedBox.shrink();
    if (recipe.cookingMinutes == 0) {
      return questions ?? const SizedBox.shrink();
    }
    Future<void> open() async {
      FocusScope.of(context).unfocus();
      await context.push(Routes.recipeDetails(recipe.id), extra: recipe);
      if (context.mounted) onReturn();
    }

    if (compact) {
      return IconButton(
        tooltip: context.strings.openRecipe,
        icon: const Icon(CupertinoIcons.book),
        onPressed: open,
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OutlinedButton.icon(
            icon: const Icon(CupertinoIcons.book, size: 18),
            label: Text(context.strings.openRecipe),
            onPressed: open,
          ),
          ?questions,
        ],
      ),
    );
  }
}

class _Welcome extends StatelessWidget {
  const _Welcome({
    this.onSend,
    this.onPick,
    this.starter,
    this.showIntro = true,
    this.shortcutsOnly = false,
    this.preview = false,
  });
  final bool preview;
  final ValueChanged<String>? onSend;
  final ValueChanged<KitchenQuestion>? onPick;
  final Widget? starter;
  final bool showIntro;
  final bool shortcutsOnly;
  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final strings = context.strings;
    final choices = KitchenQuestion.available(strings);
    final shortcutsFirst = onSend == null && strings.localeName == 'en';
    final prompts = preview
        ? [
            strings.tipsMilk,
            strings.tipsOnion,
            strings.tipsToast,
            strings.tipsPepper,
          ]
        : [for (final q in choices) q.prompt(strings)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showIntro) ...[
          const SizedBox(height: 4),
          const FrigoLogo(size: 42),
          const SizedBox(height: 10),
          Text(
            onSend == null ? strings.kitchenWelcome : strings.chatWelcome,
            style: AppTypography.display(41),
          ),
          if (onSend == null) ...[
            const SizedBox(height: 10),
            Text(strings.kitchenScope, style: text.bodyMedium),
          ],
          if (!shortcutsFirst) ...[
            const SizedBox(height: 12),
            Text(
              onSend == null
                  ? context.strings.quickHint
                  : preview
                  ? strings.tipsContext
                  : strings.chatContext,
              style: text.bodyLarge,
            ),
          ],
          const SizedBox(height: 18),
        ],
        Text(
          (onSend == null
                  ? context.strings.quickAnswers
                  : context.strings.tryAsking)
              .toUpperCase(),
          style: AppTypography.caption,
        ),
        const SizedBox(height: 6),
        for (final (index, prompt) in prompts.indexed) ...[
          InkWell(
            onTap: () {
              if (onSend != null) {
                onSend!(prompt);
              } else if (onPick != null) {
                onPick!(choices[index]);
              } else {
                showKitchenAnswer(context, choices[index]);
              }
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Row(
                children: [
                  Expanded(child: Text(prompt, style: text.titleMedium)),
                  const Icon(
                    Icons.arrow_forward_rounded,
                    size: 20,
                    color: AppColors.clay,
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 1),
        ],
        if (showIntro && shortcutsFirst && !shortcutsOnly) ...[
          const SizedBox(height: 16),
          starter ?? Text(strings.quickHint, style: text.bodyMedium),
        ],
      ],
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.message, this.onRetry, this.onPick, super.key});
  final ChatMessage message;
  final VoidCallback? onRetry;
  final ValueChanged<String>? onPick;
  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    if (message.quotaBlocked) return const SizedBox.shrink();
    if (message.fromUser) {
      return Align(
        alignment: AlignmentDirectional.centerEnd,
        child: Container(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width * .78,
          ),
          padding: const EdgeInsets.fromLTRB(18, 13, 18, 14),
          margin: const EdgeInsets.only(top: 10, bottom: 20),
          decoration: const BoxDecoration(
            color: AppColors.primary,
            borderRadius: BorderRadiusDirectional.only(
              topStart: Radius.circular(22),
              topEnd: Radius.circular(22),
              bottomStart: Radius.circular(22),
              bottomEnd: Radius.circular(5),
            ),
          ),
          child: Text(
            message.text,
            textDirection: contentDirection(message.text),
            style: text.bodyLarge?.copyWith(color: AppColors.onPrimary),
          ),
        ),
      );
    }
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const FrigoLogo(size: 24),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    message.local
                        ? context.strings.onDevice.toUpperCase()
                        : 'FRIGO',
                    style: AppTypography.caption,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (message.pending && !reduceMotion(context))
              const _Typing()
            else if (onPick != null && message.choices != null)
              _MealOptions(
                choices: message.choices!,
                answer: message.text,
                onPick: onPick!,
              )
            else
              SelectableText(
                message.pending
                    ? context.strings.waitingForReply
                    : message.offline
                    ? context.strings.chatUnavailable
                    : message.failed
                    ? context.strings.chatFailure
                    : message.text,
                textDirection: message.failed || message.pending
                    ? null
                    : switch (message.portion?.language) {
                        'ar' => TextDirection.rtl,
                        'en' || 'es' => TextDirection.ltr,
                        _ => contentDirection(message.text),
                      },
                style: text.bodyLarge?.copyWith(
                  height: 1.5,
                  color: message.failed ? AppColors.expired : AppColors.ink,
                ),
              ),
            if (FoodSafetyChart.forMessage(message) case final chart?)
              SafetyReferenceButton(chart),
            if (onRetry != null)
              TextButton.icon(
                onPressed: onRetry,
                icon: const Icon(CupertinoIcons.refresh, size: 17),
                label: Text(context.strings.tryAgain),
              ),
          ],
        ),
      ),
    );
  }
}

class _MealOptions extends StatelessWidget {
  const _MealOptions({
    required this.choices,
    required this.answer,
    required this.onPick,
  });
  final MealChoices choices;
  final String answer;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          choices.offer ? answer : choices.heading,
          style: Theme.of(context).textTheme.bodyLarge,
        ),
        const SizedBox(height: 10),
        if (choices.offer)
          OutlinedButton(
            onPressed: () => onPick('Yes, show me'),
            child: const Text('Show no-cook ideas'),
          )
        else
          for (var i = 0; i < choices.titles.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: OutlinedButton(
                onPressed: () => onPick(choices.pickPrompt(i)),
                child: Row(
                  children: [
                    Expanded(child: Text(choices.titles[i])),
                    const SizedBox(width: 8),
                    const Icon(CupertinoIcons.chevron_forward, size: 16),
                  ],
                ),
              ),
            ),
      ],
    );
  }
}

class _Typing extends StatefulWidget {
  const _Typing();
  @override
  State<_Typing> createState() => _TypingState();
}

class _TypingState extends State<_Typing> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 18,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, __) => Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(3, (i) {
            final t = ((_c.value + i * 0.2) % 1);
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Opacity(
                opacity: 0.3 + 0.7 * (t < 0.5 ? t * 2 : (1 - t) * 2),
                child: const CircleAvatar(
                  radius: 3,
                  backgroundColor: AppColors.textSecondary,
                ),
              ),
            );
          }),
        ),
      ),
    );
  }
}
