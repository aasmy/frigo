import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/repositories/entitlement_repository.dart';
import '../../core/providers/service_providers.dart';
import '../../core/repositories/inventory_repository.dart';
import '../../core/repositories/preferences_repository.dart';
import '../../core/repositories/recipe_repository.dart';
import '../../core/repositories/shopping_repository.dart';
import '../../core/services/ai/ai_health.dart';

@immutable
class ChatMessage {
  const ChatMessage({
    required this.fromUser,
    required this.text,
    this.pending = false,
    this.failed = false,
    this.quotaBlocked = false,
  });

  final bool fromUser;
  final String text;
  final bool pending;
  final bool failed;

  /// Rendered with an upgrade affordance rather than as a failure.
  final bool quotaBlocked;
}

/// The kitchen chat assistant. Builds a fresh context string from the current
/// inventory + preferences on every turn so answers reflect reality.
class AssistantController extends Notifier<List<ChatMessage>> {
  static const _greeting = ChatMessage(
    fromUser: false,
    text:
        "Hi — I'm Frigo. Ask me what to cook, what's expiring, what to buy, "
        "or anything about the food in your kitchen.",
  );

  static const suggestedPrompts = [
    'What can I cook tonight?',
    "What's expiring soon?",
    'What should I buy?',
    'Give me a 3-day dinner plan',
  ];

  int _conversation = 0;

  @override
  List<ChatMessage> build() {
    ref.onDispose(() => _conversation++);
    return const [_greeting];
  }

  void reset() {
    _conversation++;
    state = const [_greeting];
  }

  Future<void> send(String raw) async {
    final question = raw.trim();
    if (question.isEmpty || state.last.pending) return;

    final user = ChatMessage(fromUser: true, text: question);
    final client = ref.read(llmClientProvider);
    if (client == null) {
      state = [
        ...state,
        user,
        const ChatMessage(
          fromUser: false,
          failed: true,
          text: 'Chat is unavailable in on-device mode.',
        ),
      ];
      return;
    }

    if (!ref.read(entitlementProvider).rolled().canAskAssistant) {
      state = [
        ...state,
        user,
        const ChatMessage(
          fromUser: false,
          quotaBlocked: true,
          text:
              "That's today's free replies. They reset tomorrow, or Frigo "
              'Pro makes them unlimited.',
        ),
      ];
      return;
    }

    final conversation = _conversation;
    final history = _history();
    final retry =
        state.length >= 3 &&
        state.last.failed &&
        state[state.length - 2].text == question;
    final turns = [...(retry ? state.take(state.length - 2) : state), user];
    state = [
      ...turns,
      const ChatMessage(fromUser: false, text: '', pending: true),
    ];

    final String reply;
    try {
      reply = (await client.generateText(
        prompt: question,
        systemInstruction: _system(_kitchenContext()),
        history: history,
        timeout: const Duration(seconds: 40),
      )).trim();
      if (reply.isEmpty) throw const FormatException('Empty reply.');
    } catch (e) {
      if (conversation != _conversation) return;
      AiHealth.instance.recordFailure(AiTask.assistant, e);
      state = [
        ...turns,
        const ChatMessage(
          fromUser: false,
          failed: true,
          text:
              "I couldn't reach the assistant. Try again in a moment. "
              "This didn't count toward your daily replies.",
        ),
      ];
      return;
    }

    if (conversation != _conversation) return;
    ref.read(entitlementProvider.notifier).consumeAssistantReply();
    AiHealth.instance.recordSuccess(AiTask.assistant);
    state = [...turns, ChatMessage(fromUser: false, text: reply)];
  }

  // Leave both sides of failed or blocked turns out of the next request.
  List<Map<String, String>> _history() {
    final history = <Map<String, String>>[];
    for (var i = 2; i < state.length; i += 2) {
      final answer = state[i];
      if (answer.failed || answer.quotaBlocked || answer.pending) continue;
      history.add({'role': 'user', 'text': state[i - 1].text});
      history.add({'role': 'model', 'text': answer.text});
    }
    return history;
  }

  String _system(String context) => '''
You are Frigo, a warm, practical kitchen assistant living inside a food-inventory
app. Keep answers short and useful (a few sentences or a tight list). When asked
what to cook, give 1–3 concrete ideas that mostly use what the user already has,
and say which key items are missing. Respect the user's diet and allergies.
Never invent inventory the user doesn't have. If the user has almost nothing,
say so and suggest what to buy.

CURRENT KITCHEN
$context''';

  String _kitchenContext() {
    final inv = ref.read(inventoryProvider);
    final prefs = ref.read(preferencesProvider);
    final shopping = ref.read(shoppingListProvider);
    final history = ref.read(recipeHistoryProvider);

    final b = StringBuffer();
    b.writeln(
      'Diet: ${prefs.diet.label}. '
      'Avoids: ${prefs.excludedIngredients.isEmpty ? 'nothing' : prefs.excludedIngredients.join(', ')}. '
      'Max cooking time: ${prefs.maxCookingTime.label}.',
    );
    if (inv.isEmpty) {
      b.writeln('Inventory: empty.');
    } else {
      b.writeln('Inventory (item — qty — freshness):');
      for (final i in inv.take(40)) {
        final days = i.daysUntilExpiration;
        final fresh = i.storageLocation.name == 'freezer'
            ? 'frozen'
            : days == null
            ? 'no date'
            : days < 0
            ? 'past its best'
            : days == 0
            ? 'use today'
            : '$days days left';
        b.writeln('- ${i.displayName} — ${i.quantityLabel} — $fresh');
      }
    }
    final need = shopping
        .where((e) => !e.completed)
        .map((e) => e.name)
        .toList();
    if (need.isNotEmpty) b.writeln('Shopping list: ${need.join(', ')}.');
    final cooked = history.take(5).map((e) => e.recipeName).toList();
    if (cooked.isNotEmpty) b.writeln('Recently cooked: ${cooked.join(', ')}.');
    return b.toString().trim();
  }
}

final assistantProvider =
    NotifierProvider<AssistantController, List<ChatMessage>>(
      AssistantController.new,
    );
