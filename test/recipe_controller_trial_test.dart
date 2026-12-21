import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/core/models/enums.dart';
import 'package:pantry_ai/core/models/inventory_item.dart';
import 'package:pantry_ai/core/models/user_preferences.dart';
import 'package:pantry_ai/core/providers/service_providers.dart';
import 'package:pantry_ai/core/repositories/entitlement_repository.dart';
import 'package:pantry_ai/core/repositories/inventory_repository.dart';
import 'package:pantry_ai/core/repositories/preferences_repository.dart';
import 'package:pantry_ai/core/services/local_store.dart';
import 'package:pantry_ai/features/assistant/assistant_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../routing/recipe_controller_trial.dart';
import '../routing/recipe_vote.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ProviderContainer container;
  late AssistantController chat;
  ChatMessage last() => container.read(assistantProvider).last;
  Future<void> ask(String text) => chat.send(text, localHelp: 'fallback');

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final store = LocalStore(await SharedPreferences.getInstance());
    // A synthetic vote tests the contract without any fitted table.
    final vote = RecipeVote.decode(
      jsonEncode({
        'version': 1,
        'scale': 0.1,
        'threshold': 0.8,
        'words':
            'i want to understand the way you make at home how my do cook with'
                .split(' '),
        'weights': {'make': 90, 'cook': 90},
      }),
    );
    container = ProviderContainer(
      overrides: [
        localStoreProvider.overrideWithValue(store),
        llmClientProvider.overrideWithValue(null),
        assistantProvider.overrideWith(() => RecipeControllerTrial(vote)),
      ],
    );
    addTearDown(container.dispose);
    chat = container.read(assistantProvider.notifier);
  });
  const curry = 'I want to understand the way you make chicken curry at home.';
  const soup = 'I want to understand the way you make tomato soup at home.';
  test(
    'a trial answer uses current groceries and keeps a normal chat',
    () async {
      final inventory = container.read(inventoryProvider.notifier);
      final now = DateTime.now();
      final onion = InventoryItem(
        id: 'test',
        name: 'Onion',
        quantity: 1,
        unit: 'piece',
        category: FoodCategory.values.first,
        storageLocation: StorageLocation.fridge,
        purchaseDate: now,
        packageDate: now.add(const Duration(days: 5)),
      );
      inventory.addItem(onion);
      await ask(curry);
      expect(last().text, contains('In your kitchen · onion'));
      expect(container.read(assistantProvider).first.text, curry);
      expect(last().meal?.shown.single, 'chat-chicken-curry');
      inventory.removeItem(onion.id);
      await ask(soup);
      expect(last().meal?.shown.single, 'chat-tomato-soup');
      expect(last().text, isNot(contains('In your kitchen · onion')));
      await ask('Can I get the ingredients again?');
      expect(last().text, contains('tomatoes'));
      expect(last().text, isNot(contains('chicken breast')));
      expect(container.read(assistantProvider), hasLength(6));
      expect(container.read(entitlementProvider).assistantRepliesUsed, 0);
      chat.reset();
      inventory.addItem(
        onion.copyWith(packageDate: now.subtract(const Duration(days: 1))),
      );
      await ask(curry);
      expect(last().meal, isNull);
    },
  );

  test('saved preferences and prior risks veto a trial proposal', () async {
    final prefs = container.read(preferencesProvider.notifier);
    await ask(curry);
    expect(last().meal?.shown.single, 'chat-chicken-curry');
    for (final settings in [
      const UserPreferences(diet: DietPreference.vegan),
      const UserPreferences(excludedIngredients: ['chicken']),
      const UserPreferences(maxCookingTime: MaxCookingTime.under15),
    ]) {
      chat.reset();
      prefs.update((_) => settings);
      await ask(curry);
      expect(last().meal, isNull);
    }
    prefs.reset();
    for (final prior in [
      'I have a severe dairy allergy.',
      'The chicken was on the counter all night.',
      'How many calories are in a raw banana?',
      'I need a vegan dinner suggestion.',
    ]) {
      chat.reset();
      await ask(prior);
      await ask(curry);
      expect(last().meal, isNull, reason: prior);
    }
    expect(container.read(entitlementProvider).assistantRepliesUsed, 0);
  });
}
