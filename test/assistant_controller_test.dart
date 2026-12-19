import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pantry_ai/core/config/app_config.dart';
import 'package:pantry_ai/core/config/demo_data.dart';
import 'package:pantry_ai/core/repositories/preferences_repository.dart';
import 'package:pantry_ai/core/repositories/recipe_repository.dart';
import 'package:pantry_ai/core/models/entitlements.dart';
import 'package:pantry_ai/core/models/enums.dart';
import 'package:pantry_ai/core/models/inventory_item.dart';
import 'package:pantry_ai/core/models/user_preferences.dart';
import 'package:pantry_ai/core/repositories/inventory_repository.dart';
import 'package:pantry_ai/core/repositories/shopping_repository.dart';
import 'package:pantry_ai/core/providers/service_providers.dart';
import 'package:pantry_ai/core/repositories/entitlement_repository.dart';
import 'package:pantry_ai/core/services/ai/llm_client.dart';
import 'package:pantry_ai/core/services/ai/proxy_client.dart';
import 'package:pantry_ai/core/services/frigo_api.dart';
import 'package:pantry_ai/core/services/local_store.dart';
import 'package:pantry_ai/features/assistant/assistant_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ProviderContainer container;
  late AssistantController chat;
  late List<Map<String, dynamic>> requests;
  late Future<http.Response> Function(String prompt) reply;
  int used() => container.read(entitlementProvider).assistantRepliesUsed;
  ChatMessage last() => container.read(assistantProvider).last;
  http.Response ok(String text) =>
      http.Response(jsonEncode({'text': text}), 200);

  Future<void> setup({bool online = true, int spent = 0}) async {
    SharedPreferences.setMockInitialValues({});
    final store = LocalStore(await SharedPreferences.getInstance());
    await store.writeMap(
      LocalStore.kEntitlements,
      Entitlements(
        assistantRepliesUsed: spent,
        assistantDay: DateTime.now(),
      ).toJson(),
    );
    requests = [];
    reply = (question) async => ok('answer');
    final api = FrigoApi(
      Uri.parse('https://example.org'),
      'install',
      MockClient((request) {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        requests.add(body);
        return reply(body['prompt'] as String);
      }),
    );
    container = ProviderContainer(
      overrides: [
        localStoreProvider.overrideWithValue(store),
        llmClientProvider.overrideWithValue(
          online ? ProxyClient(api, AiProvider.gemini) : null,
        ),
      ],
    );
    addTearDown(container.dispose);
    chat = container.read(assistantProvider.notifier);
  }

  test(
    'local dinners respect dates and preferences even with no replies left',
    () async {
      const limit = AppConfig.freeAssistantRepliesPerDay;
      await setup(spent: limit);
      final kitchen = container.read(inventoryProvider.notifier);
      expect(container.read(dinnerPlanProvider), isEmpty);
      final chicken = DemoData.inventory().first.copyWith(
        normalizedName: 'Chicken breast',
        manualStatus: FreshnessStatus.expired,
      );
      kitchen.addItem(chicken);
      expect(container.read(dinnerPlanProvider), isEmpty);
      kitchen.updateItem(chicken.copyWith(manualStatus: FreshnessStatus.fresh));
      expect(container.read(dinnerPlanProvider), hasLength(2));
      kitchen.addItem(
        DemoData.inventory().first.copyWith(
          normalizedName: 'Chicken thighs',
          manualStatus: FreshnessStatus.fresh,
        ),
      );
      final meals = container.read(dinnerPlanProvider);
      expect(meals.map((r) => r.id).toSet(), hasLength(3));
      container
          .read(preferencesProvider.notifier)
          .update((p) => p.copyWith(diet: DietPreference.vegan));
      expect(container.read(dinnerPlanProvider), isEmpty);
      expect(requests, isEmpty);
      expect(used(), limit);
    },
  );

  test(
    'shopping answers separate suggestions and drop checked items',
    () async {
      await setup(online: false);
      final list = container.read(shoppingListProvider.notifier);
      list.addSuggestion('Limes', 'Low stock');
      list.addNeed('Milk', quantity: 2, unit: 'L');
      final milk = container.read(openShoppingItemsProvider).single;
      expect(milk.name, 'Milk');
      expect(container.read(shoppingIdeasProvider), ['Limes']);
      list.toggleComplete(milk.id);
      expect(container.read(openShoppingItemsProvider), isEmpty);
      expect(container.read(shoppingIdeasProvider), ['Limes']);
      expect(used(), 0);
    },
  );

  test(
    'shopping context includes only open needs with their measures',
    () async {
      await setup();
      final shopping = container.read(shoppingListProvider.notifier);
      shopping.addNeed('Milk');
      shopping.toggleComplete(container.read(shoppingListProvider).single.id);
      shopping.addSuggestion('Cheese', 'Low stock');
      await chat.send('Anything to buy?');
      expect(requests.single['system'], isNot(contains('Shopping list:')));
      shopping.addNeed('Vanilla', recipeMeasure: '½ tsp');
      shopping.addNeed('Zucchini', quantity: 0.125, unit: 'kg');
      shopping.addNeed('Salt');
      await chat.send('What is on the list now?');
      final context = requests.last['system'];
      expect(
        context,
        contains('Shopping list: Salt, Zucchini (0.125 kg), Vanilla (½ tsp).'),
      );
      expect(context, isNot(contains('Milk')));
      expect(context, isNot(contains('Cheese')));
    },
  );

  test(
    'dinner uses only current stock, even after an earlier answer',
    () async {
      await setup();
      final kitchen = container.read(inventoryProvider.notifier);
      final now = DateTime.now();
      final past = DateTime(now.year, now.month, now.day - 1);
      final chicken = InventoryItem(
        id: '1',
        name: 'Chicken',
        category: FoodCategory.meat,
        quantity: 1,
        unit: 'kg',
        storageLocation: StorageLocation.fridge,
        purchaseDate: past,
        estimatedExpirationDate: now,
      );
      kitchen.addItem(chicken);
      await chat.send('Dinner?');
      expect(
        requests.single['system'],
        contains('Chicken — 1 kg — estimate today'),
      );
      kitchen.updateItem(chicken.copyWith(packageDate: past));
      await chat.send('What about lunch?');
      expect(requests.last['system'], contains('Inventory: empty.'));
      expect(requests.last['system'], isNot(contains('Chicken')));
    },
  );

  test(
    'expired items do not crowd out current dates or frozen stock',
    () async {
      await setup();
      final kitchen = container.read(inventoryProvider.notifier);
      final now = DateTime.now();
      final past = DateTime(now.year, now.month, now.day - 1);
      InventoryItem item(String name) => InventoryItem(
        id: name,
        name: name,
        category: FoodCategory.produce,
        quantity: 1,
        unit: 'bag',
        storageLocation: StorageLocation.fridge,
        purchaseDate: past,
        estimatedExpirationDate: past,
      );
      kitchen.addItem(
        item('Peas').copyWith(storageLocation: StorageLocation.freezer),
      );
      kitchen.addItem(item('Beans').copyWith(packageDate: now));
      for (var i = 0; i < 40; i++) {
        kitchen.addItem(item('Spinach $i'));
      }
      await chat.send('Dinner?');
      final context = requests.single['system'];
      expect(context, isNot(contains('Spinach')));
      expect(context, contains('Peas — 1 bag — frozen'));
      expect(context, contains('Beans — 1 bag — package date today'));
    },
  );

  test(
    'one successful reply spends the last allowance and blocks the next request',
    () async {
      const limit = AppConfig.freeAssistantRepliesPerDay;
      await setup(spent: limit - 1);
      await chat.send('  ');
      await chat.send('Dinner?');
      expect(used(), limit);
      expect(last().text, 'answer');
      await chat.send('Lunch?');
      expect(last().quotaBlocked, isTrue);
      expect(requests, hasLength(1));
      expect(used(), limit);
    },
  );

  test(
    'the language hint follows the app while questions stay unchanged',
    () async {
      await setup();
      expect(container.read(assistantProvider), isEmpty);
      await chat.send('أرز؟', language: 'ar');
      expect(requests.last['system'], contains('Arabic'));
      expect(requests.last['prompt'], 'أرز؟');
      await chat.send('¿Y mañana?', language: 'es');
      expect(requests.last['system'], contains('Spanish'));
      expect(requests.last['history'], [
        {'role': 'user', 'text': 'أرز؟'},
        {'role': 'model', 'text': 'answer'},
      ]);
      chat.reset();
      expect(container.read(assistantProvider), isEmpty);
    },
  );
  test(
    'an incomplete reply stays out of history and does not use quota',
    () async {
      await setup();
      reply = (_) async =>
          http.Response('{"text":"Add the","complete":false}', 200);
      await chat.send('First step?');
      expect(last().failed, isTrue);
      expect(last().text, isEmpty);
      expect(used(), 0);
      reply = (_) async => ok('Dice the cucumber.');
      await chat.send('First step?');
      expect(requests.last['history'], isEmpty);
      expect(container.read(assistantProvider), hasLength(2));
      expect(last().text, 'Dice the cucumber.');
      expect(used(), 1);
    },
  );

  test('offline chat spends nothing', () async {
    await setup(online: false);
    await chat.send('Dinner?');
    expect(last().failed, isTrue);
    expect(used(), 0);
    expect(requests, isEmpty);
  });

  test(
    'failed questions stay out of later requests and cost no replies',
    () async {
      await setup();
      reply = (prompt) async => switch (prompt) {
        'failed' => http.Response('{}', 503),
        'empty' => ok(' '),
        _ => ok('answer'),
      };
      await chat.send('lunch');
      await chat.send('failed');
      expect(last().failed, isTrue);
      await chat.send('empty');
      expect(last().failed, isTrue);
      expect(used(), 1);
      await chat.send('dinner');
      expect(used(), 2);
      expect(requests.last['history'], [
        {'role': 'user', 'text': 'lunch'},
        {'role': 'model', 'text': 'answer'},
      ]);
    },
  );

  test(
    'retry replaces a failed turn and spends only the delivered reply',
    () async {
      await setup();
      reply = (_) async => http.Response('{}', 503);
      await chat.send('lunch');
      await chat.send('lunch');
      expect(container.read(assistantProvider), hasLength(2));
      expect(used(), 0);
      reply = (_) async => ok('soup');
      await chat.send(' lunch ');
      expect(container.read(assistantProvider), hasLength(2));
      expect(last().text, 'soup');
      expect(used(), 1);
    },
  );

  test('only one pending question is sent and charged', () async {
    await setup();
    final delayed = Completer<http.Response>();
    reply = (_) => delayed.future;
    final first = chat.send('lunch');
    await chat.send('second');
    expect(last().pending, isTrue);
    expect(used(), 0);
    delayed.complete(ok('soup'));
    await first;
    expect(requests, hasLength(1));
    expect(last().text, 'soup');
    expect(used(), 1);
  });

  for (final status in [200, 503]) {
    test('reset ignores a late $status response in the next chat', () async {
      await setup();
      final delayed = Completer<http.Response>();
      reply = (prompt) async =>
          prompt == 'old' ? await delayed.future : ok('current');
      final first = chat.send('old');
      chat.reset();
      await chat.send('new');
      delayed.complete(http.Response('{"text":"old"}', status));
      await first;
      expect(last().text, 'current');
      expect(container.read(assistantProvider), hasLength(2));
      expect(used(), 1);
    });
  }
}
