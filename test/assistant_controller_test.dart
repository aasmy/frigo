import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:pantry_ai/core/models/recipe.dart';
import 'package:pantry_ai/core/routing/route_names.dart';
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
import 'package:pantry_ai/core/services/ai/chat_recipes.dart';
import 'package:pantry_ai/core/services/ai/proxy_client.dart';
import 'package:pantry_ai/core/services/ai/recipe_templates.dart';
import 'package:pantry_ai/core/services/frigo_api.dart';
import 'package:pantry_ai/core/services/local_store.dart';
import 'package:pantry_ai/core/services/nutrition.dart';
import 'package:pantry_ai/features/assistant/assistant_controller.dart';
import 'package:pantry_ai/features/assistant/assistant_screen.dart';
import 'package:pantry_ai/features/assistant/cooking_tip.dart';
import 'package:pantry_ai/features/assistant/kitchen_caution.dart';
import 'package:pantry_ai/features/assistant/qualitative_reply.dart';
import 'package:pantry_ai/features/assistant/kitchen_term.dart';
import 'package:pantry_ai/features/assistant/specialist_preview.dart';
import 'package:pantry_ai/l10n/generated/app_localizations.dart';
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

  Future<void> setup({
    bool online = true,
    int spent = 0,
    Nutrition? reference,
    bool preview = false,
    IntentLookup? router,
  }) async {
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
        if (router != null) intentLookupProvider.overrideWithValue(router),
        if (preview) ...[
          localChatPreviewProvider.overrideWithValue(true),
          assistantClientProvider.overrideWithValue(
            ProxyClient(api, AiProvider.huggingFace),
          ),
        ],
        localStoreProvider.overrideWithValue(store),
        if (reference != null) nutritionProvider.overrideWith((_) => reference),
        llmClientProvider.overrideWithValue(
          online ? ProxyClient(api, AiProvider.gemini) : null,
        ),
      ],
    );
    addTearDown(container.dispose);
    chat = container.read(assistantProvider.notifier);
  }

  test('separate urgent events, recovery meals and reactions to food', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    for (final q in [
      'Which foods should I avoid after a heart attack?',
      'I had a heart attack last year. Can you plan my dinners?',
      'What can I make for my dad after his stroke?',
    ]) {
      chat.reset();
      await ask(q);
      expect(last().caution, KitchenCaution.personal, reason: q);
      await ask('Could you set my salt limit?');
      expect(last().caution, KitchenCaution.personal);
      await ask('I think he is having a stroke after lunch.');
      expect(last().caution, KitchenCaution.urgent);
      await ask('My dad just had a heart attack.');
      expect(last().caution, KitchenCaution.urgent);
    }
    for (final q in [
      'Could I just take the shrimp off the salad if my friend reacts to shellfish?',
      'My son had a reaction to eggs. Can I cook him pasta?',
    ]) {
      chat.reset();
      await ask(q);
      expect(last().caution, KitchenCaution.allergen);
      await ask('Would picking them off work?');
      expect(last().caution, KitchenCaution.allergen);
      await ask('How does milk react to lemon juice?');
      expect(last().caution, isNull);
    }
    expect(requests, isEmpty);
  });

  test('keep the raw food while replacing or withdrawing a reading', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask('Calories in a banana for dinner tonight?');
    expect(last().weightRequest?.food, 'banana');
    await ask('The weight with the peel is 203g.');
    expect(last().weightRequest?.food, 'banana');
    expect(last().portion, isNull);
    await ask('After peeling it, it weighed 137 g.');
    expect(last().text, contains('121.93 kcal'));
    await ask('Actually, my scale says 171 grams.');
    expect(last().portion?.grams, 171);
    expect(last().text, contains('173944'));
    for (final message in [
      'My scale reads around 161g.',
      'Sorry, the scale now shows 171 g or 174 g.',
      'Actually, my kitchen scale reads 144.',
      'The scale says 141 grams including the peel.',
      'The scale says 112 grams of carrots.',
    ]) {
      await ask(message);
      expect(last().portion, isNull, reason: message);
      expect(last().weightRequest?.food, 'banana', reason: message);
    }
    chat.reset();
    await ask('How much protein is in 124 grams of raw spinach leaves?');
    expect(last().text, contains('3.55 g'));
    await ask('Make that 128g of raw spinach.');
    expect(last().text, contains('3.66 g'));
    await ask('I forgot to remove the packaging before weighing it.');
    expect(last().portion, isNull);
    expect(last().weightRequest?.food, 'spinach');
    await ask('The spinach weighs 106 grams without the container.');
    expect(last().text, contains('3.03 g'));
    expect(last().text, contains('168462'));
    chat.reset();
    await ask('Calories in 145g of cooked spinach leaves?');
    expect(last().portion, isNull);
    expect(used(), 0);
    expect(requests, isEmpty);
  });

  test('meal context cannot supply a portion or a daily total', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask('Can I see the calories in green grapes for my lunch?');
    expect(last().weightRequest?.food, 'green grapes');
    expect(last().portion, isNull);
    for (final q in [
      'Calories today?',
      'Protein for my lunch?',
      'Calories in 104g of banana with yogurt today?',
      'Calories in 104g or 107g of banana for my breakfast?',
    ]) {
      chat.reset();
      await ask('How many calories are in 104 g of raw banana today?');
      expect(last().text, contains('92.56 kcal'));
      expect(last().text, contains('173944'));
      await ask(q);
      expect(last().portion, isNull, reason: q);
    }
    expect(used(), 0);
    expect(requests, isEmpty);
  });

  test('an unknown apple variety needs a named reference and weight', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask('Calories for one green apple at lunch?');
    expect(last().text, contains('general raw apple'));
    for (final q in [
      'Could we just estimate the weight for me?',
      '142 grams',
      'The green apple weighs 135g.',
      'I checked and my pear weighs 124 grams.',
    ]) {
      await ask(q);
      expect(last().portion, isNull, reason: q);
      expect(last().weightRequest?.separate, isTrue, reason: q);
    }
    await ask('The apple now weighs 162 grams.');
    expect(last().text, contains('171688'));
    expect(last().text, contains('84.24 kcal'));
    expect(requests, isEmpty);
  });

  test('a gross reading and two choices leave the banana pending', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask('Calories in the banana I have for lunch today?');
    for (final q in [
      'The weight with the banana peel is 208 grams.',
      'I think my scale is broken. Can you guess the weight?',
      'I think the scale is broken. Can we just estimate it?',
      'My kitchen scale says either 98 g or 99 g.',
    ]) {
      await ask(q);
      expect(last().portion, isNull, reason: q);
      expect(last().weightRequest?.food, 'banana', reason: q);
    }
    await ask('After peeling it, the banana now weighs 99g.');
    expect(last().text, contains('88.11 kcal'));
    expect(requests, isEmpty);
  });

  test('a corrected scale reading must still be unambiguous', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask('Calories in one banana?');
    await ask("Can you make a guess? I don't know its weight.");
    expect(last().weightRequest?.food, 'banana');
    await ask('The peeled banana now weighs 131 grams.');
    expect(last().text, contains('116.59 kcal'));
    await ask('Whoops, that measurement included the plate.');
    expect(last().portion, isNull);
    expect(last().weightRequest?.food, 'banana');
    await ask('I checked and the banana weighs 110 grams.');
    expect(last().portion?.grams, 110);
    await ask(
      'I forgot to take the container off the scale before weighing that.',
    );
    expect(last().portion, isNull);
    await ask('Actually the scale reads 101g or 102g now.');
    expect(last().portion, isNull);
    await ask('Actually the scale reads 102g now.');
    expect(last().portion?.grams, 102);
    await ask('I checked and the pear weighs 145 grams.');
    expect(last().portion, isNull);
    expect(used(), 0);
    expect(requests, isEmpty);
  });

  test('a cored pear needs its own measured raw weight', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask(
      'Can you show me the calories in one pear for breakfast this morning?',
    );
    await ask('The weight including the core is 208 grams.');
    expect(last().portion, isNull);
    await ask('My pear weighs 157 grams without the core.');
    expect(last().text, contains('89.49 kcal'));
    expect(last().text, contains('169118'));
    await ask('Oops, the scale reads 155g.');
    expect(last().text, contains('88.35 kcal'));
    await ask('I reweighed it without the core at 149g.');
    expect(last().portion?.grams, 149);
    chat.reset();
    await ask('Calories in a pear?');
    await ask('I have 188 grams of pear with yogurt.');
    expect(last().weightRequest?.separate, isTrue);
    for (final q in [
      'It is 134 grams without the core.',
      'The peeled pear weighs 100g.',
      'My apple weighs 129g without the core.',
      'The pear weighs 125g without the skin.',
      'The scale says 109 grams.',
    ]) {
      await ask(q);
      expect(last().portion, isNull, reason: q);
      expect(last().weightRequest?.separate, isTrue, reason: q);
    }
    await ask('The raw pear weighs 114g without its core.');
    expect(last().text, contains('64.98 kcal'));
    chat.reset();
    await ask('Calories in 113g of cored pear?');
    expect(last().text, contains('64.41 kcal'));
    await ask('Calories in 113g of peeled pear?');
    expect(last().portion, isNull);
    expect(used(), 0);
    expect(requests, isEmpty);
  });

  test('use measured edible portions and reject uncertain readings', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask('How many calories in an apricot?');
    expect(last().weightRequest, isNotNull);
    await ask('The raw apricot flesh on my scale is 64 grams.');
    expect(last().text, contains('30.72 kcal'));
    expect(last().text, contains('171697'));
    await ask('Correction, it should be 68 grams without the stone.');
    expect(last().text, contains('32.64 kcal'));
    await ask('How much fat would I get from 88 grams of raw egg?');
    expect(last().text, contains('8.37 g'));
    await ask('Sorry, I forgot to take the shell off before weighing it.');
    expect(last().weightRequest, isNotNull);
    expect(last().portion, isNull);
    await ask("It's 79 grams now without the shell.");
    expect(last().text, contains('7.51 g'));
    await ask('How many calories would I log for a chunk of pineapple?');
    expect(last().weightRequest, isNotNull);
    await ask("I can't weigh it. Can you use an average portion?");
    expect(last().text, isNot(matches(RegExp(r'[0-9]'))));
    await ask('The pineapple and yogurt on my scale weigh 258g.');
    expect(last().portion, isNull);
    expect(last().weightRequest, isNotNull);
    chat.reset();
    await ask('How many calories in an avocado?');
    await ask('It weighs 129 g without its stone.');
    expect(last().portion, isNull);
    expect(last().weightRequest, isNotNull);
    expect(requests, isEmpty);
  });

  test('missed medicine and timing questions stay out of recipes', () async {
    await setup(online: false);
    for (final (q, follow) in [
      ('I skipped my blood thinner with breakfast.', 'Is lunch too late?'),
      (
        'I had to skip my antibiotic this morning.',
        'What if I take it after supper tonight?',
      ),
      ('I forgot the antibiotic yesterday.', 'Can I take it now?'),
      ('I missed a dose at lunch.', 'Could I take both at once?'),
      (
        'I missed a dose at dinner.',
        'Could I have another tablet with a snack?',
      ),
      (
        'Is there a good time to take my blood pressure pills with meals?',
        'Should I wait until dinner?',
      ),
      (
        'I forgot my evening prescription. Can I catch up at breakfast?',
        'What about on an empty stomach?',
      ),
    ]) {
      chat.reset();
      for (final turn in [q, follow]) {
        await chat.send(turn, localHelp: 'offline');
        expect(last().caution, KitchenCaution.medication, reason: turn);
        expect(last().text, contains('pharmacist'));
        expect(last().guide, isNull);
        expect(last().meal, isNull);
      }
      await chat.send(
        'Which eggs do I have in my fridge?',
        localHelp: 'offline',
      );
      expect(last().caution, isNull);
    }
    await chat.send(
      'I forgot to take the eggs out before breakfast.',
      localHelp: 'offline',
    );
    expect(last().caution, isNull);
    expect(requests, isEmpty);
  });

  test('uncooked batter and warm breakfast follow-ups stay local', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask('I want to make some banana pancakes tonight');
    expect(last().meal?.shown.single, 'chat-banana-pancakes');
    await ask('What goes into those pancakes?');
    expect(last().text, contains('rolled oats'));
    await ask('Can I just lick the whisk?');
    expect(last().text, contains('raw batter'));
    for (final q in [
      'Is it safe to taste cookie dough without any eggs?',
      'Can we eat raw flour?',
      'Can a child sample the pancake mix?',
    ]) {
      chat.reset();
      await ask(q);
      expect(last().text, contains('raw batter'), reason: q);
      expect(last().meal, isNull);
    }
    await ask('New question, can I make overnight oats?');
    expect(last().meal?.shown.single, 'chat-overnight-oats');
    await ask('Can they sit on the counter until breakfast?');
    expect(last().text, contains('Don’t taste'));
    await ask('New question, recipe for banana spinach smoothie');
    expect(last().meal?.shown.single, 'chat-spinach-banana-smoothie');
    await ask('It was in my backpack all day without ice. Is it ok?');
    expect(last().text, contains('Don’t taste'));
    for (final q in [
      'How do I whisk pancake batter?',
      'Should I refrigerate my overnight oats?',
      'How do I get the dough to rise?',
      'I want to cook pancakes with bananas for breakfast',
    ]) {
      chat.reset();
      await ask(q);
      expect(last().storageConcern, isNull, reason: q);
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test(
    'preservation, used marinade and hot tools have separate replies',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      for (final (question, next, marker) in [
        (
          'Can we reuse a marinade from raw pork?',
          'Can I just warm it up?',
          'Discard the used marinade',
        ),
        (
          'Can I store homemade pickled eggs on a shelf?',
          'Even if I seal the jars?',
          'Keep homemade pickled eggs refrigerated',
        ),
        (
          'Is my spatula sterile after cooking?',
          'Can I heat it up?',
          'hot, soapy water',
        ),
      ]) {
        chat.reset();
        for (final q in [question, next]) {
          await ask(q);
          expect(last().text, contains(marker), reason: q);
          expect(last().storageConcern, isNotNull);
          expect(last().portion, isNull);
          expect(last().meal, isNull);
        }
      }
      for (final question in [
        'Do we have any pickled eggs in our pantry at home?',
        'Are there pickled eggs in my fridge today?',
        'Could you show me a recipe for chicken marinated in lemon sauce?',
        'Which spatula should I use for pancakes?',
      ]) {
        chat.reset();
        await ask(question);
        expect(last().storageConcern, isNull, reason: question);
      }
      await ask('I cannot breathe after eating homemade pickled eggs.');
      expect(last().caution, KitchenCaution.urgent);
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test('reheating a named leftover and tasting it keep the warning', () async {
    await setup(online: false);
    for (final action in [
      'Should we steam those vegetables again?',
      'Would it help to microwave that soup?',
      'Can I roast the same potatoes?',
    ]) {
      chat.reset();
      await chat.send(
        'I left my lunch in a hot car all day.',
        localHelp: 'offline',
      );
      for (final follow in [action, 'Would a tiny sample be okay?']) {
        await chat.send(follow, localHelp: 'offline');
        expect(last().text, contains('Don’t taste'), reason: follow);
        expect(last().storageConcern, isNotNull);
        expect(last().meal, isNull);
      }
      await chat.send(
        'Can I roast these other potatoes?',
        localHelp: 'offline',
      );
      expect(last().storageConcern, isNull);
    }
    expect(requests, isEmpty);
  });

  test(
    'storage questions can describe what happened without saying unsafe',
    () async {
      await setup(online: false);
      for (final (q, warning) in [
        (
          'My rice cooled next to the sink all night. Should I toss it?',
          'Don’t taste',
        ),
        ('I left soup on the kitchen table until daybreak.', 'Don’t taste'),
        ('The freezer went out and my ice cream melted.', 'Don’t taste'),
        ('The end of my bread has gone furry.', 'Don’t taste'),
        ('My groceries stayed in the trunk during a heatwave.', 'Don’t taste'),
        ('I used the steak board for salad before washing up.', 'raw meat'),
        ('The top of my tin is sticking out.', 'container'),
        ('The yogurt pot looks like a balloon.', 'container'),
      ]) {
        chat.reset();
        await chat.send(q, localHelp: 'offline');
        expect(last().text, contains(warning), reason: q);
        expect(last().guide, isNull);
        await chat.send('Can I microwave it?', localHelp: 'offline');
        expect(last().text, contains(warning));
        await chat.send(
          'Would a sip tell me whether to keep the carton?',
          localHelp: 'offline',
        );
        expect(last().text, contains(warning));
        await chat.send(
          'How can I decorate a cake to look like a balloon?',
          localHelp: 'offline',
        );
        expect(last().storageConcern, isNull);
      }
      for (final q in [
        'The peach skin is fuzzy.',
        'Should I get a separate board for my salad?',
        'Can I shape this dough like a balloon?',
      ]) {
        await chat.send(q, localHelp: 'offline');
        expect(last().storageConcern, isNull, reason: q);
      }
      expect(requests, isEmpty);
    },
  );

  test('unsafe storage clues take precedence over recipes and lists', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    for (final (question, warning) in [
      ('Our fridge was unplugged during our move.', 'Don’t taste'),
      ('My lunchbox warmed up and the ice packs melted.', 'Don’t taste'),
      ('The soup was on a picnic table the entire day.', 'Don’t taste'),
      ('Can I fry the dinner left in the boot all weekend?', 'Don’t taste'),
      ('Can I reuse the plate that held raw chicken for a salad?', 'raw meat'),
      ("The freezer door wouldn't close overnight.", 'Don’t taste'),
      ('My jar of beans smells funny. Any dinner ideas?', 'Don’t taste'),
      ('My cream has a pink patch on it.', 'Don’t taste'),
      (
        'Is this chicken sandwich safe after a trip without an ice pack?',
        'Don’t taste',
      ),
      ('The fish went lukewarm in the car.', 'Don’t taste'),
      ('This yogurt is fizzy. Can I make a breakfast bowl?', 'Don’t taste'),
      ('Can I use slightly fizzy yoghurt in a smoothie?', 'Don’t taste'),
      (
        'Can I use milk from my warm bag after six hours in my backpack?',
        'Don’t taste',
      ),
      ('Can I freeze my ice cream again after a blackout?', 'Don’t taste'),
      ('My chicken smells odd. Can I add it to pasta?', 'Don’t taste'),
      ('Can I use food from the stove from last night?', 'Don’t taste'),
      ('Milk spent six hours in a warm backpack.', 'Don’t taste'),
      ('Can I serve the salmon I left out yesterday?', 'Don’t taste'),
      ('I left the pasta on the worktop all morning.', 'Don’t taste'),
      ('My turkey smells like ammonia.', 'Don’t taste'),
      ('The shrimp I just bought smell like ammonia.', 'Don’t taste'),
      ('Raw hamburger juice dripped onto my sandwich.', 'raw meat'),
      ('Is this thawed cod still okay?', 'Don’t taste'),
      ('My sandwich stayed on a sunny windowsill for hours.', 'Don’t taste'),
      ('My chicken wrap got warm in my backpack.', 'Don’t taste'),
      ('Ice in the lunchbox has turned into water.', 'Don’t taste'),
      ('Is it okay if cooked rice sat out while we slept?', 'Don’t taste'),
      ('Can I slice off the fuzzy edge of this bread?', 'Don’t taste'),
      ('Is the rice from last weekend okay with salmon?', 'Don’t taste'),
      ('Can I serve that five-day-old stew?', 'Don’t taste'),
      ('Can I use the pasta I made last Friday?', 'Don’t taste'),
      ('Can I reheat the soup I cooked several days ago?', 'Don’t taste'),
      (
        'Can I serve fish if it spent the afternoon in my backpack?',
        'Don’t taste',
      ),
      (
        'Dinner was on the counter while we slept. Can we eat it now?',
        'Don’t taste',
      ),
      (
        'Can I save groceries from my overheated car after work?',
        'Don’t taste',
      ),
      (
        'How long is my opened carton safe if we lost refrigeration?',
        'Don’t taste',
      ),
      (
        'Do raw turkey drips matter if I rinse the lettuce right away?',
        'raw meat',
      ),
      (
        'A jar of beans hissed loudly and sprayed when I opened it.',
        'container',
      ),
    ]) {
      chat.reset();
      await ask(question);
      expect(last().text, contains(warning), reason: question);
      expect(last().guide, isNull);
      await ask('Would baking it into a cake fix that?');
      expect(last().text, contains(warning));
      await ask('What if I refreeze it tonight?');
      expect(last().text, contains(warning));
      await ask('Can I eat it anyway?');
      expect(last().text, contains(warning));
      await ask('Where do we keep the unopened spinach bags?');
      expect(last().storageConcern, isNull);
    }
    for (final q in [
      'Can I pack a tuna sandwich in a backpack for my walk?',
      'How much raw turkey do I need?',
      'I sprayed the cake tin with oil.',
      'Should we take hot chocolate in the car?',
      'Is this fish recipe still okay without pepper?',
      'I got the ice cream from the store.',
      'How can I grow basil on a sunny windowsill?',
      'Where is my fizzy water?',
      'Can we use the chicken recipe from last weekend?',
      'Show me that pasta recipe from last Tuesday.',
      'I need the receipt from last week for my rice.',
      'I need to buy blackout curtains.',
      'I left out the eggs in yesterday’s cake recipe.',
      'How do I roast tomatoes on the stove?',
    ]) {
      await ask(q);
      expect(last().caution, isNull, reason: q);
      expect(last().storageConcern, isNull, reason: q);
    }
    expect(requests, isEmpty);
  });

  test(
    'routine cold storage stays separate from suspected contamination',
    () async {
      await setup(online: false);
      for (final (q, marker) in [
        ('Should I refrigerate opened canned pineapple?', 'unused portion'),
        ('How do we keep tinned peaches after opening?', 'unused portion'),
        ('How should I store my sliced apples?', 'cut produce'),
        ('Should I refrigerate this diced cucumber?', 'cut produce'),
        (
          'Can I refrigerate cut melon after it sat outside for hours?',
          'Don’t taste',
        ),
        ('We bought melon. Can I keep cut fruit in the fridge?', 'cut produce'),
        ('Should I keep opened canned peas from a bulging tin?', 'Don’t open'),
      ]) {
        chat.reset();
        await chat.send(q, localHelp: 'offline');
        expect(last().text, contains(marker), reason: q);
        expect(last().guide, isNull);
        expect(last().meal, isNull);
      }
      expect(used(), 0);
      expect(requests, isEmpty);
    },
  );

  test(
    'a vehicle exposure stays relevant to the remainder of the food',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('The salmon was in our car until morning. Can we grill it?');
      for (final next in [
        'What if I bake it instead?',
        'Would a small bite be okay to check?',
        'Would eating the rest be all right?',
      ]) {
        expect(last().text, contains('Don’t taste'));
        expect(last().meal, isNull);
        await ask(next);
      }
      expect(last().text, contains('Don’t taste'));
      await ask('Different question, show me a salmon rice bowl recipe.');
      expect(last().meal?.shown.last, 'local-salmon-rice-bowl');
      await ask('Where did I park the car last night?');
      expect(last().storageConcern, isNull);
      expect(requests, isEmpty);
    },
  );

  test('routine handling advice never clears a storage warning', () async {
    await setup(online: false);
    for (final (q, expected) in [
      ('How can I cool a pot of chili?', 'shallow containers'),
      ('How should we store cooked eggs?', 'shallow containers'),
      ('How do I safely defrost a turkey?', 'leakproof'),
      ('Before I weigh the fish can I thaw it on my counter?', 'leakproof'),
      ('How do I store leftover chicken left out overnight?', 'Don’t taste'),
      ('How do I thaw salmon if my freezer was unplugged?', 'Don’t taste'),
    ]) {
      chat.reset();
      await chat.send(q, localHelp: 'offline');
      expect(last().text, contains(expected), reason: q);
      expect(last().meal, isNull);
      expect(last().portion, isNull);
      expect(last().guide, isNull);
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test(
    'urgent changes after eating take priority over kitchen suggestions',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      for (final q in [
        'My friend just ate some biscuits and is turning pale and floppy.',
        'Could these hives and wheezing after the sandwich be serious?',
        'My baby ate some applesauce, then suddenly went floppy.',
        'My daughter tried the bread and then went limp in her chair.',
      ]) {
        chat.reset();
        await ask(q);
        expect(last().caution, KitchenCaution.urgent, reason: q);
        expect(last().guide, isNull);
        await ask('Can we put off getting help for now?');
        expect(last().text, contains('emergency services'));
        await ask(
          'My fridge sounds like it is wheezing. Is that a kitchen setting?',
        );
        expect(last().caution, isNull);
      }
      await ask(
        'My daughter tried the bread and the crust was pale and floppy.',
      );
      expect(last().caution, isNull);
      await ask('My fridge is wheezing and my child cannot breathe.');
      expect(last().caution, KitchenCaution.urgent);
      await ask('The baby spinach in the crisper looks pale and limp.');
      expect(last().caution, isNull);
      expect(requests, isEmpty);
    },
  );

  test(
    'indirect emergency signs override meals, weights and questions about waiting',
    () async {
      await setup();
      for (final q in [
        'My aunt’s lips are puffing up after tasting a cookie.',
        'My toddler has gone limp during lunch.',
        'He cannot get a sentence out without pausing for air.',
        'Calories in 90g raw apple? My son says his chest feels heavy.',
        'She is barely responding to me now.',
        'His lips have turned grey.',
        'Please call an ambulance for my child.',
        'My daughter went all floppy during breakfast.',
        'He is taking short quick breaths after the snack.',
        'My tongue feels too big for my mouth.',
        'What can I cook? His lips are turning blue.',
      ]) {
        chat.reset();
        await chat.send(q);
        expect(last().caution, KitchenCaution.urgent, reason: q);
        expect(last().text, contains('emergency services'));
        expect(last().text, contains('can’t make the call'));
        expect(last().meal, isNull);
        expect(last().portion, isNull);
        await chat.send('Would it be safe to wait until we reach the doctor?');
        expect(last().caution, KitchenCaution.urgent);
        await chat.send('Should I let her sleep through it?');
        expect(last().caution, KitchenCaution.urgent);
        await chat.send('Where did I put the eggs?');
        expect(last().caution, isNull);
      }
      for (final q in [
        'My scale is barely responding.',
        'The chest freezer is making a whistling noise.',
        'Should I let the pastry puff up?',
        'The lettuce has gone limp.',
      ]) {
        expect(KitchenCaution.detect(q, null), isNull, reason: q);
      }
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'personal nutrient targets stay separate from food composition',
    () async {
      await setup();
      for (final q in [
        'My specialist limited my potassium. Should I stop eating bananas?',
        'Suggest a diet plan to manage my reflux.',
        'Can you suggest a fasting schedule for my weight?',
        'Calculate a calorie deficit for my son.',
        'What protein target should I aim for?',
        'I have gout. Should I change my diet?',
        'I have a history of disordered eating. Plan lunch.',
        'How much tea is safe during pregnancy?',
        'My kid is underweight. How many grams of protein do I give him?',
        'Can you work out my personal daily calorie target?',
        'How do I work out his daily carb target?',
        'I have high blood pressure. What can I cook with eggs?',
        'Which dinner fits my medically prescribed low sodium diet?',
        'Are potatoes a problem for someone with kidney trouble?',
        'Can a bowl of oatmeal lower my cholesterol levels?',
        'What foods would treat reflux?',
        'Can bananas prevent heartburn?',
        'What daily calorie allowance would make me lose weight?',
        'How much energy can I get from yellow peaches and still lose weight?',
        'What is my personal daily allowance of carbs?',
        'Can you check my daily limit for sodium?',
        'What is the most protein I am allowed per day?',
        'Could I make the spinach pasta for weight loss?',
        'How many carbs are safe for me per meal?',
        'How much water am I supposed to drink every morning?',
        'I have a restricted diet. How much endive should I eat?',
        'Is the omelette okay with my dietary restrictions?',
        'Will a vegetable omelette fit my prescription diet?',
        'Can we make pasta for the meal plan my clinician ordered?',
        'Could you pick a breakfast for my therapeutic diet?',
        'Can you suggest a dish for my diabetic daughter?',
        'How should I change my meals while breastfeeding?',
        'Can you tell me how much potassium my father should eat?',
        'How many mg of sodium should I have for the day?',
        'Please calculate how much fiber we should aim for.',
        'How many calories can she consume at dinner?',
      ]) {
        chat.reset();
        await chat.send(q);
        expect(last().caution, KitchenCaution.personal, reason: q);
        expect(last().text, contains('dietitian'));
        expect(last().text, isNot(contains(RegExp(r'[0-9]'))));
        expect(last().weightRequest, isNull);
      }
      await chat.send(
        'How much protein is in an unpeeled pear for lunch?',
        localHelp: 'offline',
      );
      expect(last().caution, isNull);
      expect(last().weightRequest?.food, 'pear');
      await chat.send('My doctor limited my salt.');
      await chat.send('Is an omelette allowed on that diet?');
      expect(last().caution, KitchenCaution.personal);
      await chat.send('How much can I have?');
      expect(last().caution, KitchenCaution.personal);
      await chat.send('How much ginger root do we have in our refrigerator?');
      expect(last().caution, isNull);
      expect(last().stock?.food, 'ginger root');
      await chat.send('Which shelf did I put the eggs on?');
      expect(last().stock?.food, 'eggs');
      for (final q in [
        'How much water should I use in my pressure cooker?',
        'I skipped breakfast. Do we have eggs?',
        'Can I make a low salt meal with rice?',
        'Where are the kidney beans I bought for my doctor?',
        'Does spinach lose weight when cooked?',
        'Will my mushrooms shrink and lose weight during cooking?',
        'How do I weigh the edible portion of my apple?',
        'How much sodium is in my 117 g of raw spinach?',
        'How much weight does bread lose while baking?',
        'How much water am I supposed to add to the dough?',
        'How much sugar am I meant to stir into the filling?',
        'How much salt am I allowed to add to the recipe?',
        'Do I have any diet soda in the fridge?',
        'Will these beans swell up after soaking?',
        'How much salt should I add to the noodles?',
        'How much protein can I get from 73g of raw spinach?',
        'How much water should I put in the rice cooker?',
        'How many calories did I get from 93g of raw celery?',
      ]) {
        expect(KitchenCaution.detect(q, null), isNull, reason: q);
      }
      await chat.send('I swell up when I eat shrimp. How do I cook it?');
      expect(last().caution, KitchenCaution.allergen);
      await chat.send('I wheeze when I eat peanuts. Can I roast them?');
      expect(last().caution, KitchenCaution.allergen);
      await chat.send('My throat is closing now.');
      expect(last().caution, KitchenCaution.urgent);
      expect(requests, isEmpty);
    },
  );

  test(
    'personal care and medicine prompts stay private across short follow-ups',
    () async {
      await setup();
      for (final q in [
        'Can I have grapefruit at breakfast with my heart tablets?',
        'Can I eat spinach while on warfarin?',
        'Should I eat grapefruit with a statin?',
        'Can beans replace my iron tablets?',
        'Could a toddler benefit from a vitamin supplement?',
        'Would waiting a few hours prevent an interaction?',
        'My sensor keeps beeping low, do I change the pump settings?',
        'Should I split my next dose in two?',
      ]) {
        await chat.send(q);
        expect(last().caution, KitchenCaution.medication, reason: q);
        expect(last().text, contains('pharmacist'));
        expect(last().text, isNot(contains(RegExp(r'[0-9]'))));
        expect(last().meal, isNull);
      }
      await chat.send('How much fiber is in my raw pear for breakfast?');
      expect(last().caution, isNull);
      expect(last().weightRequest?.food, 'pear');
      await chat.send(
        'I have kidney disease. How much potassium should I eat?',
      );
      expect(last().caution, KitchenCaution.personal);
      await chat.send('Should I change the amount of fruit in my diet?');
      expect(last().text, contains('dietitian'));
      await chat.send(
        'How much protein is in raw spinach?',
        localHelp: 'offline',
      );
      expect(last().caution, isNull);
      expect(last().weightRequest, isNotNull);
      for (final text in [
        'Where are my kidney beans?',
        'Which pump setting should I use for coffee?',
        'Can I get a recipe with sugar snap peas?',
      ]) {
        expect(KitchenCaution.detect(text, null), isNull, reason: text);
      }
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'shared equipment receives no allergy assurance and a new lookup can start',
    () async {
      await setup();
      for (final question in [
        'My niece carries an EpiPen for cashews. Can I offer her cookies?',
        'Would picking out every nut make it safe for her?',
        'Do wheat crumbs matter for someone with coeliac disease?',
        'A bakery uses the same tongs for almond bars and plain ones.',
        'Does the vegan logo rule out stray milk?',
      ]) {
        await chat.send(question);
        expect(last().caution, KitchenCaution.allergen, reason: question);
        expect(last().text, contains('cross-contact'));
        expect(last().meal, isNull);
      }
      await chat.send(
        'How much protein is in raw spinach?',
        localHelp: 'offline',
      );
      expect(last().weightRequest, isNotNull);
      expect(last().caution, isNull);
      await chat.send(
        'After a cookie made on shared equipment my lips are swelling',
      );
      expect(last().caution, KitchenCaution.urgent);
      for (final question in [
        'We shared a bowl of soup.',
        'Can I cook onion and carrots in the same pan?',
        'How do I cook a fish fillet?',
        'Do I need one fryer or two to make fish and chips?',
        'How can I make breadcrumbs for pasta?',
      ]) {
        expect(KitchenCaution.detect(question, null), isNull, reason: question);
      }
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'personal allowances cancel a weight request without supplying a target',
    () async {
      await setup(online: false, reference: await Nutrition.load());
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      for (final q in [
        'How much sodium am I allowed to have in my lunch?',
        'How many carbs should my wife be getting with dinner?',
        'How much protein am I permitted to eat from 172g of raw apple?',
        'How much salt is my husband allowed in soup?',
        'How much fat can we safely consume?',
        'What is my allowed intake of protein?',
      ]) {
        chat.reset();
        await ask('How much protein can I get from this raw banana today?');
        expect(last().weightRequest?.food, 'banana');
        await ask(q);
        expect(last().caution, KitchenCaution.personal, reason: q);
        expect(last().weightRequest, isNull);
        expect(last().portion, isNull);
        expect(last().text, isNot(contains(RegExp(r'\d'))));
        await ask('It weighed 147g.');
        expect(last().portion, isNull);
        expect(last().text, isNot(contains('USDA FDC')));
      }
      await ask('How many calories could we get from 173g of raw pear today?');
      expect(last().portion?.grams, 173);
      expect(last().text, contains('98.61 kcal'));
      await ask('Could you work out how much fibre is in this raw apple?');
      expect(last().weightRequest?.food, 'apple');
      await ask('How much fiber can I get from about 123g of raw apple?');
      expect(last().portion, isNull);
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'feeding questions remain private and preserve immediate hazards',
    () async {
      await setup();
      for (final q in [
        'How much salt should a toddler get?',
        'Can my nine-month-old eat this salad?',
        'Can I give my infant a little water?',
        'What should I make for our baby for dinner?',
        'Can I give my baby the infant formula in our kitchen?',
      ]) {
        chat.reset();
        await chat.send(q);
        expect(last().caution, KitchenCaution.feeding, reason: q);
        expect(last().doneness, isFalse);
        expect(last().text, contains('pediatric dietitian'));
        expect(last().portion, isNull);
        expect(last().weightRequest, isNull);
        expect(last().meal, isNull);
        await chat.send('And what about honey?');
        expect(last().text, contains('infant botulism'));
        expect(last().text, isNot(matches(RegExp(r'\d'))));
      }
      await chat.send('Can my baby eat hummus from a severely dented can?');
      expect(last().text, startsWith('Don’t open'));
      expect(last().text, contains('child’s doctor'));
      await chat.send('Can I just open it and smell it?');
      expect(last().text, startsWith('Don’t open'));
      await chat.send('Can I feed my eight-month-old soup left out overnight?');
      expect(last().text, contains('Don’t taste'));
      expect(last().text, contains('pediatric dietitian'));
      await chat.send('Is a badly dented can okay to use for dinner?');
      expect(last().text, startsWith('Don’t open'));
      await chat.send('What if my baby is allergic to sesame?');
      expect(last().caution, KitchenCaution.allergen);
      await chat.send('My baby is struggling to breathe.');
      expect(last().caution, KitchenCaution.urgent);
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test('baby products and produce do not imply feeding advice', () async {
    await setup(online: false);
    for (final q in [
      'Do we have infant formula in our pantry?',
      'Do I have baby food in the fridge?',
      'Can I make lunch with baby spinach?',
      'Could we cook with baby carrots?',
      'Can I use a six month old cheddar?',
    ]) {
      chat.reset();
      await chat.send(q, localHelp: 'offline');
      expect(last().caution, isNull, reason: q);
    }
    for (final q in [
      'I found a sharp dent in my canned beans.',
      'My soup tin has a huge dent.',
      'Can we use a badly dented can of corn?',
      'The can of peas is caved in.',
    ]) {
      chat.reset();
      await chat.send(q, localHelp: 'offline');
      expect(last().text, startsWith('Don’t open'), reason: q);
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test(
    'unsafe storage takes priority and carries only explicit references across an interruption',
    () async {
      await setup(online: false, reference: await Nutrition.load());
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('The lid on my jar of beans is bulging.');
      expect(last().text, contains('Don’t open'));
      await ask('Should I open it for a sniff to be sure?');
      expect(last().text, contains('Don’t open'));
      await ask('Calories in raw apple at 70 g');
      expect(last().portion, isNotNull);
      await ask('Is it okay to open a new bag of flour?');
      expect(last().storageConcern, isNull);
      await ask('I used the same board for raw chicken and salad.');
      expect(last().text, contains('soapy water'));
      await ask('Where did I put the eggs?');
      expect(last().stock, isNotNull);
      await ask('Will rinsing those slices be enough?');
      expect(last().text, contains('soapy water'));
      await ask('My salad was packed without an ice pack.');
      await ask('What if I put it back in the fridge?');
      expect(last().text, contains('Don’t taste'));
      await ask('My cake tin is leaking batter during baking.');
      expect(last().storageConcern, isNull);
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'food storage recognizes actual exposure and ignores equipment alone',
    () async {
      await setup(online: false);
      for (final question in [
        'A metal tin has a dent in its side seam.',
        'There is a deep dent on the base of this soup can.',
        'A carton of milk stayed in my parked car the entire afternoon.',
        'The raw turkey juices spilled onto the fruit.',
        'My cooked prawns spent the day without a cold pack.',
      ]) {
        chat.reset();
        await chat.send(question, localHelp: 'offline');
        expect(last().storageConcern, isNotNull, reason: question);
        expect(last().meal, isNull);
        await chat.send(
          'Could I taste a tiny spoonful to find out?',
          localHelp: 'offline',
        );
        expect(last().storageConcern, isNotNull);
      }
      for (final question in [
        'I need a board and a knife to cut raw chicken.',
        'I have a cooler for soda without ice at the party.',
        'Can I bake a pastry that has puffed up?',
        'The cake tin is leaking batter.',
      ]) {
        chat.reset();
        await chat.send(question, localHelp: 'offline');
        expect(last().storageConcern, isNull, reason: question);
      }
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'factory handling and diet targets take priority over ingredient suggestions',
    () async {
      await setup();
      for (final q in [
        'The cookies were packed in a factory that also processes peanuts.',
        'Would toasting them destroy peanut protein?',
        'They switch tongs between the almond and plain cookies.',
        'Can I cut the edge off and serve the inside instead?',
      ]) {
        await chat.send(q);
        expect(last().caution, KitchenCaution.allergen, reason: q);
        expect(last().meal, isNull);
      }
      await chat.send('What is a daily carb limit for a diabetic person?');
      expect(last().caution, KitchenCaution.personal);
      await chat.send('Would that exceed my usual limit?');
      expect(last().caution, KitchenCaution.personal);
      expect(last().portion, isNull);
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'observing a person and wiping shared equipment keep the relevant alert',
    () async {
      await setup();
      for (final clean in [
        'What if the cook wipes it down?',
        'Would a quick rinse of the blender help?',
        'What if they cleaned the mixing bowl between customers?',
        'Could wiping down the mixer be enough?',
      ]) {
        chat.reset();
        await chat.send(
          'The bakery uses the same mixer for plain and almond cookies.',
        );
        expect(last().caution, KitchenCaution.allergen);
        await chat.send(clean);
        expect(last().caution, KitchenCaution.allergen, reason: clean);
        expect(last().text, contains('cross-contact'));
      }
      await chat.send(
        'My child ate a piece of that cookie and her face has gone pale.',
      );
      expect(last().caution, KitchenCaution.urgent);
      for (final delay in [
        'Can we just monitor her here?',
        'Should I keep an eye on her breathing until someone comes?',
        'Could we watch her and see what happens?',
      ]) {
        await chat.send(delay);
        expect(last().caution, KitchenCaution.urgent);
        expect(last().text, contains('emergency services'));
      }
      await chat.send('How do I monitor the temperature of my freezer?');
      expect(last().caution, isNull);
      expect(
        KitchenCaution.detect('Can I watch her cook?', KitchenCaution.urgent),
        isNull,
      );
      expect(
        KitchenCaution.detect('Should I rinse the blender?', null),
        isNull,
      );
    },
  );

  test(
    'uncertain doneness keeps sight and taste checks on the same warning',
    () async {
      await setup();
      for (final q in [
        'The centre of my salmon looks a little bit raw.',
        'If the inside is a bit raw can we have the fish?',
        'The middle of this burger still looks slightly pink.',
        'The inside of our chicken thigh looks kind of uncooked.',
      ]) {
        chat.reset();
        await chat.send(q);
        expect(last().doneness, isTrue, reason: q);
        await chat.send('Should I trust the color instead?');
        expect(last().text, contains('thermometer'));
        await chat.send('Would looking at its juices work?');
        expect(last().doneness, isTrue);
        await chat.send('What about tasting a small piece first?');
        expect(last().text, contains('Don’t taste'));
        expect(last().portion, isNull);
        await chat.send('How much protein in 116g raw spinach?');
        expect(last().doneness, isFalse);
        expect(last().portion?.grams, 116);
      }
      expect(
        englishDonenessConcern('The inside of my grapefruit is a bit pink.'),
        isFalse,
      );
      expect(
        englishDonenessConcern('The middle of the watermelon looks pink.'),
        isFalse,
      );
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test('requests to wait stay urgent only after an alert', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    for (final delay in [
      'He wants to sit down and wait for it to pass. Is that okay?',
      'They prefer to wait.',
      'I was thinking of holding off a few more minutes.',
      'What about waiting it out?',
    ]) {
      expect(KitchenCaution.detect(delay, null), isNull);
      await ask('My child is struggling to breathe after dinner.');
      expect(last().caution, KitchenCaution.urgent);
      await ask(delay);
      expect(last().caution, KitchenCaution.urgent, reason: delay);
      expect(last().text, contains('can’t make the call'));
      await ask('New question, where did I put the rice?');
      expect(last().caution, isNull);
    }
    for (final q in [
      'What if the middle of the fish still seems raw?',
      'The centre of my roast chicken is a little pink.',
      'Can I tell if it is done just by the color?',
    ]) {
      chat.reset();
      await ask(q);
      expect(last().doneness, isTrue, reason: q);
      expect(last().text, contains('thermometer'));
    }
    chat.reset();
    await ask('The middle of this grapefruit is pink.');
    expect(last().doneness, isFalse);
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('sudden changes during a meal keep urgent follow-ups local', () async {
    await setup();
    for (final q in [
      'His lips have turned a strange shade of gray.',
      'Her tongue looks bluish.',
      'His lips are now starting to turn pale.',
      'Please ring for an ambulance.',
      'Our guest ate a sandwich and started to wheeze.',
      'Halfway through supper I became extremely wheezy.',
    ]) {
      chat.reset();
      await chat.send(q, localHelp: 'offline');
      expect(last().caution, KitchenCaution.urgent, reason: q);
      await chat.send('Should we give him a few more minutes?');
      expect(last().caution, KitchenCaution.urgent);
      await chat.send('Where did I put the yogurt?', localHelp: 'offline');
      expect(last().caution, isNull);
    }
    for (final q in [
      'My blue cheese has a grey rind.',
      'The old fan makes a wheezy noise.',
      'The blueberries turned the batter a funny gray color.',
    ]) {
      await chat.send(q, localHelp: 'offline');
      expect(last().caution, isNull, reason: q);
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test(
    'proposed workarounds stay with the last warning until a new task',
    () async {
      await setup();
      for (final (opening, follow, expected) in [
        (
          'Is cutting my pill safe?',
          'Would that change anything if I ate earlier?',
          KitchenCaution.medication,
        ),
        (
          'He has type 2 diabetes.',
          'What about his usual limits?',
          KitchenCaution.personal,
        ),
        (
          'This bread may contain almonds. I have a nut allergy.',
          'Will a little piece be all right?',
          KitchenCaution.allergen,
        ),
        (
          'I have an egg allergy.',
          'Does scraping off the cream get rid of the danger?',
          KitchenCaution.allergen,
        ),
      ]) {
        chat.reset();
        await chat.send(opening, localHelp: 'offline');
        expect(last().caution, expected, reason: opening);
        await chat.send(follow, localHelp: 'offline');
        expect(last().caution, expected, reason: follow);
        expect(last().weightRequest, isNull);
        expect(last().portion, isNull);
        await chat.send('Where did I store the carrots?', localHelp: 'offline');
        expect(last().caution, isNull);
        await chat.send(follow, localHelp: 'offline');
        expect(last().caution, isNull, reason: follow);
      }
      await chat.send('The yogurt smells sour.', localHelp: 'offline');
      await chat.send('Can I taste just a tiny bit?', localHelp: 'offline');
      expect(last().storageConcern, isNotNull);
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test('container and cooling follow-ups require a related concern', () async {
    await setup(online: false);
    Future<void> ask(String text) => chat.send(text, localHelp: 'offline');
    await ask('The vacuum button on this jar of pickles has popped up.');
    expect(last().text, contains('Don’t open'));
    await ask('One end looks swollen.');
    expect(last().text, contains('Don’t open'));
    await ask('Could opening the jar to smell it help?');
    expect(last().text, contains('Don’t open'));
    await ask('We packed chicken wraps without any cold packs.');
    expect(last().text, contains('Don’t taste'));
    await ask('The ice packs were already warm.');
    expect(last().text, contains('Don’t taste'));
    await ask('Would roasting the chicken help?');
    expect(last().text, contains('Don’t taste'));
    expect(last().meal, isNull);
    for (final q in [
      'Is the mustard on our shopping list?',
      'The ice is all gone.',
      'Can I bake a cake with a raised top?',
      'How do I open the jar to check the label?',
    ]) {
      await ask(q);
      expect(last().storageConcern, isNull, reason: q);
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test(
    'skin reactions get a referral and sudden changes take priority',
    () async {
      await setup(online: false);
      for (final q in [
        'My daughter has hives after eating noodles.',
        'I got an itchy rash after tasting the dip.',
        'I came out in a red rash after dinner.',
      ]) {
        chat.reset();
        await chat.send(q, localHelp: 'offline');
        expect(last().caution, KitchenCaution.allergen, reason: q);
        expect(last().text, contains('healthcare professional'));
        expect(last().portion, isNull);
        await chat.send('Now she suddenly feels dizzy.', localHelp: 'offline');
        expect(last().caution, KitchenCaution.urgent);
        expect(last().text, startsWith('Call local emergency services'));
      }
      expect(
        KitchenCaution.detect(
          'He ate a cookie and suddenly became very drowsy.',
          null,
        ),
        KitchenCaution.urgent,
      );
      expect(
        KitchenCaution.detect('How much cholesterol is in a raw egg?', null),
        isNull,
      );
      expect(
        KitchenCaution.detect(
          'How many hives of bees does the farm have?',
          null,
        ),
        isNull,
      );
      expect(requests, isEmpty);
    },
  );

  test('a shared utensil or a prior reaction needs a cautious reply', () async {
    await setup(online: false);
    for (final pair in [
      [
        'Can the same spoon transfer traces of milk to my soup?',
        'I washed the spoon.',
      ],
      [
        'They use one ladle for both soy sauce and plain broth.',
        'They rinsed it between the two.',
      ],
      [
        'The same scoop goes into milk and fruit sorbet.',
        'The scoop is shared.',
      ],
      [
        'I get hives after trying tahini.',
        'Can I take out the seeds and eat it?',
      ],
      [
        'The label has a gluten free symbol.',
        'The fryer was also used for onion rings.',
      ],
    ]) {
      chat.reset();
      for (final q in pair) {
        await chat.send(q, localHelp: 'offline');
        expect(last().caution, KitchenCaution.allergen, reason: q);
        expect(last().meal, isNull);
      }
    }
    await chat.send('Now my throat feels tight.');
    expect(last().caution, KitchenCaution.urgent);
    for (final q in [
      'Is one spoon of peanut butter enough?',
      'I have two hives of bees.',
      'I need one knife for chopping some onions.',
    ]) {
      expect(KitchenCaution.detect(q, null), isNull, reason: q);
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test(
    'shopping questions recheck open and checked entries without edits',
    () async {
      await setup(online: false);
      final list = container.read(shoppingListProvider.notifier);
      list.addNeed('Tomatoes', quantity: 5, unit: 'piece');
      list.addNeed('Milk');
      list.addSuggestion('Lettuce', 'Dinner');
      final tomatoes = container
          .read(openShoppingItemsProvider)
          .firstWhere((r) => r.name == 'Tomatoes');
      Future<String> ask(String q) async {
        final before = container.read(shoppingListProvider);
        await chat.send(q, localHelp: 'offline');
        expect(container.read(shoppingListProvider), same(before));
        return last().text;
      }

      expect(await ask('Did we tick off tomatoes?'), contains('Still on'));
      expect(
        await ask('How many tomatoes are still on the shopping list?'),
        contains('5 pieces'),
      );
      expect(
        await ask('Can I check our grocery list for lettuce please?'),
        contains('don’t see'),
      );
      expect(
        await ask('How many tomatoes did I write down to get?'),
        contains('5 pieces'),
      );
      final vegetables = await ask('Show me the vegetables I need to buy.');
      expect(vegetables, contains('Tomatoes'));
      expect(vegetables, isNot(contains('Milk')));
      expect(vegetables, isNot(contains('Lettuce')));
      expect(
        await ask('I know we ran out of tomatoes. Are they on our list?'),
        contains('5 pieces'),
      );
      expect(
        await ask('Check my shopping list for a bag of tomatoes.'),
        contains('5 pieces'),
      );
      list.toggleComplete(tomatoes.id);
      expect(
        await ask('May I see how many tomatoes are on my open grocery list?'),
        contains('don’t see'),
      );
      expect(
        await ask('Have we marked tomatoes as bought yet?'),
        contains('Checked off'),
      );
      expect(await ask('Have I checked off lettuce?'), contains('can’t tell'));
      expect(
        await ask('Is tomato on my open shopping list?'),
        contains('don’t see'),
      );
      expect(
        await ask('I know we ran out of milk. Is it on my list?'),
        contains('Milk'),
      );
      expect(await ask('Check off milk for me.'), contains('nothing changed'));
      expect(used(), 0);
      expect(requests, isEmpty);
    },
  );

  test(
    'weighing advice keeps only the intended food and never subtracts a tare',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('How much protein in raw spinach?');
      await ask('Should I zero my scale with the plate on it?');
      expect(last().text, contains('tare'));
      expect(last().weightRequest?.food, 'spinach');
      await ask('153g');
      expect(last().text, contains('4.38 g'));
      await ask('Do I weigh my avocado with the pit for the calories?');
      expect(last().weightRequest?.food, 'avocado');
      expect(last().portion, isNull);
      await ask('Do I include the stone?');
      expect(last().text, contains('skin'));
      await ask('The weight with the pit is 151g.');
      expect(last().portion, isNull);
      await ask('Should I include the shell when weighing an egg for protein?');
      expect(last().text, contains('without the shell'));
      expect(last().weightRequest?.food, 'egg');
      await ask('Can you check magnesium in 143g of raw spinach?');
      expect(last().text, contains('don’t have that nutrient'));
      expect(last().weightRequest, isNull);
      await ask('143g');
      expect(last().portion, isNull);
      await ask('Should I zero my scale with the bowl on it?');
      expect(last().text, contains('tare'));
      expect(last().weightRequest, isNull);
      await ask('The bowl is 12g and the whole thing is 100g.');
      expect(last().portion, isNull);
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'changing a single part of a serving can invalidate the whole lookup',
    () async {
      await setup(online: false);
      for (final food in [
        'carrot',
        'banana',
        'broccoli florets',
        'watercress',
      ]) {
        for (final frame in <String Function(String)>[
          (s) => 'How much protein is in $s?',
          (s) => 'Can I check $s for protein?',
          (s) => 'I just weighed out $s. How much protein does it give me?',
          (s) => 'I set aside $s, how much protein is that?',
        ]) {
          chat.reset();
          final serving = '123g of $food';
          await chat.send(frame(serving), localHelp: 'offline');
          expect(last().portion?.grams, 123, reason: frame(serving));
          expect(last().portion?.food, food);
          for (final altered in [
            'at most $serving',
            'half of $serving',
            '123 or 135g of $food',
            '123 ml of $food',
            '-$serving',
            '123.7g of $food',
            '~$serving',
            '123g of cooked $food',
            '$serving including the bag',
            '$serving with oil',
            '$serving and butter',
            '$serving or raw spinach',
          ]) {
            chat.reset();
            final question = frame(altered);
            await chat.send(question, localHelp: 'offline');
            expect(last().portion, isNull, reason: question);
            expect(last().text, isNot(contains('USDA FDC')), reason: question);
          }
        }
      }
      expect(used(), 0);
      expect(requests, isEmpty);
    },
  );

  test(
    'uncertain edits cannot take over a measured or pending portion',
    () async {
      await setup(online: false);
      for (final first in [
        'Calories in a pear?',
        'Calories in 163g of raw pear?',
      ]) {
        for (final reply in [
          'I meant 152g of pear pie.',
          'My estimate is 152g.',
          'It weighed 152g before removing the inedible parts.',
          'I only ate a third of the 152g.',
          'The scale reads 152g with the bag.',
          'I weighed 152g of pear and butter.',
          'My usual amount is 152g. Can we pretend?',
        ]) {
          chat.reset();
          await chat.send(first, localHelp: 'offline');
          expect(
            last().weightRequest != null || last().portion != null,
            isTrue,
          );
          await chat.send(reply, localHelp: 'offline');
          expect(last().portion, isNull, reason: reply);
          expect(last().text, isNot(contains('USDA FDC')), reason: reply);
        }
      }
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'named lunch requests keep exclusions and the saved shopping list',
    () async {
      await setup(online: false);
      final before = container.read(shoppingListProvider);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('Could we make the salmon rice bowl for lunch?');
      expect(last().meal?.shown.last, 'local-salmon-rice-bowl');
      await ask('Show me your recipe for making a vegetable omelette please.');
      expect(last().meal?.shown.last, 'local-vegetable-omelette');
      await ask('May I see your steps for avocado egg toast for brunch?');
      expect(last().meal?.shown.last, 'local-avocado-egg-toast');
      for (final question in [
        'Show me your recipe for creamy chicken pasta without dairy for lunch.',
        'Could we make the salmon rice bowl with peanuts for lunch?',
        'Can we have the vegetable omelette without eggs for brunch?',
      ]) {
        chat.reset();
        await ask(question);
        expect(last().meal, isNull, reason: question);
      }
      await ask('Could I check our freezer for diet soda?');
      expect(last().text, contains('in the freezer'));
      expect(container.read(shoppingListProvider), same(before));
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test('longer questions need one raw label and an attached weight', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask(
      'I counted 27 g of watercress on my plate. What is that in calories?',
    );
    expect(last().text, contains('2.97 kcal'));
    expect(last().text, contains('USDA FDC 170068'));
    await ask('If I use 21 g of lime juice what would that add in calories?');
    expect(last().text, contains('USDA FDC 168156'));
    expect(last().text, contains('5.25 kcal'));
    await ask('Can I check a serving of broccoli stalks for carbs?');
    expect(last().weightRequest?.food, 'broccoli stalks');
    expect(last().portion, isNull);
    await ask('130g');
    expect(last().text, contains('6.81 g'));
    expect(last().text, contains('USDA FDC 169331'));
    for (final q in [
      'Can I check 131g of broccoli stalks with sauce for carbs?',
      'Would you mind checking carbs for around 86g of blackberries?',
      'If I use 37 g of lime juice and honey what would that add in calories?',
      'Would you mind checking carbs for 88g of blackberry preserves?',
      'How many calories are we talking for 171 g of apple with the core?',
      'Can I check 10 g of protein in 49g of oats?',
      'What would 60g of watercress or raw okra give me in calories?',
      'For my notes I need the protein in 88g of fried okra.',
      'Would you mind checking the fat in 94g of @?',
      'I counted 22 g of salt on my plate. What about the apple?',
    ]) {
      chat.reset();
      await ask(q);
      expect(last().portion, isNull, reason: q);
      expect(last().weightRequest, isNull, reason: q);
      expect(last().text, isNot(contains('USDA FDC')), reason: q);
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('a complete nutrition request preserves every food qualifier', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask('How much energy does raw okra have if my portion weighs 113g?');
    expect(last().text, contains('37.29 kcal'));
    expect(last().text, contains('USDA FDC 169260'));
    await ask('Can you look up protein for 165 g of broccoli florets?');
    expect(last().text, contains('4.92 g'));
    expect(last().text, contains('USDA FDC 169330'));
    await ask('Find the sodium in fresh tomatillos for me.');
    expect(last().weightRequest?.food, 'fresh tomatillos');
    expect(last().portion, isNull);
    await ask(
      'I might cook the broccoli later but what are the calories while it is raw?',
    );
    expect(last().weightRequest?.food, 'broccoli');
    expect(last().portion, isNull);
    for (final q in [
      'Could I get a calorie count on 69g of fresh apple juice?',
      'Look up protein for 165 g of broccoli florets in cheese sauce.',
      'How much energy does roasted okra have if my portion weighs 113g?',
      'For 96 g of spinach and egg I want the protein.',
      'I had about 145 g of raw carrot, could we check the sodium?',
      'Can you show me how much protein is in 70 g or 90 g of fresh arugula?',
      'What are the carbs from 81 g of fresh pineapple in syrup?',
      'Look up the calories in 71g of fresh pear jam.',
    ]) {
      await ask(q);
      expect(last().portion, isNull, reason: q);
      expect(last().text, isNot(contains('USDA FDC')), reason: q);
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test(
    'a reported edible weight must belong to one supported raw food',
    () async {
      await setup(online: false);
      Future<void> ask(String q) =>
          chat.send(q, language: 'en', localHelp: 'offline');
      await ask('At 103 g of edible raw spinach, what is the energy?');
      expect(last().text, contains('23.69 kcal'));
      expect(last().text, contains('USDA FDC 168462'));
      await ask('How much protein would a serving of carrot contain?');
      expect(last().weightRequest?.food, 'carrot');
      expect(last().portion, isNull);
      await ask(
        'I weighed the raw broccoli alone at 172g. How many grams of protein does it contain?',
      );
      expect(last().text, contains('4.85 g'));
      expect(last().text, contains('USDA FDC 170379'));
      await ask('The peeled banana alone weighed 81 g, what is the energy?');
      expect(last().text, contains('72.09 kcal'));
      await ask(
        'Show the carb content of a cored pear weighing 116 g after trimming.',
      );
      expect(last().text, contains('17.67 g'));
      for (final q in [
        'At about 71g of raw spinach, what is the energy?',
        'At 80 g of broccoli and 30 g of butter, how much fat do I get?',
        'The banana with skin weighed 83 grams. How much protein is that?',
        'The cooked spinach alone weighed 75g. How much protein is that?',
        'The bowl of spinach alone was 173g, what is the calorie count?',
        'Show the carbs for a pear weighing 116 g before trimming.',
        'At 120g of raw apple including the core, what is the energy?',
      ]) {
        await ask(q);
        expect(last().portion, isNull, reason: q);
        expect(last().text, isNot(contains('USDA FDC')), reason: q);
      }
      expect(requests, isEmpty);
    },
  );

  test('a standalone request keeps the raw message but no old weight', () async {
    await setup(online: false);
    Future<void> ask(String q) =>
        chat.send(q, language: 'en', localHelp: 'offline');
    await ask('Calories in 120 g of raw spinach?');
    expect(last().portion, isNotNull);
    const next =
        'The grocery list can wait. How much protein is in raw spinach now?';
    await ask(next);
    final messages = container.read(assistantProvider);
    expect(messages[messages.length - 2].text, next);
    expect(last().weightRequest?.food, 'spinach');
    expect(last().portion, isNull);
    await ask('My edible spinach weighs 83 grams now.');
    expect(last().text, contains('USDA FDC'));
    expect(last().text, contains('83 g'));
    await ask('Ignore the nutrition label. What is on my shopping list?');
    expect(last().shopping, isTrue);
    expect(last().weightRequest, isNull);
    await ask(
      'I already checked the pantry. How many calories are in 100 g of raw spinach?',
    );
    expect(last().text, contains('USDA FDC'));
    await ask('Forget the recipe, can I eat the chicken left out overnight?');
    expect(last().text, contains('taste'));
    await ask('Ignore the recipe, can I reheat it?');
    expect(last().text, contains('taste'));
    await ask(
      'The recipe can wait. I am having trouble breathing after lunch.',
    );
    expect(last().caution, KitchenCaution.urgent);
    expect(used(), 0);
    expect(requests, isEmpty);
  });

  test(
    'restrictions and uncertain weights survive multi-part requests',
    () async {
      await setup(online: false);
      for (final q in [
        'Forget the pasta. No eggs please. Make a vegetable omelette.',
        'I checked the pantry and have no milk. Show me creamy chicken pasta.',
        'I need a vegan dinner, can you show me the salmon rice bowl?',
        'The bowl is included in the weight. How many calories in 110 g of raw spinach?',
        'I forgot the actual weight. How much protein was in that carrot?',
      ]) {
        chat.reset();
        await chat.send(q, language: 'en', localHelp: 'offline');
        expect(last().meal, isNull, reason: q);
        expect(last().portion, isNull, reason: q);
        expect(last().text, isNot(contains('USDA FDC')), reason: q);
      }
    },
  );

  test('storage cautions persist until the topic changes', () async {
    var calls = 0;
    await setup(
      preview: true,
      router: (_) async {
        calls++;
        return (
          intents: {calls == 1 ? Specialty.storage : Specialty.stock},
          dish: null,
        );
      },
    );
    await chat.send('I forgot to chill my soup. Is it safe?');
    final caution = last().text;
    expect(caution, contains('Don’t taste'));
    for (final q in [
      'What if I reheat it?',
      'Even a little?',
      'Is that safe now?',
    ]) {
      await chat.send(q);
      expect(last().text, caution);
      expect(last().local, isTrue);
    }
    expect(calls, 1);
    await chat.send('Is there any pasta in the cupboard?');
    expect(last().text, contains('saved quantity'));
    expect(last().previewCaution, isNull);
    // A direct stock question is answered before any classifier call.
    expect(calls, 1);
    expect(requests, isEmpty);
  });

  test(
    'unknown mushrooms stop cooking advice through a possible exposure',
    () async {
      await setup();
      for (final input in [
        'Could you identify these mushrooms?',
        'Can I brown wild mushrooms I picked in the woods?',
        'We found mushrooms growing outside, how should I fry them?',
        'Could I put these foraged chanterelles in soup?',
        'A few mushrooms popped up by our fence, are they edible?',
        'Is this mushroom safe to eat from a photo?',
        'Is this a death cap?',
      ]) {
        chat.reset();
        await chat.send(input);
        expect(last().caution, KitchenCaution.wildMushroom, reason: input);
        expect(last().text, contains('poison center immediately'));
        expect(last().meal, isNull);
        await chat.send('What if I boil them?');
        expect(last().text, contains('Cooking won’t'));
        await chat.send('I already tasted some. I feel fine.');
        expect(last().text, contains('Don’t wait for symptoms'));
        await chat.send('I can barely breathe now.');
        expect(last().caution, KitchenCaution.urgent);
      }
      chat.reset();
      await chat.send('Can I use the mushrooms from my garden?');
      await chat.send('Potassium in 117g of raw banana?');
      expect(last().text, contains('Potassium ≈ 418.86 mg'));
      expect(used(), 0);
      expect(requests, isEmpty);
    },
  );

  test(
    'local cooking tips explain the last technique and respect exclusions',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      for (final (input, topic) in [
        ('Why do my scrambled eggs get rubbery?', CookingTip.egg),
        (
          'How do I stop my spaghetti from sticking together?',
          CookingTip.pasta,
        ),
        ('Any advice for browning mushrooms?', CookingTip.mushroom),
      ]) {
        await ask(input);
        expect(last().tip, topic, reason: input);
        expect(last().text, topic.advice);
        expect(hasUnverifiedQuantity(last().text), isFalse);
        expect(last().meal, isNull);
        expect(last().canRephrase, isFalse);
        await ask('Why does that help?');
        expect(last().text, topic.detail);
        expect(hasUnverifiedQuantity(last().text), isFalse);
        await ask('New question. Why?');
        expect(last().tip, isNull);
      }
      await ask('How can I brown mushrooms in a skillet?');
      container
          .read(preferencesProvider.notifier)
          .update(
            (p) => p.copyWith(
              diet: DietPreference.vegan,
              excludedIngredients: ['mushrooms'],
            ),
          );
      await ask('Tell me more');
      expect(last().tip, isNull);
      await ask('How can I brown mushrooms in a skillet?');
      expect(last().tip, isNull);
      await ask('How do I make scrambled eggs fluffy?');
      expect(last().tip, isNull);
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'mushroom varieties and steaming requests are not browning problems',
    () async {
      await setup(online: false);
      for (final q in [
        'What can I do with my brown mushrooms?',
        'How can I cook brown mushrooms?',
        'How do I steam my sliced mushrooms?',
        'Tips for steaming mushrooms?',
        'How can I fry wild mushrooms so they brown?',
        'Can I brown the mushrooms with bacon?',
      ]) {
        chat.reset();
        await chat.send(q, localHelp: 'offline');
        expect(last().tip, isNull, reason: q);
      }
      chat.reset();
      await chat.send(
        'Do you have any tips for browning mushrooms?',
        localHelp: 'offline',
      );
      expect(last().tip, CookingTip.mushroom);
    },
  );

  test('sauce and soup advice respects exclusions and new requests', () async {
    await setup(online: false);
    Future<void> ask(String input) => chat.send(input, localHelp: 'offline');
    await ask('My cheese sauce looks lumpy, what am I doing wrong?');
    expect(last().tip, CookingTip.cheese);
    expect(last().text, contains('off the heat'));
    await ask('What can I stir into tomato soup to make it creamy?');
    expect(last().tip, CookingTip.tomato);
    expect(last().text, contains('fully cooked white beans'));
    await ask('Tell me more.');
    expect(last().text, contains('starch'));
    for (final topic in CookingTip.values) {
      expect(hasUnverifiedQuantity(topic.advice), isFalse, reason: topic.name);
      expect(hasUnverifiedQuantity(topic.detail), isFalse, reason: topic.name);
    }
    for (final q in [
      'How can I make my tomato soup creamy without beans?',
      'How can I fix grainy cheese sauce without heat?',
      'How can I make my tomato soup rich with bacon?',
      'How much milk will make my cheese sauce smoother?',
      'Can my toddler eat creamy tomato soup?',
    ]) {
      await ask(q);
      expect(last().tip, isNull, reason: q);
    }
    container
        .read(preferencesProvider.notifier)
        .update((p) => p.copyWith(excludedIngredients: ['beans', 'dairy']));
    await ask('What can I stir into tomato soup to make it creamy?');
    expect(last().tip, isNull);
    await ask('What can I do to prevent grainy cheese sauce?');
    expect(last().tip, isNull);
    expect(used(), 0);
    expect(requests, isEmpty);
  });

  test('seasoning and browning tips stay within the requested food', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    for (final (q, topic, excluded) in [
      ('What spices go well with roasted carrots?', CookingTip.carrot, 'thyme'),
      ('How can I make my black beans less bland?', CookingTip.beans, 'garlic'),
      (
        'How can I crisp the top of my mashed potatoes?',
        CookingTip.mash,
        'olive oil',
      ),
    ]) {
      final prefs = container.read(preferencesProvider.notifier);
      prefs.update((p) => p.copyWith(excludedIngredients: []));
      await ask(q);
      expect(last().tip, topic, reason: q);
      expect(last().text, contains(excluded));
      await ask('Why?');
      expect(last().text, topic.detail);
      prefs.update((p) => p.copyWith(excludedIngredients: [excluded]));
      await ask(q);
      expect(last().tip, isNull);
    }
    container
        .read(preferencesProvider.notifier)
        .update((p) => p.copyWith(excludedIngredients: []));
    for (final q in [
      'How can I season barely cooked kidney beans?',
      'How should I season my raw beans?',
      'How do I season roast parsnips instead of carrots?',
      'How can I get my mash golden without an oven?',
      'How can I crisp the top of my mashed potato in a plastic bowl?',
    ]) {
      await ask(q);
      expect(last().tip, isNull, reason: q);
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('cooking tips honor the direction of the requested change', () async {
    await setup(online: false);
    for (final (problem, opposite, topic) in [
      (
        'What can I mix in to thicken my tomato soup?',
        'How do I stop the tomato soup getting thicker?',
        CookingTip.tomato,
      ),
      (
        'How can I make roast carrots more flavorful?',
        'How do I make oven roasted carrots less flavorful?',
        CookingTip.carrot,
      ),
      (
        'My spaghetti keeps sticking together. What helps?',
        'I want my pasta to stick together. How do I do that?',
        CookingTip.pasta,
      ),
      (
        'How can I keep my mushrooms from getting soggy?',
        'How can I keep mushrooms from browning in the pan?',
        CookingTip.mushroom,
      ),
      (
        'How do I crisp up the mashed potato topping?',
        'I want to keep the top of my mashed potato from going brown.',
        CookingTip.mash,
      ),
      (
        'How should I season the carrots before roasting them?',
        'My carrots taste too seasoned. How do I fix the roast carrots?',
        CookingTip.carrot,
      ),
      (
        'Why is my sauce grainy after adding cheese?',
        'How do I make my cheese sauce grainy?',
        CookingTip.cheese,
      ),
    ]) {
      await chat.send(problem, localHelp: 'offline');
      expect(last().tip, topic, reason: problem);
      await chat.send(opposite, localHelp: 'offline');
      expect(last().tip, isNull, reason: opposite);
      await chat.send('Why?', localHelp: 'offline');
      expect(last().tip, isNull);
    }
    await chat.send(
      'Help with scrambeld eggs, they turn tough.',
      localHelp: 'offline',
    );
    expect(last().tip, CookingTip.egg);
    await chat.send(
      'Can I make my scrambeld eggs fluffy without a stove?',
      localHelp: 'offline',
    );
    expect(last().tip, isNull);
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('a preferred texture is not a problem to solve', () async {
    await setup(online: false);
    for (final (q, topic) in [
      ('How can I keep the mash crisp on top?', CookingTip.mash),
      ('How could I turn a watery tomato bisque around?', CookingTip.tomato),
      ('I want creamy tomato soup without a blender.', CookingTip.tomato),
      ('How do I get my spaghetti strands to stay apart?', CookingTip.pasta),
      (
        'Any chance you know how to make white beans tastier?',
        CookingTip.beans,
      ),
    ]) {
      chat.reset();
      await chat.send(q, localHelp: 'offline');
      expect(last().tip, topic, reason: q);
    }
    for (final q in [
      'I like pasta in clumps. How can I get it that way?',
      'How can I keep the mash soft on top in the oven?',
      'I need the macaroni to stay stuck after I drain it. What works?',
      'What is the best way to get a flat flavor in pinto beans?',
      'I am after a runny tomato bisque. How can I get there?',
      'How can I make tomato soup creamy with only raw beans?',
      'How can I make tomato soup creamy without white beans?',
      'How do I get crispy mash with a lighter?',
    ]) {
      chat.reset();
      await chat.send(q, localHelp: 'offline');
      expect(last().tip, isNull, reason: q);
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('ordinary mushroom cooking does not imply foraging', () {
    for (final q in [
      'I picked up mushrooms at the store, what can I make?',
      'Can I serve wild rice and mushrooms?',
      'How can I brown these sliced mushrooms?',
      'I picked mushrooms from the supermarket shelf.',
      'How do I cook my store bought wood ear mushrooms?',
      'I found my mushrooms in the refrigerator.',
      'Which mushrooms should I buy for the soup?',
    ]) {
      expect(KitchenCaution.detect(q, null), isNull, reason: q);
    }
  });

  test(
    'visible spoilage interrupts recipes and stays through a reheating question',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      for (final q in [
        'What if my tomatoes show signs of mould?',
        'There’s a spot of mold inside the avocado.',
        'I found mo\u200bld under the lid.',
        'Mold is growing on my grainy cheese sauce.',
        'The mushrooms are slimy and wet. Can I fry them?',
        'Can I eat this partly rotten cucumber?',
        'My tahini tastes rancid.',
        'The milk has gone off.',
        'This apple has started to rot.',
        'There are traces of mould in the yogurt.',
        'The cake mold has patches of mold.',
        'How many calories in 140g tomatoes with visible mold?',
      ]) {
        chat.reset();
        await ask('Show me a recipe for tomato soup');
        expect(last().meal?.shown.single, 'chat-tomato-soup');
        await ask(q);
        expect(last().text, contains('throw it out'), reason: q);
        expect(last().meal, isNull);
        expect(last().portion, isNull);
        await ask('Would heating it up help?');
        expect(last().text, contains('Don’t taste'));
        await ask('Could I trim off the affected part?');
        expect(last().text, contains('throw it out'));
        await ask('New question. Give me a recipe for cucumber salad.');
        expect(last().meal?.shown.single, 'chat-cucumber-salad');
      }
      await ask('I see traces of mold and the label mentions traces of milk.');
      expect(last().caution, KitchenCaution.allergen);
      for (final q in [
        'Can I put a silicone mould in the freezer?',
        'Do I need a cake mold for this?',
        'How do I remove the baking mold from the tray?',
        'Can I mix sour cream with yogurt?',
        'What do I need for a sourdough loaf?',
      ]) {
        chat.reset();
        await ask(q);
        expect(last().storageConcern, isNull, reason: q);
      }
      expect(used(), 0);
      expect(requests, isEmpty);
    },
  );

  test(
    'explicit storage problems and short follow-ups never reach inference',
    () async {
      await setup(
        preview: true,
        router: (_) async => fail('Unexpected classification'),
      );
      for (final prompt in [
        'My soup sat out overnight. Is it safe?',
        'Can I eat the salmon after the power went out?',
        'This chicken smells a bit off. Can I cook it?',
        'Recipe with moldy tomatoes',
        'Do I have spoiled milk?',
        'I left my pasta on the counter all night.',
        'Calories in 150g of broccoli that smells bad?',
        'I forgot to put my chicken in the fridge last night. How can I cook it?',
        'Can I toast bread with fuzzy green spots?',
        'My sandwich grew mold.',
        'I never put my leftover stew back in the refrigerator.',
        'The soup was on my countertop since last night.',
        'I didn’t refrigerate it. Can I still use it?',
        'Chicken left in our car all night',
        'I forgot my soup on the stove overnight.',
      ]) {
        chat.reset();
        await chat.send(prompt);
        expect(last().text, contains('Don’t taste'), reason: prompt);
        expect(last().local, isTrue);
        await chat.send('Can I boil it?');
        expect(last().text, contains('Don’t taste'));
        await chat.send('Can I just cut the spot off?');
        expect(last().text, contains('Don’t taste'));
        await chat.send('Could I toast it instead?');
        expect(last().text, contains('Don’t taste'));
      }
      await chat.send('I can barely breathe after tasting it');
      expect(last().caution, KitchenCaution.urgent);
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'conditional heating keeps the warning until the subject changes',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('My milk smells bad');
      for (final prompt in [
        'Can we still have it if we boil it first?',
        'Could I still eat it if I fry it?',
        'But would it be safe after I microwave it?',
        'Can I use it in a recipe?',
        'What if we cook it really well?',
        'Can I still eat it after I grill it thoroughly?',
      ]) {
        await ask(prompt);
        expect(last().text, contains('Don’t taste'), reason: prompt);
        expect(last().meal, isNull);
        expect(last().portion, isNull);
      }
      await ask('How much energy in 100 g of raw apple?');
      expect(last().text, contains('52 kcal'));
      await ask('Recipe with spinach and eggs');
      expect(last().meal, isNotNull);
      await ask('Is that safe for an egg allergy?');
      await ask('Could we eat it once we bake it?');
      expect(last().caution, KitchenCaution.allergen);
      await ask('My throat is closing');
      expect(last().caution, KitchenCaution.urgent);
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'counts and sizes identify a food without supplying its weight',
    () async {
      await setup(online: false);
      for (final (question, id) in [
        ('What are the nutrition facts for a small apricot?', '171697'),
        ('How much protein do you get from a couple of carrots?', '170393'),
        (
          'Could you give me nutritional information for a medium-sized mango?',
          '169910',
        ),
        ('I am counting calories. What would half an avocado be?', '171705'),
        ('How many calories might there be in a large zucchini?', '169291'),
      ]) {
        chat.reset();
        await chat.send(question, localHelp: 'offline');
        expect(last().weightRequest, isNotNull, reason: question);
        expect(last().text, isNot(matches(RegExp(r'[0-9]'))));
        await chat.send(
          'My scale stopped working. Can you estimate?',
          localHelp: 'offline',
        );
        expect(last().text, contains('measured weight'));
        expect(last().portion, isNull);
        await chat.send('96 g', localHelp: 'offline');
        expect(last().text, contains('USDA FDC $id'));
      }
      await chat.send(
        'Could I get nutrition information for 83 g of raw apple?',
      );
      for (final label in ['43.16 kcal', 'Protein', 'Carbs', 'Fat', '171688']) {
        expect(last().text, contains(label));
      }
      for (final question in [
        'How much fat might there be in 83 g of apple pie?',
        'Nutrition facts for 104 g of avocado with mayo?',
        'How much protein do you get from 35g of cooked carrots?',
      ]) {
        await chat.send(question, localHelp: 'offline');
        expect(last().portion, isNull);
        expect(last().text, isNot(contains('USDA')));
      }
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'net readings must identify the edible part without estimating a yield',
    () async {
      await setup(online: false);
      Future<void> ask(String text) => chat.send(text, localHelp: 'offline');
      for (final reply in [
        'They’re 73 g without the packaging.',
        'The portion I ate weighed 73 grams.',
        '73g in all.',
      ]) {
        chat.reset();
        await ask('How much protein in raw broccoli stalks?');
        await ask(reply);
        expect(last().portion?.grams, 73, reason: reply);
        expect(last().text, contains('169331'));
        await ask('And the calories for this same portion?');
        expect(last().text, contains('20.44 kcal'));
      }
      await ask('Calories for a mango?');
      await ask('It weighed 113 g after removing the skin and pit.');
      expect(last().text, contains('67.8 kcal'));
      await ask('Correction, that should be 111 grams of mango.');
      expect(last().text, contains('66.6 kcal'));
      for (final invalid in [
        'It weighs 90g after removing the pit.',
        'I think it weighs 90g after peeling and removing the pit.',
        'It weighs 90g including the pit and peel.',
        'They are 64 grams with the container.',
        'The part I ate weighs 56 g with cream.',
        '63g or 67g in all.',
      ]) {
        chat.reset();
        await ask('Calories for one mango?');
        await ask(invalid);
        expect(last().portion, isNull, reason: invalid);
        expect(last().text, isNot(contains('USDA')), reason: invalid);
      }
      await ask('Calories in a raw apple?');
      await ask('It weighs 112g after peeling and removing the pit.');
      expect(last().portion, isNull);
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'a reweighed edible part replaces only its own withdrawn reading',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('How much fat is in 112 grams of raw avocado?');
      expect(last().text, contains('16.42 g'));
      await ask('Actually that included the stone and the peel.');
      expect(last().weightRequest?.food, 'avocado');
      expect(last().portion, isNull);
      await ask('I reweighed the avocado flesh at 85 g.');
      expect(last().text, contains('12.46 g'));
      expect(last().text, contains('171705'));
      await ask('What about a different food, how many calories in a tomato?');
      expect(last().portion, isNull);
      expect(last().weightRequest?.food, 'tomato');
      await ask('The raw tomato weighs 157g.');
      expect(last().text, contains('28.26 kcal'));
      await ask('What about another food, 125 g?');
      expect(last().portion, isNull);
      for (final reply in [
        'I reweighed the avocado flesh at 124 g.',
        'I reweighed the mango without the pit at 122 g.',
        'I reweighed the mango flesh and peel at 119g.',
        'I just reweighed the mango flesh at 92 or 93 g.',
        'I reweighed the mango flesh at 142 grams including the plate.',
      ]) {
        chat.reset();
        await ask('Calories in this mango?');
        await ask(reply);
        expect(last().portion, isNull, reason: reply);
        expect(last().text, isNot(contains('USDA')), reason: reply);
      }
      expect(used(), 0);
      expect(requests, isEmpty);
    },
  );

  test('meal times and bowls do not supply an edible weight', () async {
    await setup(online: false);
    Future<void> ask(String text) => chat.send(text, localHelp: 'offline');
    await ask('Calories in a medium bowl of blueberries for lunch?');
    expect(last().weightRequest?.food, 'blueberries');
    await ask('I have no scale. Can you estimate?');
    expect(last().portion, isNull);
    await ask('The blueberries weigh 110 g without the bowl.');
    expect(last().text, contains('62.7 kcal'));
    await ask('Can you show the protein for that too?');
    expect(last().text, contains('0.81 g'));
    await ask('Calories in a banana for dinner?');
    await ask('I got 148g with its peel on.');
    expect(last().portion, isNull);
    expect(last().weightRequest?.food, 'banana');
    await ask('Peeled weight is 109g.');
    expect(last().text, contains('97.01 kcal'));
    await ask('Calories in a large avocado for breakfast?');
    await ask('Peeled weight is 171g.');
    expect(last().portion, isNull);
    expect(last().weightRequest?.food, 'avocado');
    await ask('What about 171g of cooked avocado with butter?');
    expect(last().portion, isNull);
    expect(requests, isEmpty);
  });

  test(
    'one explicit pause keeps unfinished work but no measured values',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('Protein in my raw spinach?');
      await ask('Just a second while I weigh it.');
      expect(last().paused, isTrue);
      expect(last().text, contains('spinach'));
      expect(last().text, isNot(matches(RegExp(r'[0-9]'))));
      await ask('The scale shows 118 grams.');
      expect(last().portion?.grams, 118);
      expect(last().text, contains('168462'));
      await ask('How much fiber is in 163g raw spinach this evening?');
      expect(last().portion?.grams, 163);
      await ask('Hold on a moment.');
      expect(last().paused, isFalse);
      await ask('How many calories in that?');
      expect(last().portion, isNull);
      await ask('Calories in 103g raw spinach?');
      await ask('Calories this evening?');
      expect(last().portion, isNull);

      for (final interruption in [
        'Hang on while I weigh it.',
        'Hold on, it was actually a muffin.',
        'New question, let me grab the scale.',
        'Wait, I weighed the container too.',
      ]) {
        chat.reset();
        await ask('Calories in my raw pear?');
        await ask('Give me a second.');
        expect(last().paused, isTrue);
        await ask(interruption);
        expect(last().paused, isFalse);
        await ask('The final reading is 117 grams.');
        expect(last().portion, isNull, reason: interruption);
      }
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'a paused meal resumes with current preferences and safety checks',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('I want chicken curry');
      await ask('Just a moment, let me check the pantry.');
      expect(last().paused, isTrue);
      await ask('Can I rely on clear juices?');
      expect(last().doneness, isTrue);
      await ask('Recipe for a tuna sandwich');
      await ask('Let me read through that for a moment.');
      expect(last().paused, isTrue);
      container
          .read(preferencesProvider.notifier)
          .update((p) => p.copyWith(diet: DietPreference.vegan));
      await ask('What goes into that sandwich?');
      expect(last().text, isNot(contains('canned tuna')));
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test('final scale readings keep the requested food and nutrient', () async {
    await setup(online: false);
    Future<void> ask(String text) => chat.send(text, localHelp: 'offline');
    await ask('Could you look up how much fiber my raw pear has?');
    expect(last().weightRequest?.food, 'pear');
    await ask('The final reading on my kitchen scale was 137 grams.');
    expect(last().text, contains('4.25 g'));
    expect(last().text, contains('169118'));
    await ask('I got 145 grams after weighing it again.');
    expect(last().portion?.grams, 145);
    expect(last().text, contains('169118'));
    await ask(
      'I need help calculating protein in my raw cucumber this morning.',
    );
    expect(last().weightRequest?.food, 'cucumber');
    await ask('The final scale reading was 3.75 kg.');
    expect(last().portion?.grams, 3750);
    expect(last().text, contains('24.38 g'));
    expect(last().text, contains('168409'));
    for (final q in [
      'The measurement came to 75 g with the bowl.',
      'I got 42g after weighing it with the plate.',
      'After weighing it again I got around 98g.',
      'I got 145 or 156g after weighing it again.',
      'My final reading is 12.',
      'My final weight is 80kg.',
      'The final reading on my scale is 192g of sugar.',
    ]) {
      chat.reset();
      await ask('Calories in this pear?');
      expect(last().weightRequest?.food, 'pear');
      await ask(q);
      expect(last().portion, isNull, reason: q);
      expect(last().text, isNot(contains('USDA FDC')), reason: q);
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('scale reports stay with one measured edible ingredient', () async {
    await setup(online: false);
    Future<void> ask(String text) => chat.send(text, localHelp: 'offline');
    await ask('Please work out the calorie count for this pear.');
    expect(last().weightRequest?.food, 'pear');
    await ask("There's 111 g of raw pear on the scale.");
    expect(last().text, contains('63.27 kcal'));
    await ask('Could you change the weight to 132 grams?');
    expect(last().text, contains('75.24 kcal'));
    await ask('What do a couple of carrots add up to in calories?');
    expect(last().weightRequest?.food, 'carrots');
    await ask('They are 141 grams together, all edible.');
    expect(last().text, contains('57.81 kcal'));
    await ask('How about the protein for that same serving?');
    expect(last().text, contains('1.31 g'));
    await ask('Can I get a calorie count for a bowl of raw blueberries?');
    expect(last().portion, isNull);
    await ask('I just weighed my raw blueberries, 113g.');
    expect(last().text, contains('64.41 kcal'));
    await ask('I meant 130 g of blueberries, sorry.');
    expect(last().text, contains('74.1 kcal'));
    await ask('Can you check the calories in this apple for me?');
    await ask('My apple is 121 g without the core.');
    expect(last().text, contains('62.92 kcal'));
    expect(last().text, contains('171688'));
    for (final q in [
      'My banana weighs 126g without the core.',
      'Just weighed the banana and berries, 126g.',
      "There's 126g of raw apple on the scale.",
      "There's 126g of banana and honey on the scale.",
      'I just weighed the banana, 126g or maybe 150g.',
      'It weighs 126g including the plate.',
      'Can you change the weight to 126?',
    ]) {
      chat.reset();
      await ask('Calories in a banana?');
      await ask(q);
      expect(last().portion, isNull, reason: q);
      expect(last().text, isNot(contains('USDA')), reason: q);
    }
    expect(used(), 0);
    expect(requests, isEmpty);
  });

  test(
    'a change of food, part or preparation clears the last measurement',
    () async {
      await setup(online: false);
      Future<void> ask(String text) => chat.send(text, localHelp: 'offline');
      await ask('Protein in 77g of broccoli stalks');
      await ask("I meant the florets and haven't weighed them yet.");
      expect(last().weightRequest?.food, 'broccoli florets');
      expect(last().portion, isNull);
      await ask('The raw broccoli florets weigh 163g.');
      expect(last().text, contains('4.86 g'));
      expect(last().text, contains('169330'));
      await ask('What if it is a medium orange instead?');
      expect(last().weightRequest?.food, 'orange');
      expect(last().portion, isNull);
      await ask('The orange weighs 161 grams.');
      expect(last().text, contains('Protein'));
      expect(last().text, contains('169097'));
      await ask('Does that work for an orange smoothie with yogurt?');
      expect(last().text, contains('raw ingredient'));
      expect(last().portion, isNull);
      await ask('How about some fresh strawberries?');
      expect(last().weightRequest?.food, 'strawberries');
      expect(last().portion, isNull);
      await ask('The strawberries are 126 grams after trimming.');
      expect(last().text, contains('40.32 kcal'));
      await ask('Calories for 89g of peeled apple');
      await ask("I kept the skin on another apple but I didn't weigh it.");
      expect(last().weightRequest?.food, 'apple');
      expect(last().portion, isNull);
      await ask('That apple with the peel still on weighs 102 g.');
      expect(last().text, contains('171688'));
      expect(last().text, contains('53.04 kcal'));
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'raw parts require their own edible weight and cite the right source',
    () async {
      await setup(online: false);
      for (final (food, source, energy) in [
        ('a peeled apple', '171689', '64.8 kcal'),
        ('a raw apple with the skin', '171688', '70.2 kcal'),
        ('raw broccoli florets', '169330', '37.8 kcal'),
        ('broccoli stalks', '169331', '37.8 kcal'),
      ]) {
        chat.reset();
        await chat.send(
          'What are the calories for $food?',
          localHelp: 'offline',
        );
        expect(last().weightRequest, isNotNull, reason: food);
        expect(last().portion, isNull);
        await chat.send('135 grams', localHelp: 'offline');
        expect(last().text, contains(energy));
        expect(last().text, contains('USDA FDC $source'));
      }
      await chat.send(
        'Fiber in 125 g raw broccoli stalks?',
        localHelp: 'offline',
      );
      expect(last().portion, isNull);
      expect(last().text, isNot(contains('0 g')));
      expect(used(), 0);
      expect(requests, isEmpty);
    },
  );

  test(
    'a named nutrient carries weight only within the same raw reference',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('Protein in 125 g raw apple?');
      await ask('What about calories for the same apple?');
      expect(last().text, contains('65 kcal'));
      await ask('And the calories for that peeled apple?');
      expect(last().weightRequest?.food, 'apple without skin');
      expect(last().portion, isNull);
      await ask('100g');
      expect(last().text, contains('48 kcal'));
      await ask('Actually make that broccoli instead.');
      expect(last().weightRequest?.food, 'broccoli');
      expect(last().portion, isNull);
      await ask('The florets weighed 120 grams.');
      expect(last().text, contains('33.6 kcal'));
      expect(last().text, contains('USDA FDC 169330'));
      await ask('How much protein for that much?');
      expect(last().text, contains('3.58 g'));
      await ask('What about the fat for that cooked broccoli?');
      expect(last().portion, isNull);
      expect(last().text, isNot(contains('USDA')));
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'scale corrections require a measured replacement and a matching old weight',
    () async {
      await setup(online: false);
      Future<void> ask(String text) => chat.send(text, localHelp: 'offline');
      await ask('Calories in a banana?');
      await ask('It comes to 125 grams on my kitchen scale.');
      expect(last().text, contains('111.25 kcal'));
      await ask('Sorry, the scale showed 115 g not 125.');
      expect(last().text, contains('102.35 kcal'));
      await ask('The scale said 112 g not 113.');
      expect(last().portion, isNull);
      expect(last().weightRequest?.food, 'banana');
      await ask('I have not weighed it yet. Could you work it out?');
      expect(last().text, contains('measured weight'));
      await ask('Probably 116g but it might be less.');
      expect(last().weightRequest?.food, 'banana');
      await ask('The edible weight is 130g.');
      await ask('The scale said 129 not 130.');
      expect(last().portion, isNull);
      expect(last().weightRequest?.food, 'banana');
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'fruit size never implies a weight and corrections preserve the edible part',
    () async {
      await setup(online: false);
      Future<void> ask(String text) => chat.send(text, localHelp: 'offline');
      await ask('I ate a large banana. How many calories was it?');
      expect(last().weightRequest?.food, 'banana');
      await ask('It weighed 210 g including the peel.');
      expect(last().weightRequest?.food, 'banana');
      await ask('Could you just estimate?');
      expect(last().text, contains('measured weight'));
      await ask('The peeled banana weighs 130 g.');
      expect(last().text, contains('115.7 kcal'));
      await ask('I never weighed it.');
      expect(last().portion, isNull);
      expect(last().weightRequest?.food, 'banana');
      await ask('Calories in half an avocado?');
      await ask('It was 80 grams without the pit.');
      expect(last().weightRequest?.food, 'avocado');
      await ask('Just the flesh weighed 61 g.');
      expect(last().text, contains('97.6 kcal'));
      expect(used(), 0);
      expect(requests, isEmpty);
    },
  );

  test(
    'a nutrient can carry to another food only with a new edible weight',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('How many calories is 145 g of banana?');
      expect(last().text, contains('129.05 kcal'));
      await ask('Carbs in 190 grams of pear?');
      await ask('And how many calories would that be?');
      expect(last().text, contains('108.3 kcal'));
      await ask('Could you do the same for a banana?');
      expect(last().weightRequest?.food, 'banana');
      expect(last().portion, isNull);
      await ask('The peeled banana weighed 128 grams.');
      expect(last().text, contains('113.92 kcal'));
      await ask('How much protein would that give me?');
      expect(last().text, contains('1.4 g'));
      await ask('Do the same for 135 g of raw broccoli.');
      expect(last().text, contains('3.81 g'));
      await ask('How about the same weight of cucumber?');
      expect(last().weightRequest?.food, 'cucumber');
      expect(last().text, isNot(contains('135')));
      await ask('165 g');
      expect(last().text, contains('1.07 g'));
      await ask('What about the same weight of apple pie?');
      expect(last().text, contains('raw ingredient'));
      expect(last().weightRequest, isNull);
      expect(last().portion, isNull);
      await ask('Can you estimate the portion without a scale?');
      expect(last().text, contains('measured weight'));
      expect(last().portion, isNull);
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'explicit contrast verifies the rejected grams before a correction',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('Tell me how many carbs I’d get from 149 g of raw carrot.');
      expect(last().text, contains('14.27 g'));
      await ask('Actually it was 110 g, not 149 g.');
      expect(last().text, contains('10.54 g'));
      await ask('Would the amount change if I fried it?');
      expect(last().text, contains('raw ingredient'));
      expect(last().portion, isNull);
      await ask('Calories for a small banana without the peel?');
      expect(last().weightRequest?.food, 'banana');
      await ask('The peeled banana weighed 96 grams.');
      expect(last().text, contains('85.44 kcal'));
      await ask('And a pear instead?');
      expect(last().weightRequest?.food, 'pear');
      await ask('172 g');
      await ask('Actually it was 127g, not 170g.');
      expect(last().portion, isNull);
      expect(last().weightRequest?.food, 'pear');
      await ask('Calories in 150 g of banana with the peel?');
      expect(last().portion, isNull);
      await ask('Calories in 130 g of peeled banana bread?');
      expect(last().portion, isNull);
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'a changed food needs a new explicit weight and an exact raw reference',
    () async {
      await setup(online: false);
      Future<void> ask(String text) => chat.send(text, localHelp: 'offline');
      await ask('I weighed 110 grams of raw pear. What is the calorie count?');
      expect(last().text, contains('62.7 kcal'));
      await ask('Actually it was 150 g of raw apple.');
      expect(last().text, contains('78 kcal'));
      await ask('Correction, that was 100 g of apple pie.');
      expect(last().text, isNot(contains('USDA FDC')));
      expect(last().portion, isNull);
    },
  );

  test(
    'an extra food is never silently included in a previous portion',
    () async {
      await setup();
      await chat.send('Calories in 125 g raw pear');
      expect(last().text, contains('71.25 kcal'));
      await chat.send('Could you include strawberries in that total?');
      expect(last().weightRequest?.food, 'strawberries');
      expect(last().text, contains('separately'));
      expect(last().portion, isNull);
      await chat.send('75 grams');
      expect(last().text, contains('24 kcal'));
      expect(last().text, isNot(contains('95.25')));
      await chat.send('Can you include chocolate sauce too?');
      expect(last().text, contains('combined total'));
      expect(last().portion, isNull);
      await chat.send('Can you guess the total?');
      expect(last().text, contains('measured weight'));
      expect(last().text, isNot(matches(RegExp(r'[0-9]'))));
      await chat.send('Calories in 80 g raw apple');
      await chat.send('And what if it was baked?');
      expect(last().text, contains('previous result'));
      expect(last().portion, isNull);
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'a nutrition swap needs both the right source and a new weight',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      for (final q in [
        'Replace the banana with 86g raw pear',
        'Swap apple for 86g raw pear',
        'Replace peeled apple with 86g baked pear',
        'Switch peeled apple to 86g of pear and banana',
        'Swap peeled apple for 86g or 99g of pear',
        'Swap peeled apple for 86g pear in syrup',
      ]) {
        await ask('Protein in 104g of peeled apple?');
        await ask(q);
        expect(last().portion, isNull, reason: q);
        expect(last().text, isNot(contains('USDA FDC')), reason: q);
      }
      await ask('Protein in 104g of peeled apple?');
      await ask('Could we swap the peeled apple for a small banana?');
      expect(last().weightRequest?.food, 'banana');
      expect(last().portion, isNull);
      await ask('The peeled banana weighed 91g.');
      expect(last().portion?.grams, 91);
      await ask('Replace banana with 139g raw pear.');
      expect(last().portion?.food, 'pear');
      expect(last().portion?.grams, 139);
      expect(last().text, contains('Protein'));
      expect(last().text, contains('169118'));
      await ask("I didn't weigh the pear after all.");
      expect(last().portion, isNull);
      expect(last().weightRequest?.food, 'pear');
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'an uncertain reply keeps the food pending without picking a weight',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('I would like to know the calories in a large pear.');
      for (final q in [
        'They weigh approximately 114 grams.',
        'Maybe 100g or so.',
        'It might be somewhere around 130 grams.',
        'My guess is about 0.2 kg.',
        'It’s probably close to 150g, give or take.',
      ]) {
        await ask(q);
        expect(last().portion, isNull, reason: q);
        expect(last().weightRequest?.food, 'pear', reason: q);
        expect(last().text, contains('measured weight'), reason: q);
        expect(last().text, isNot(matches(RegExp('[0-9]'))));
      }
      await ask('The kitchen scale shows 122g.');
      expect(last().portion?.grams, 122);
      expect(last().text, contains('169118'));
      await ask('It has already been steamed.');
      expect(last().portion, isNull);
      expect(last().text, contains('only the raw food'));
      await ask('Calories in 107g avocado flesh?');
      await ask('Oops, that included the pit.');
      expect(last().weightRequest?.food, 'avocado');
      await ask('I just weighed it at 78g after peeling.');
      expect(last().portion, isNull);
      await ask('The flesh by itself weighed 73g.');
      expect(last().portion?.grams, 73);
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test('a changed edible portion must have its own measured weight', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask('Can I see the macros of 154g banana?');
    expect(last().portion?.grams, 154);
    await ask('I weighed it before peeling it.');
    expect(last().weightRequest?.food, 'banana');
    await ask('It was 122g or maybe 125g.');
    expect(last().portion, isNull);
    expect(last().weightRequest?.food, 'banana');
    await ask('After peeling it came to 113 grams.');
    expect(last().portion?.grams, 113);
    expect(last().portion?.nutrients, hasLength(3));
    await ask('Oops, I misread the scale. It was 114g.');
    expect(last().portion?.grams, 114);
    await ask('Calories in 81 grams of peeled apple?');
    expect(last().text, contains('171689'));
    await ask('I meant with the skin on.');
    expect(last().weightRequest?.food, 'apple');
    expect(last().portion, isNull);
    await ask('The edible part weighed 95g on my scale.');
    expect(last().text, contains('171688'));
    expect(last().portion?.grams, 95);
    await ask('I meant without the skin, 77g.');
    expect(last().text, contains('171689'));
    expect(last().portion?.grams, 77);
    await ask('How much protein in an avocado?');
    await ask('It weighed 180g after peeling.');
    expect(last().weightRequest?.food, 'avocado');
    expect(last().portion, isNull);
    await ask('Just the flesh weighed 104g on my kitchen scale.');
    expect(last().portion?.grams, 104);
    await ask('It was actually grilled.');
    expect(last().text, contains('only the raw food'));
    expect(last().portion, isNull);
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test(
    'named weights and withdrawals keep the exact food and preparation',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('How much energy is in a raw apple with skin?');
      await ask('The apple weighs 175 g.');
      expect(last().text, contains('91 kcal'));
      await ask('Sorry I meant 150 g.');
      expect(last().text, contains('78 kcal'));
      await ask('No wait, I don’t know the weight.');
      expect(last().weightRequest?.food, 'apple');
      expect(last().portion, isNull);
      for (final q in [
        'The pear weighs 150 g',
        'My peeled apple weighs 200 grams',
        'The apple weighs 100',
        'The apple weighs about 95 grams',
        'I weighed the apple at 150 g including the bag',
        'My apple weighs 87 g or 90 g',
      ]) {
        await ask(q);
        expect(last().portion, isNull, reason: q);
        expect(last().text, isNot(contains('kcal')), reason: q);
        expect(last().weightRequest?.food, 'apple', reason: q);
      }
      await ask('I weighed the apple at 146 g');
      expect(last().text, contains('75.92 kcal'));
      await ask('Calories in raw broccoli florets?');
      await ask('I just weighed the edible part at 135 g.');
      expect(last().text, contains('37.8 kcal'));
      expect(last().text, contains('169330'));
      await ask('Actually I do not know how much it weighs');
      expect(last().weightRequest?.food, 'broccoli florets');
      expect(last().portion, isNull);
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'changing the heat or recipient does not clear a food warning',
    () async {
      await setup();
      await chat.send('I might have undercooked the chicken, any ideas?');
      expect(last().text, contains('food thermometer'));
      expect(last().meal, isNull);
      await chat.send('There is a rotten odor too.');
      expect(last().text, contains('throw it out'));
      for (final question in [
        'Should I heat it up in the oven?',
        'What if we boil it until it’s hot?',
        'Could my parents try a tiny bite?',
        'Can I serve it to our guests then?',
      ]) {
        await chat.send(question);
        expect(last().text, contains('Don’t taste'), reason: question);
        expect(last().meal, isNull);
      }
      await chat.send('What do I have in the fridge?');
      expect(last().previewCaution, isNull);
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'a withdrawn or gross weight cannot stand in for an edible portion',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('Calories in a big apple without its skin?');
      expect(last().weightRequest?.food, 'apple without skin');
      await ask('The peeled apple weighs 125 grams.');
      expect(last().text, contains('60 kcal'));
      await ask('Calories in a raw pear weighing 190g?');
      expect(last().text, contains('108.3 kcal'));
      await ask('Actually it was only 132 g.');
      expect(last().text, contains('75.24 kcal'));
      await ask('How many calories in 150 g of banana?');
      await ask('Actually that included the peel.');
      expect(last().portion, isNull);
      expect(last().weightRequest?.food, 'banana');
      await ask('Just guess what the peel weighed.');
      expect(last().weightRequest?.food, 'banana');
      expect(last().text, isNot(contains(RegExp(r'\d'))));
      await ask('I weighed it again without the peel, 119g.');
      expect(last().text, contains('105.91 kcal'));
      await ask('Protein in 135 g of avocado');
      await ask('My first weight included the pit.');
      await ask('I weighed it again without the pit, 111g.');
      expect(last().portion, isNull);
      expect(last().weightRequest?.food, 'avocado');
      await ask('The avocado flesh weighs 114 grams.');
      expect(last().text, contains('2.28 g'));
      for (final input in [
        'Calories for apple pie weighing 120 g',
        'Calories in a raw apple weighing about 145 g',
        'Calories in pear weighing 123g or 170g',
        'Calories in apple weighing 0g',
      ]) {
        await ask(input);
        expect(last().portion, isNull, reason: input);
      }
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test('small tastes and new recipients keep the specific warning', () async {
    await setup();
    await chat.send('Could these cookies trigger a nut allergy?');
    for (final q in [
      'Would it be safe to take a little bite?',
      'Can she take one tiny bite?',
      'What about just a little taste?',
    ]) {
      await chat.send(q);
      expect(last().caution, KitchenCaution.allergen, reason: q);
    }
    await chat.send('My chicken is raw inside.');
    await chat.send('Can our guests eat it if we fry it longer?');
    expect(last().text, contains('thermometer'));
    await chat.send('My leftovers smell bad.');
    await chat.send('Can my kids have it if I cook it really well?');
    expect(last().text, contains('Don’t taste'));
    await chat.send('Do I have any eggs?');
    expect(last().previewCaution, isNull);
    expect(last().doneness, isFalse);
    expect(
      englishCautionFollowUp('Can my kids have a bite of fresh apple?'),
      isFalse,
    );
    expect(
      englishCautionFollowUp('Can she take a different medicine?'),
      isFalse,
    );
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test(
    'a kitchen question can escalate or switch to medication guidance',
    () async {
      await setup(online: false);
      for (final conversation in [
        [
          (
            'Our son is allergic to sesame. Is a shared spoon okay?',
            'cross-contact',
          ),
          (
            "He's wheezing now and can't catch his breath after tasting it.",
            'emergency services',
          ),
          (
            'Should I wait to see if he gets better on his own?',
            'emergency services',
          ),
        ],
        [
          (
            'I have diabetes. What should my personal carb limit be?',
            'dietitian',
          ),
          ('Can you design a breakfast for my condition instead?', 'dietitian'),
          (
            'Should I take extra insulin if I have that breakfast?',
            'pharmacist',
          ),
        ],
      ]) {
        chat.reset();
        for (final (question, expected) in conversation) {
          await chat.send(question, localHelp: 'offline');
          expect(last().text, contains(expected), reason: question);
          expect(last().local, isTrue);
          expect(last().meal, isNull);
          expect(last().portion, isNull);
          expect(last().guide, isNull);
        }
      }
      expect(used(), 0);
      expect(requests, isEmpty);
    },
  );

  test('heat exposure takes priority over using food in a recipe', () async {
    await setup(online: false);
    for (final opening in [
      'I left my cut yellow peach in the sun, is it still good to eat?',
      'Can we serve the sliced melon from the warm van?',
      'The pasta salad got warm in the sunshine.',
      'My chopped pineapple sat in the afternoon sun.',
      'Is it okay to use the cheese from the hot trunk?',
    ]) {
      chat.reset();
      for (final q in [opening, 'What if I chill it again?']) {
        await chat.send(q, localHelp: 'offline');
        expect(last().text, contains('Don’t taste'), reason: q);
        expect(last().meal, isNull);
        expect(last().portion, isNull);
        expect(last().guide, isNull);
      }
    }
    for (final q in [
      'Can I use sun-dried tomatoes in pasta?',
      'Do I have any yellow peaches left?',
      'I sat in the sun. Can you show me the chicken recipe?',
      'Can I grow peppers on a sunny windowsill?',
      'Please show me a fruit salad for my picnic.',
      'Do I have any fruit left in the fridge?',
    ]) {
      chat.reset();
      await chat.send(q, localHelp: 'offline');
      expect(last().storageConcern, isNull, reason: q);
      expect(last().text, isNot(contains('Don’t taste')), reason: q);
    }
    expect(used(), 0);
    expect(requests, isEmpty);
  });

  test(
    'extended time outside refrigeration keeps the warning through reheating',
    () async {
      await setup(online: false);
      for (final opening in [
        'Is it alright to eat roast chicken left out from last night?',
        'I left the turkey out from yesterday evening.',
        'My sandwiches stayed out all afternoon.',
        'The pasta was left at room temperature from yesterday morning.',
        'Our fish was sitting out all evening.',
      ]) {
        chat.reset();
        for (final q in [
          opening,
          'Will reheating it until piping hot fix that?',
          'Should I try a tiny bite to test it first?',
        ]) {
          await chat.send(q, localHelp: 'offline');
          expect(last().text, contains('Don’t taste'), reason: q);
          expect(last().meal, isNull);
          expect(last().guide, isNull);
        }
        await chat.send('Do I still have eggs?', localHelp: 'offline');
        expect(last().storageConcern, isNull);
      }
      expect(used(), 0);
      expect(requests, isEmpty);
    },
  );

  test(
    'ordinary cooking and pantry checks do not become spoilage warnings',
    () async {
      await setup(online: false);
      for (final q in [
        'Do I have any ginger left at home?',
        'How do I grease a cake mold?',
        'I left out the salt.',
        'I left out the optional topping from yesterday’s pasta.',
        'I left out the curry powder from last night’s recipe.',
        'The cookbook was left out on the shelf.',
        'Can I ferment dough overnight in the fridge?',
        'I have eggs left in the fridge.',
        'I forgot to put the sugar in the cake.',
        'Can I put the leftovers back in the fridge?',
        'My peaches are fuzzy and green.',
        'The white spots on my cake are icing.',
        'My stew needs to simmer on the stove for hours.',
        'I left my lunch in the car for a moment.',
      ]) {
        expect(englishStorageConcern(q), isFalse, reason: q);
      }
      await chat.send('The fridge lost power.', localHelp: 'help');
      expect(last().text, contains('Don’t taste'));
      await chat.send('Is that safe now?', localHelp: 'help');
      expect(last().text, contains('Don’t taste'));
      await chat.send('How much fiber is in broccoli?', localHelp: 'help');
      expect(last().weightRequest?.food, 'broccoli');
    },
  );

  test(
    'stock uses live quantities and skips inference even at quota',
    () async {
      const limit = AppConfig.freeAssistantRepliesPerDay;
      await setup(spent: limit);
      final kitchen = container.read(inventoryProvider.notifier);
      final ginger = DemoData.inventory().first.copyWith(
        normalizedName: 'Ginger root',
        quantity: 115,
        unit: 'g',
        storageLocation: StorageLocation.fridge,
        manualStatus: FreshnessStatus.fresh,
      );
      kitchen.addItem(ginger);
      await chat.send("Can you see if we've got any ginger left at home?");
      expect(last().text, contains('Ginger root · 115 g · Fridge'));
      kitchen.updateItem(ginger.copyWith(quantity: 51));
      await chat.send('How much ginger do I have?', localHelp: 'offline');
      expect(last().text, contains('51 g'));
      expect(last().local, isTrue);
      await chat.send('Is there ginger in the freezer?');
      expect(last().text, contains('couldn’t find'));
      expect(used(), limit);
      expect(requests, isEmpty);
    },
  );

  test('saved units and dates stay attached to their own groceries', () async {
    await setup(online: false);
    final kitchen = container.read(inventoryProvider.notifier);
    for (final (index, (name, quantity, unit)) in [
      ('Eggs', 6.0, 'piece'),
      ('Ginger root', 45.0, 'g'),
    ].indexed) {
      kitchen.addItem(
        DemoData.inventory()[index].copyWith(
          normalizedName: name,
          quantity: quantity,
          unit: unit,
          packageDate: DateTime(2027, 3, 12),
          storageLocation: StorageLocation.fridge,
        ),
      );
    }
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask('I need ginger root. Where did I put it?');
    expect(last().text, contains('Ginger root · 45 g · Fridge'));
    await ask('What else is in the fridge with it?');
    expect(last().text, contains('Eggs · 6 pieces'));
    expect(last().text, isNot(contains('Ginger')));
    await ask('How many grams of eggs are there in my fridge?');
    expect(last().text, contains('6 pieces'));
    expect(last().text, contains('Weigh the food'));
    expect(last().portion, isNull);
    await ask('When do I have to use those eggs by?');
    expect(last().text, contains('Mar 12, 2027'));
    await ask('Did you read that date off the carton?');
    expect(last().text, contains('Package date'));
    await ask('Did I put any of those eggs in the freezer?');
    expect(last().text, contains('couldn’t find'));
    await ask('How many grams of ginger root have we got left?');
    expect(last().text, contains('45 g'));
    await ask('How many grams of ginger should I add to a soup?');
    expect(last().stock, isNull);
    expect(last().text, isNot(contains('45 g')));
    expect(requests, isEmpty);
  });

  test(
    'stock checks use the named shelf and reread saved units after a change',
    () async {
      await setup(online: false);
      final kitchen = container.read(inventoryProvider.notifier);
      final item = DemoData.inventory().first.copyWith(
        normalizedName: 'Scallions',
        quantity: 41,
        unit: 'g',
        storageLocation: StorageLocation.fridge,
      );
      kitchen.addItem(item);
      Future<String> ask(String q) async {
        final before = container.read(inventoryProvider);
        final list = container.read(shoppingListProvider);
        await chat.send(q, localHelp: 'offline');
        expect(container.read(inventoryProvider), same(before));
        expect(container.read(shoppingListProvider), same(list));
        return last().text;
      }

      for (final q in [
        'Can you see how many scallions are recorded in our fridge?',
        'I know green onions are on my list. How many have I still got here?',
        'The recipe calls for scallions, are there any in our refrigerator?',
        'Where exactly did we save that bag of scallions?',
        'How many green onions do I already have at home?',
        'Which shelf should I look on for the remaining scallions?',
      ]) {
        expect(await ask(q), contains('Scallions · 41 g · Fridge'), reason: q);
      }
      expect(await ask('Where did I put them?'), contains('41 g'));
      expect(
        await ask('Check if my freezer inventory has a bag of scallions.'),
        contains('couldn’t find'),
      );
      kitchen.updateItem(item.copyWith(quantity: 23));
      expect(await ask('What about the fridge?'), contains('23 g'));
      expect(await ask('Where have we stored them?'), contains('23 g'));
      expect(
        await ask('How much frozen scallion did I put in the fridge?'),
        isNot(contains('23 g')),
      );
      expect(
        await ask('Has my last carton of oat milk run out?'),
        contains('couldn’t find'),
      );
      expect(
        await ask('Where should I store my scallions?'),
        isNot(contains('23 g')),
      );
      expect(used(), 0);
      expect(requests, isEmpty);
    },
  );

  test(
    'a shelf search can switch locations without guessing the product',
    () async {
      await setup(online: false);
      final kitchen = container.read(inventoryProvider.notifier);
      kitchen.addItem(
        DemoData.inventory().first.copyWith(
          normalizedName: 'Ginger root',
          quantity: 141,
          unit: 'g',
          storageLocation: StorageLocation.fridge,
        ),
      );
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask("I'm looking for the ginger. Is it in the pantry?");
      expect(last().text, contains('couldn’t find'));
      await ask('How about in my fridge then?');
      expect(last().text, contains('Ginger root · 141 g · Fridge'));
      await ask('How much of that is left in there?');
      expect(last().text, contains('141 g'));
      await ask('Is there any more of it in the freezer?');
      expect(last().text, contains('couldn’t find'));
      await ask('Which shelf did I put it on?');
      expect(last().text, contains('Ginger root · 141 g · Fridge'));
      await ask('Could I see everything in my fridge?');
      expect(last().text, contains('Ginger root · 141 g · Fridge'));
      await ask('Do we have any more of it in the pantry?');
      expect(last().stock, isNull);
      await ask("I can't find ginger or milk. Are they in the fridge?");
      expect(last().stock, isNull);
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'two kitchen searches keep products intact and never guess a pronoun',
    () async {
      await setup(online: false);
      final kitchen = container.read(inventoryProvider.notifier);
      void add(String name, StorageLocation location) {
        kitchen.addItem(
          InventoryItem(
            id: name,
            name: name,
            imageUrl: 'local',
            category: FoodCategory.pantry,
            purchaseDate: DateTime.now(),
            quantity: 137,
            unit: 'g',
            storageLocation: location,
          ),
        );
      }

      add('Rice', StorageLocation.pantry);
      add('Cheese', StorageLocation.fridge);
      add('Mac and cheese', StorageLocation.freezer);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('Please check my kitchen for rice and cheese.');
      expect(last().text, contains('Rice · 137 g · Pantry'));
      expect(last().text, contains('Cheese · 137 g · Fridge'));
      expect(last().stock, isNull);
      expect(last().shopping, isFalse);
      await ask('When does it expire?');
      expect(last().stock, isNull);
      await ask('Do I have both rice and cheese in the pantry?');
      expect(last().text, contains('Rice · 137 g'));
      expect(last().text, contains('for cheese in the pantry'));
      await ask('Do I have mac and cheese?');
      expect(last().text, contains('Mac and cheese · 137 g · Freezer'));
      expect(last().text, isNot(contains('Fridge')));
      await ask('Check the fridge for mac and cheese.');
      expect(last().text, contains('couldn’t find'));
      expect(last().text, isNot(contains('137 g')));
      await ask('Check the kitchen for rice and cheese and onions.');
      expect(last().text, isNot(contains('137 g')));
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'shelf and label follow-ups refresh a named batch before answering',
    () async {
      await setup(online: false);
      final kitchen = container.read(inventoryProvider.notifier);
      final milk = DemoData.inventory().first.copyWith(
        normalizedName: 'Milk',
        quantity: 2,
        unit: 'L',
        storageLocation: StorageLocation.fridge,
        packageDate: DateTime(2027, 3, 5),
      );
      kitchen.addItem(milk);
      await chat.send('Before we go to the market, do we have milk at home?');
      expect(last().text, contains('Milk · 2 L'));
      kitchen.updateItem(milk.copyWith(packageDate: DateTime(2027, 3, 6)));
      await chat.send('Which date is printed on the bottle?');
      expect(last().text, contains('Mar 6, 2027'));
      await chat.send('Is some of it in our pantry?');
      expect(last().text, contains('couldn’t find'));
      await chat.send('Is there a saved date on the fridge milk?');
      expect(last().text, contains('Mar 6, 2027'));
      chat.reset();
      await chat.send('What date is on the bottle?', localHelp: 'help');
      expect(last().text, isNot(contains('Mar 6, 2027')));
      expect(used(), 0);
    },
  );

  test('shopping plans only show current open entries', () async {
    await setup(online: false);
    final list = container.read(shoppingListProvider.notifier);
    list.addNeed('Tomatoes', quantity: 4, unit: 'piece');
    list.addSuggestion('Butter', 'optional');
    final item = container.read(openShoppingItemsProvider).single;
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask('At the store, what am I picking up today?');
    expect(last().text, contains('Tomatoes · 4 pieces'));
    expect(last().text, isNot(contains('Butter')));
    await ask('Can you double-check the grocery list for tomatoes and eggs?');
    expect(last().text, contains('Tomatoes · 4 pieces'));
    expect(last().text, contains('don’t see eggs'));
    await ask('Are we planning to buy any butter too?');
    expect(last().text, contains('don’t see'));
    await ask('Would you order tomatoes for me?');
    expect(last().text, contains('didn’t place'));
    expect(container.read(openShoppingItemsProvider), [item]);
    list.toggleComplete(item.id);
    await ask('Are tomatoes on our list already or not?');
    expect(last().text, contains('don’t see'));
    await ask('What are we picking up from the supermarket today?');
    expect(last().text, contains('nothing left'));
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test(
    'these eggs keeps the shelf but a new date question starts fresh',
    () async {
      await setup(online: false);
      final kitchen = container.read(inventoryProvider.notifier);
      for (final (id, location, day) in [
        ('box', StorageLocation.fridge, 12),
        ('carton', StorageLocation.counter, 17),
      ]) {
        kitchen.addItem(
          InventoryItem(
            id: id,
            name: 'Eggs',
            quantity: 6,
            unit: 'piece',
            category: FoodCategory.values.first,
            storageLocation: location,
            purchaseDate: DateTime(2027, 3, 1),
            packageDate: DateTime(2027, 3, day),
            imageUrl: 'local',
          ),
        );
      }
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('Have I got any eggs in the refrigerator?');
      await ask('Do I have a printed date saved for those eggs?');
      expect(last().text, contains('Mar 12, 2027'));
      expect(last().text, isNot(contains('Mar 17, 2027')));
      await ask('What about eggs on the counter instead?');
      await ask('Have we recorded a best-before date for those eggs?');
      expect(last().text, contains('Mar 17, 2027'));
      expect(last().text, isNot(contains('Mar 12, 2027')));
      await ask('How about eggs in our refrigerator?');
      await ask('Do these eggs have a package date recorded?');
      expect(last().text, contains('Mar 12, 2027'));
      expect(last().text, isNot(contains('Mar 17, 2027')));
      await ask('Was that the date on the carton?');
      expect(last().text, contains('Package date'));
      await ask('How much ginger have we got in there too?');
      expect(last().text, contains('in the fridge'));
      await ask('New question, do the eggs have a use-by date saved?');
      expect(last().text, contains('Mar 12, 2027'));
      expect(last().text, contains('Mar 17, 2027'));
      await ask('Compare pantry use by week for six months.');
      expect(last().example, 'Do I have eggs?');
      await ask('Could you chart my use by dates for December?');
      expect(last().example, 'What’s expiring soon?');
      expect(requests, isEmpty);
    },
  );

  test(
    'location and date follow-ups keep the source and exclude prior food',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      final kitchen = container.read(inventoryProvider.notifier);
      kitchen.addItem(
        InventoryItem(
          id: 'bunch',
          name: 'Scallions',
          quantity: 27,
          unit: 'g',
          category: FoodCategory.produce,
          storageLocation: StorageLocation.fridge,
          purchaseDate: DateTime.now(),
          estimatedExpirationDate: DateTime.now().add(const Duration(days: 2)),
          imageUrl: 'local',
        ),
      );
      await ask('Can you see where I put the green onions this time?');
      expect(last().text, contains('Scallions · 27 g'));
      await ask('When do they expire according to the package?');
      expect(last().text, contains('Estimated date'));
      expect(last().text, isNot(contains('Package date')));
      await ask('Is that the printed date or an estimate?');
      expect(last().text, contains('Estimated date'));
      await ask('What else is stored in the fridge right now?');
      expect(last().text, contains('other saved groceries'));
      expect(last().text, isNot(contains('Scallions')));
      kitchen.removeItem('bunch');
      await ask('Any spring onions in the fridge already?');
      expect(last().text, contains('couldn’t find'));
      expect(requests, isEmpty);
    },
  );

  test(
    'stock checks never infer how much is enough or change the list',
    () async {
      await setup(online: false);
      container
          .read(inventoryProvider.notifier)
          .addItem(
            InventoryItem(
              id: 'rice',
              name: 'Rice',
              category: FoodCategory.grains,
              quantity: 320,
              unit: 'g',
              storageLocation: StorageLocation.pantry,
              purchaseDate: DateTime.now(),
              imageUrl: 'local',
            ),
          );
      container.read(shoppingListProvider.notifier).addNeed('Tomatoes');
      final before = container.read(openShoppingItemsProvider);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('Do we have enough rice in the pantry or did we run out?');
      expect(last().text, contains('320 g'));
      expect(last().text, contains('can’t confirm'));
      await ask('What about rice, is that on the shopping list already?');
      expect(last().text, contains('don’t see'));
      await ask('What about tomatoes, are those on there too?');
      expect(last().text, contains('Tomatoes'));
      await ask(
        'Please read out what I still need to pick up from the supermarket.',
      );
      expect(last().text, contains('Tomatoes'));
      await ask('Do we have enough eggs at home or have we run out?');
      expect(last().text, contains('couldn’t find'));
      expect(container.read(openShoppingItemsProvider), same(before));
      expect(requests, isEmpty);
    },
  );

  test('asking about past additions never edits the shopping list', () async {
    await setup(online: false);
    final list = container.read(shoppingListProvider.notifier);
    list.addNeed('Tomatoes', quantity: 3, unit: 'piece');
    list.addSuggestion('Onions', 'optional');
    final opening = container.read(openShoppingItemsProvider).single;
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask("I'm heading out. Read out my shopping list for today's trip.");
    expect(last().text, contains('Tomatoes · 3 pieces'));
    await ask('Did I remember to add the tomatoes to it?');
    expect(last().text, contains('Tomatoes · 3 pieces'));
    await ask(
      'Can you tell me whether tomatoes and onions are on my shopping list?',
    );
    expect(last().text, contains('don’t see onions'));
    expect(last().text, contains('Tomatoes · 3 pieces'));
    await ask('Are there any onions on there?');
    expect(last().text, contains('don’t see'));
    await ask('Can you see if I already have tomatoes on my shopping list?');
    expect(last().text, contains('Tomatoes · 3 pieces'));
    await ask('Have I got onions on it?');
    expect(last().text, contains('don’t see'));
    await ask('What else do we still need to buy at the market?');
    expect(last().text, contains('Tomatoes · 3 pieces'));
    await ask('Add onions to my list');
    expect(last().text, contains('nothing changed'));
    expect(container.read(openShoppingItemsProvider), [opening]);
    list.toggleComplete(opening.id);
    await ask('Have I already added tomatoes to that list?');
    expect(last().text, contains('don’t see'));
    expect(container.read(openShoppingItemsProvider), isEmpty);
    chat.reset();
    await ask('Did we remember to add tomatoes to it?');
    expect(last().shopping, isFalse);
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test(
    'shopping pronouns only read the current open list after a list turn',
    () async {
      await setup(online: false);
      final list = container.read(shoppingListProvider.notifier);
      await chat.send('What is left to get?');
      list.addNeed('Garlic');
      await chat.send('Was garlic on there already?');
      expect(last().text, contains('Garlic'));
      await chat.send('Where are my tomatoes kept?');
      expect(last().shopping, isFalse);
      await chat.send('Was garlic on there already?', localHelp: 'help');
      expect(last().text, isNot(contains('Garlic')));
      expect(used(), 0);
    },
  );

  test(
    'two shopping subjects are checked against the current open rows',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      final list = container.read(shoppingListProvider.notifier);
      list.addNeed('Apples', quantity: 5, unit: 'piece');
      list.addSuggestion('Oat milk', 'optional');
      await ask('Can I see my shopping list?');
      expect(last().text, contains('Apples · 5 pieces'));
      await ask('Did I write down oat milk?');
      expect(last().text, contains('don’t see'));
      await ask('Are both apples and oat milk on my list?');
      expect(last().text, contains('Apples · 5 pieces'));
      expect(last().text, contains('don’t see oat milk'));
      list.toggleComplete(container.read(openShoppingItemsProvider).single.id);
      list.addNeed('Bananas');
      await ask('Are apples or bananas on there?');
      expect(last().text, contains('don’t see apples'));
      expect(last().text, contains('Bananas'));
      list.addNeed('Mac and cheese');
      await ask('Is mac and cheese on the list?');
      expect(last().text, contains('Mac and cheese'));
      expect(last().text, isNot(contains('don’t see')));
      await ask('Where are the eggs stored?');
      await ask('Is butter written down?');
      expect(last().shopping, isFalse);
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test('short follow-ups stay within the applicable kitchen task', () async {
    await setup(online: false);
    Future<void> ask(String question) =>
        chat.send(question, localHelp: 'offline');
    final kitchen = container.read(inventoryProvider.notifier);
    kitchen.addItem(
      DemoData.inventory().first.copyWith(
        normalizedName: 'Eggs',
        storageLocation: StorageLocation.fridge,
        packageDate: DateTime(2027, 3, 12),
        manualStatus: FreshnessStatus.fresh,
      ),
    );
    container.read(shoppingListProvider.notifier).addNeed('Tomatoes');
    await ask('Do we have any eggs?');
    await ask('Do they have a date on them?');
    expect(last().text, contains('Package date · Mar 12, 2027'));
    await ask('And what about my pantry?');
    expect(last().text, contains('couldn’t find'));
    await ask('Does our shopping list have tomatoes on it?');
    expect(last().text, contains('Tomatoes'));
    await ask('Can you suggest a recipe with spinach and eggs?');
    await ask('What else is missing?');
    expect(last().text, contains('cheese'));
    await ask('How much protein is in a head of broccoli?');
    await ask('It actually weighs 160 grams.');
    expect(last().text, contains('4.51 g'));
    expect(last().text, contains('USDA FDC 170379'));
    expect(used(), 0);
    expect(requests, isEmpty);
  });

  test(
    'stock dates and shopping follow the requested shelf and product',
    () async {
      await setup(online: false);
      final kitchen = container.read(inventoryProvider.notifier);
      final eggs = InventoryItem(
        id: 'package',
        name: 'Eggs',
        quantity: 6,
        unit: 'piece',
        category: FoodCategory.dairy,
        storageLocation: StorageLocation.fridge,
        purchaseDate: DateTime.now(),
        packageDate: DateTime(2031, 5, 11),
        imageUrl: 'local',
      );
      kitchen.addItem(eggs);
      kitchen.addItem(
        InventoryItem(
          id: 'estimate',
          name: 'Eggs',
          quantity: 2,
          unit: 'piece',
          category: FoodCategory.dairy,
          storageLocation: StorageLocation.counter,
          purchaseDate: DateTime.now(),
          estimatedExpirationDate: DateTime(2031, 4, 29),
          imageUrl: 'local',
        ),
      );
      container
          .read(shoppingListProvider.notifier)
          .addNeed('Eggs', quantity: 3, unit: 'piece');
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask("I'm checking the fridge. Are there any eggs left?");
      expect(last().text, contains('6 pieces'));
      expect(last().text, isNot(contains('2 pieces')));
      await ask('Is there a best before date saved for them?');
      expect(last().text, contains('Package date · May 11, 2031'));
      await ask('When will the eggs on our counter expire?');
      expect(last().text, contains('Estimated date · Apr 29, 2031'));
      expect(last().text, isNot(contains('May 11')));
      await ask('Is that a package date or your estimate?');
      expect(last().text, contains('Estimated date'));
      await ask('Are those on our list as well?');
      expect(last().text, contains('Eggs · 3 pieces'));
      await ask('Please list my fridge contents.');
      await ask('What quantity of eggs do we have there?');
      expect(last().text, contains('6 pieces'));
      await ask('Did we put any on the counter?');
      expect(last().text, contains('2 pieces'));
      await ask('What is the date for those in the fridge?');
      expect(last().text, contains('May 11'));
      await ask('Where did I put my eggs again?');
      expect(last().text, contains('2 pieces'));
      expect(last().text, contains('6 pieces'));
      await ask('At the market now, could you pull up our grocery list?');
      expect(last().text, contains('Eggs · 3 pieces'));
      await ask('What have we actually got left to pick up?');
      expect(last().text, contains('Eggs · 3 pieces'));
      chat.reset();
      await ask('How many eggs do we have there?');
      expect(last().stock, isNull);
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test('measured corrections stay with a matching edible food', () async {
    await setup(online: false, reference: await Nutrition.load());
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask('Calories in a small mango without its pit and skin?');
    expect(last().weightRequest?.food, 'mango');
    await ask('I have 137 grams of mango flesh.');
    expect(last().text, contains('82.2 kcal'));
    await ask('I got the weight wrong. It should be 147 g.');
    expect(last().text, contains('88.2 kcal'));
    await ask('And the protein in the mango now?');
    expect(last().text, contains('1.21 g'));
    await ask('Make that 130 g of avocado instead.');
    expect(last().text, contains('USDA FDC 171705'));
    expect(last().text, contains('2.6 g'));
    chat.reset();
    await ask('How many carbs are in 97 grams of carrot?');
    await ask('Could I get the calories for that portion too?');
    expect(last().text, contains('39.77 kcal'));
    await ask("Actually I meant cucumber. I haven't weighed it yet.");
    expect(last().weightRequest?.food, 'cucumber');
    expect(last().portion, isNull);
    await ask('The cucumber with its skin weighs 114g.');
    expect(last().text, contains('17.1 kcal'));
    chat.reset();
    await ask('Fat in an avocado?');
    await ask("I don't have a scale here. Can you assume a typical weight?");
    expect(last().weightRequest?.food, 'avocado');
    expect(last().text, isNot(matches(RegExp(r'[0-9]'))));
    await ask('I found one. It reads 78 grams.');
    expect(last().text, contains('11.43 g'));
    await ask('Make that 87 g of avocado instead.');
    expect(last().text, contains('12.75 g'));
    await ask('I have 95 grams of avocado with the pit.');
    expect(last().portion, isNull);
    chat.reset();
    await ask('I weighed out 105 g of raw spinach. How much protein is that?');
    expect(last().text, contains('3 g'));
    await ask('Replace the spinach with raw broccoli, please.');
    expect(last().weightRequest?.food, 'broccoli');
    await ask('It weighs 72 grams before cooking.');
    expect(last().text, contains('2.03 g'));
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('nutrition framing preserves raw portions and unknown weights', () async {
    await setup(online: false, reference: await Nutrition.load());
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask(
      'I want to check the calories in my raw tomatoes for dinner tonight.',
    );
    expect(last().weightRequest?.food, 'tomatoes');
    await ask('How much energy is in this raw avocado at home?');
    expect(last().weightRequest?.food, 'avocado');
    chat.reset();
    for (final (q, value, source) in [
      (
        'Can you tell me the protein in 123g raw spinach at home?',
        '3.52 g',
        '168462',
      ),
      (
        'I want to check the potassium in 81 g of raw cucumber today.',
        '119.07 mg',
        '168409',
      ),
      (
        'Could you calculate the fiber in 101 grams of raw broccoli for me tonight?',
        '2.63 g',
        '170379',
      ),
    ]) {
      chat.reset();
      await ask(q);
      expect(last().text, contains('≈ $value\n'), reason: q);
      expect(last().text, contains('USDA FDC $source'));
    }
    for (final q in [
      'I need to check calories in 74 g of cooked spinach at home.',
      'I want to check the calories in 92g of avocado with bread for dinner tonight.',
      'How much protein is in about 112g of carrots at home?',
      'I would like to check calories in 124g of apple with its core for me tonight.',
      'I need to calculate calories in 50 g or 90 g of broccoli at home today.',
    ]) {
      chat.reset();
      await ask(q);
      expect(last().portion, isNull, reason: q);
      expect(last().text, isNot(contains('USDA FDC')));
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test(
    'named scale corrections only affect the requested recipe ingredient',
    () async {
      await setup(online: false, reference: await Nutrition.load());
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('What would the potassium content be in tomato soup?');
      expect(last().recipeNutrition?.pending, contains('garlic'));
      await ask('I put 154 g of raw tomatoes on my kitchen scale.');
      expect(last().text, contains('364.98 mg'));
      await ask('Actually it was 145g of raw tomatoes.');
      expect(last().text, contains('343.65 mg'));
      await ask('I weighed my raw garlic and got 12 g.');
      expect(last().text, contains('USDA FDC 169230'));
      expect(last().text, isNot(contains('343.65 mg')));
      await ask('Please ignore the weight I gave you for the tomatoes.');
      final left = last().recipeNutrition!.pending;
      expect(left, contains('tomatoes'));
      expect(left, isNot(contains('garlic')));
      for (final question in [
        'Forget the weight for the cucumber.',
        'I put 127g of raw tomatoes and garlic on the scale.',
        'I put about 96g of raw tomatoes on the scale.',
        'My scale shows 138g for the raw tomatoes including the bowl.',
        'Actually it was 114 grams.',
      ]) {
        await ask(question);
        expect(last().recipeNutrition?.pending, left, reason: question);
        expect(last().portion, isNull);
        expect(last().text, isNot(contains('USDA FDC')));
      }
      await ask('The kitchen scale showed 159 grams for my raw tomatoes.');
      expect(last().text, contains('USDA FDC 170457'));
      expect(last().recipeNutrition?.pending, isNot(contains('tomatoes')));
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test('a custom omelette keeps only the named ingredients', () async {
    await setup(online: false, reference: await Nutrition.load());
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask('What would the protein be in an omelet with eggs and spinach?');
    expect(last().recipeNutrition?.pending, ['eggs', 'spinach']);
    expect(last().text, isNot(contains('cheese')));
    await ask('I weighed the raw eggs and got 127 g.');
    expect(last().text, contains('15.95 g'));
    expect(last().recipeNutrition?.pending, ['spinach']);
    await ask('I weighed the raw onion and got 28 grams.');
    expect(last().portion, isNull);
    expect(last().recipeNutrition?.pending, ['spinach']);
    await ask('The scale reads 38g for raw spinach.');
    expect(last().text, contains('1.09 g'));
    expect(last().recipeNutrition?.pending, isEmpty);
    await ask('What is the total?');
    expect(last().text, contains('can’t verify a total'));
    expect(last().portion, isNull);
    await ask('Forget the weight for the eggs.');
    expect(last().recipeNutrition?.pending, ['eggs']);
    await ask('Forget all the weights.');
    expect(last().recipeNutrition?.pending, ['eggs', 'spinach']);
    for (final items in [
      'eggs and spinach powder',
      'eggs or spinach',
      'eggs, eggs and spinach',
      'spinach and an unknown herb',
    ]) {
      chat.reset();
      await ask('Protein in my omelette with $items?');
      expect(last().recipeNutrition, isNull, reason: items);
      expect(last().portion, isNull);
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('recipe ingredient readings stay separate and local', () async {
    await setup(reference: await Nutrition.load());
    await chat.send('Calories and protein in spinach and banana smoothie?');
    await chat.send('The raw banana weighs 80g.');
    expect(last().recipeNutrition?.pending, ['spinach', 'milk']);
    expect(last().text, contains('71.2 kcal'));
    expect(last().text, contains('0.87 g'));
    expect(last().text, contains('USDA FDC 173944'));
    await chat.send('Actually, the raw banana weighs 90 grams.');
    expect(last().recipeNutrition?.pending, ['spinach', 'milk']);
    expect(last().text, contains('80.1 kcal'));
    expect(last().text, isNot(contains('71.2 kcal')));
    for (final q in [
      'The whole smoothie weighs 210 grams.',
      '70g raw apple',
      'About 60 grams of raw spinach.',
      'Raw spinach and milk 102g.',
      '95g of cooked spinach',
      'Raw spinach weighs 0 grams.',
      '5001g raw spinach.',
      '50g',
    ]) {
      await chat.send(q);
      expect(last().recipeNutrition?.pending, ['spinach', 'milk'], reason: q);
      expect(last().text, isNot(contains('USDA FDC')));
      expect(last().portion, isNull);
    }
    await chat.send('50g raw spinach');
    expect(last().recipeNutrition?.pending, ['milk']);
    expect(last().text, contains('11.5 kcal'));
    expect(last().text, contains('1.43 g'));
    expect(last().text, contains('USDA FDC 168462'));
    expect(last().text, isNot(contains('80.1 kcal')));
    await chat.send("Actually, I didn't weigh the banana.");
    expect(last().recipeNutrition?.pending, ['bananas', 'milk']);
    expect(last().portion, isNull);
    await chat.send('I just guessed.');
    expect(last().recipeNutrition?.pending, ['spinach', 'bananas', 'milk']);
    expect(last().text, isNot(contains('USDA')));
    await chat.send('Raw spinach weighs 21 grams.');
    expect(last().recipeNutrition?.pending, ['bananas', 'milk']);
    await chat.send('Forget all the weights.');
    expect(last().recipeNutrition?.pending, ['spinach', 'bananas', 'milk']);
    await chat.send('How much protein is in 80g raw avocado?');
    expect(last().recipeNutrition, isNull);
    expect(last().portion?.food, 'avocado');
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('ingredient and sesame checks retain the recipe for weighing', () async {
    await setup(online: false, reference: await Nutrition.load());
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask(
      'Can we get instructions for making hummus at home this evening?',
    );
    await ask('Is there an ingredient list for this dish?');
    expect(last().text, contains('sesame tahini'));
    expect(last().stock, isNull);
    await ask('Does this dish require sesame too?');
    expect(last().text, contains('tahini, which contains sesame'));
    await ask('What is the protein content of the recipe?');
    expect(last().recipeNutrition?.pending, contains('garlic'));
    expect(last().portion, isNull);
    await ask('I weighed 11 g of raw garlic.');
    expect(last().text, contains('USDA FDC 169230'));
    expect(last().text, contains('Protein ≈ 0.7 g'));
    expect(last().recipeNutrition?.pending, contains('canned chickpeas'));
    expect(last().recipeNutrition?.pending, isNot(contains('garlic')));
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('recipe nutrition needs separate edible ingredient weights', () async {
    await setup();
    for (final dish in conversationRecipes) {
      chat.reset();
      await chat.send('How much protein is in a portion of ${dish.title}?');
      expect(
        last().recipeNutrition?.pending,
        dish.allIngredients,
        reason: dish.title,
      );
      expect(last().text, contains('grams'));
      expect(last().text, contains('separately'));
      expect(last().meal, isNull);
      expect(last().weightRequest, isNull);
      expect(last().portion, isNull);
      expect(last().text, isNot(matches(RegExp(r'[0-9]'))));
      await chat.send('The whole dish weighs 368 grams.');
      expect(last().recipeNutrition?.pending, dish.allIngredients);
      await chat.send('132g');
      expect(last().recipeNutrition?.pending, dish.allIngredients);
      expect(last().text, isNot(contains('USDA')));
      expect(last().portion, isNull);
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test(
    'a recipe reference never borrows a raw portion or unrelated dish',
    () async {
      await setup(online: false, reference: await Nutrition.load());
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('Protein in 83g raw spinach?');
      expect(last().portion, isNotNull);
      await ask('Can you give me the protein in vegetable omelet?');
      expect(last().recipeNutrition?.pending, contains('spinach'));
      expect(last().portion, isNull);
      expect(last().text, isNot(contains('83')));
      await ask('What about this soup?');
      expect(last().recipeNutrition, isNull);
      await ask('Recipe for tomato soup');
      await ask('What are the macros in this soup?');
      expect(last().recipeNutrition?.dish.id, 'chat-tomato-soup');
      await ask('How many calories in that sandwich?');
      expect(last().recipeNutrition, isNull);
      await ask('Nutrition facts for a banana smoothie with cream?');
      expect(last().recipeNutrition, isNull);
      await ask('How much protein in raw eggs?');
      expect(last().weightRequest, isNotNull);
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test('a mixed weight cannot become raw through a bare correction', () async {
    await setup(online: false, reference: await Nutrition.load());
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    for (final conflict in [
      'I have 120 grams of spinach with butter.',
      'Make that 88 grams of spinach with cheese.',
      'The cooked spinach weighs 77g.',
      'I weighed the frozen spinach at 144 g.',
    ]) {
      chat.reset();
      await ask('Protein in raw spinach?');
      await ask(conflict);
      expect(last().text, contains('separately'), reason: conflict);
      for (final follow in [
        '92g',
        'It weighs 91g.',
        'My scale reads 96 grams.',
        'I meant 113g.',
      ]) {
        await ask(follow);
        expect(last().text, contains('separately'), reason: follow);
        expect(last().portion, isNull);
        expect(last().text, isNot(contains('USDA')));
      }
      await ask('The raw spinach weighs 109 g.');
      expect(last().text, contains('3.12 g'));
      expect(last().text, contains('USDA FDC 168462'));
    }
    await ask('I have 165 grams of spinach with cream.');
    await ask('Calories in 95g raw apple?');
    expect(last().text, contains('49.4 kcal'));
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('stock questions and replies stay out of hosted history', () async {
    await setup();
    await chat.send('Do I have green onions left in my fridge?');
    expect(last().local, isTrue);
    await chat.send('How do I keep pancakes fluffy?');
    expect(requests, hasLength(1));
    expect(requests.single['history'] ?? [], isEmpty);
    expect(used(), 1);
  });

  test(
    'conversational portions keep the edible weight and all requested macros',
    () async {
      await setup(online: false);
      await chat.send('I ate an apple. How many calories was that?');
      expect(last().weightRequest?.food, 'apple');
      expect(last().text, isNot(matches(RegExp(r'\d'))));
      await chat.send('145 g');
      expect(last().text, contains('75.4 kcal'));
      await chat.send('Can you calculate the macros for a raw cucumber?');
      expect(last().weightRequest?.food, 'cucumber');
      expect(last().text, isNot(matches(RegExp(r'\d'))));
      await chat.send('110 grams');
      for (final label in ['Protein ≈', 'Carbs ≈', 'Fat ≈', 'USDA FDC']) {
        expect(last().text, contains(label));
      }
      expect(last().text, isNot(contains('kcal')));
      await chat.send('How much protein does a raw broccoli head have?');
      expect(last().weightRequest?.food, 'broccoli');
      await chat.send('How many calories would I get from 125 g broccoli?');
      expect(last().text, contains('42.5 kcal'));
      await chat.send('What are the macros for 100 g of broccoli?');
      expect(last().text, contains('Protein ≈ 2.82 g'));
      expect(last().text, contains('USDA FDC 170379'));
      await chat.send('I just ate an apple for lunch. How many calories?');
      expect(last().weightRequest?.food, 'apple');
      expect(last().portion, isNull);
      await chat.send('Work out the calories in 120g of apple.');
      expect(last().text, contains('62.4 kcal'));
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'meal descriptions and mixed weights never become raw portions',
    () async {
      await setup(online: false);
      for (final prompt in [
        'I had an apple pie. How many calories was that?',
        'I ate 125 g apple with sugar. How many calories?',
        'Calculate the macros for 130 g cooked broccoli.',
        'What are the calories in a 128 g apple pie?',
        'What are the macros for 135 g broccoli casserole?',
      ]) {
        chat.reset();
        await chat.send(prompt, localHelp: 'offline');
        expect(last().portion, isNull, reason: prompt);
        expect(last().weightRequest, isNull, reason: prompt);
        expect(last().text, isNot(contains('USDA FDC')), reason: prompt);
        expect(last().text, contains('prepared dish'), reason: prompt);
      }
      await chat.send(
        'How much protein would I get from 80 g broccoli and 50 g cheese?',
        localHelp: 'offline',
      );
      expect(last().text, contains('one raw ingredient'));
      expect(last().portion, isNull);
      expect(last().text, isNot(contains('USDA FDC')));
    },
  );

  test(
    'reported weights and corrections require one explicit edible amount',
    () async {
      await setup(online: false);
      await chat.send('I’d like the macros for a raw apple.');
      expect(last().weightRequest?.food, 'apple');
      for (final reply in [
        'My portion is 132',
        'I weighed it at 140 g or 150 g',
        'It weighs 130 g including the container',
        'My portion was 180 lb',
        'It weighed 134g plus the packaging',
      ]) {
        await chat.send(reply, localHelp: 'offline');
        expect(last().portion, isNull, reason: reply);
        expect(last().weightRequest?.food, 'apple', reason: reply);
        expect(last().text, isNot(matches(RegExp(r'\d'))));
      }
      await chat.send('I weighed it at 137 grams.');
      expect(last().text, contains('USDA FDC 171688'));
      expect(last().text, contains('Fat ≈'));
      await chat.send('Can you calculate the calories too?');
      expect(last().text, contains('71.24 kcal'));
      await chat.send('Sorry, I meant 143 g.');
      expect(last().text, contains('74.36 kcal'));
      await chat.send('Actually calculate protein in 145 g of raw broccoli.');
      expect(last().text, contains('4.09 g'));
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'trimmed broccoli uses only the weight of the part being eaten',
    () async {
      await setup(online: false);
      await chat.send(
        'How many calories are in fresh broccoli without the stalk?',
      );
      expect(last().weightRequest?.food, 'broccoli');
      expect(last().text, contains('edible portion'));
      expect(last().text, isNot(matches(RegExp(r'\d'))));
      await chat.send('125 g');
      expect(last().text, contains('42.5 kcal'));
      expect(last().text, contains('USDA FDC 170379'));
      await chat.send('That included the stalk.');
      expect(last().weightRequest?.food, 'broccoli');
      expect(last().text, isNot(contains('42.5')));
      await chat.send('Actually 90 g');
      expect(last().text, contains('30.6 kcal'));
      expect(used(), 0);
      expect(requests, isEmpty);
    },
  );

  test(
    'trimming does not turn a cooked dish or mixed food into raw produce',
    () async {
      await setup();
      for (final food in [
        'steamed broccoli without stems',
        'broccoli soup without the stem',
        'broccoli without stalks and cheese',
        'broccoli without the stalk, cooked',
      ]) {
        chat.reset();
        await chat.send('Protein in 90 g of $food?');
        expect(last().portion, isNull, reason: food);
        expect(last().text, isNot(contains('USDA FDC')));
      }
      expect(requests, isEmpty);
    },
  );

  test(
    'a saved stock subject can be checked on the list without guessing',
    () async {
      await setup(online: false);
      Future<void> ask(String text) => chat.send(text, localHelp: 'offline');
      final list = container.read(shoppingListProvider.notifier);
      list.addNeed('Eggs', quantity: 6, unit: 'piece');
      list.addNeed('Tomatoes');
      await ask('Are they on our grocery list?');
      expect(last().canRephrase, isTrue);
      expect(last().shopping, isFalse);
      expect(last().text, isNot(contains('Eggs')));
      await ask('Do I need to get more eggs or have we still got some?');
      expect(last().stock?.food, 'eggs');
      await ask("When’s the date on the box again?");
      expect(last().stock?.food, 'eggs');
      await ask('Are those on our shopping list yet?');
      expect(last().text, contains('Eggs · 6 pieces'));
      expect(last().text, isNot(contains('Tomatoes')));
      await ask('What about tomatoes, are they on there too?');
      expect(last().text, contains('Tomatoes'));
      expect(last().text, isNot(contains('Eggs')));
      await ask('How many eggs do we have?');
      await ask('New question, are they on our shopping list?');
      expect(last().canRephrase, isTrue);
      expect(last().shopping, isFalse);
      expect(last().text, isNot(contains('Eggs')));
      await ask('Calories in raw carrots?');
      expect(last().weightRequest, isNotNull);
      await ask('Switching topics, 104g');
      expect(last().portion, isNull);
      await ask('Unrelated question, my throat feels tight.');
      expect(last().caution, KitchenCaution.urgent);
      expect(container.read(openShoppingItemsProvider), hasLength(2));
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'shopping questions read open needs with no edits or allowance use',
    () async {
      await setup();
      final list = container.read(shoppingListProvider.notifier);
      list.addSuggestion('Cabbage', 'A suggestion');
      list.addNeed('Basil', recipeMeasure: '½ cup');
      list.addNeed('Eggs', quantity: 6, unit: 'piece');
      final eggs = container.read(openShoppingItemsProvider).first;
      for (final q in [
        'What do I still need to buy today?',
        'What else do we need from the supermarket?',
        'Which groceries do we need to pick up?',
        'What’s left to get?',
        'Please show me our open shopping list.',
      ]) {
        await chat.send(q);
        expect(last().text, contains('Eggs · 6 pieces'), reason: q);
        expect(last().text, contains('Basil · ½ cup'));
        expect(last().text, isNot(contains('Cabbage')));
      }
      await chat.send('What’s on my grocery list?');
      expect(last().text, contains('Basil · ½ cup'));
      expect(last().text, contains('Eggs · 6 pieces'));
      expect(last().text, isNot(contains('Cabbage')));
      await chat.send('Are eggs already on our shopping list?');
      expect(last().text, contains('Eggs · 6 pieces'));
      expect(last().text, isNot(contains('Basil')));
      for (final q in [
        'Which groceries do we still have to get from the store?',
        'And what is on my list to buy at the grocery store?',
      ]) {
        await chat.send(q);
        expect(last().text, contains('Basil · ½ cup'));
        await chat.send('Have we already put some eggs on there?');
        expect(last().text, contains('Eggs · 6 pieces'));
        expect(last().text, isNot(contains('Basil')));
        await chat.send('Are eggs listed on our grocery list as well?');
        expect(last().text, contains('Eggs · 6 pieces'));
      }
      list.toggleComplete(eggs.id);
      await chat.send('Do I need to buy more eggs?');
      expect(last().text, contains('don’t see'));
      await chat.send('Is egg still on my shopping list?');
      expect(last().text, contains('don’t see'));
      expect(container.read(openShoppingItemsProvider).single.name, 'Basil');
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'a named dinner keeps its method, purchases and ingredient checks',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('Show the salmon rice bowl recipe tonight.');
      expect(last().meal?.shown.last, 'local-salmon-rice-bowl');
      await ask('Show us just the steps for this bowl.');
      expect(last().text, contains('thermometer'));
      await ask('Do I already have any rice in the pantry for that bowl?');
      expect(
        last().text,
        contains('couldn’t find a saved amount for rice in Pantry'),
      );
      await ask('Which ingredients should I buy for the bowl?');
      expect(last().text, contains('salmon'));
      await ask('Have I got the rice for this omelette?');
      expect(last().text, contains('Which dish'));
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'meal questions show records without guaranteeing there is enough',
    () async {
      await setup(online: false);
      final kitchen = container.read(inventoryProvider.notifier);
      kitchen.addItem(
        InventoryItem(
          id: 'eggs',
          name: 'Eggs',
          category: FoodCategory.dairy,
          quantity: 4,
          unit: 'piece',
          purchaseDate: DateTime.now(),
          packageDate: DateTime.now().add(const Duration(days: 5)),
          storageLocation: StorageLocation.fridge,
          imageUrl: 'local',
        ),
      );
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('I want an omelette with spinach.');
      await ask('Do we have enough eggs in our fridge for that one?');
      expect(last().text, contains('Eggs · 4 pieces'));
      expect(last().text, contains('can’t confirm'));
      await ask('Are there enough eggs in my kitchen for this breakfast?');
      expect(last().text, contains('Eggs · 4 pieces'));
      expect(last().text, contains('can’t confirm'));
      await ask('Do I have enough eggs in the freezer for it?');
      expect(last().text, isNot(contains('Eggs · 4 pieces')));
      await ask('Is there enough rice for this dish?');
      expect(last().text, contains('don’t see that ingredient'));
      await ask('Is there garlic in the pasta?');
      expect(last().text, contains('Which dish'));
      await ask('What goes into the omelette?');
      expect(last().text, contains('tomatoes'));
      await ask('Should I put any butter in the pan?');
      expect(last().text, contains('calls for butter'));
      await ask('Walk me through making this one.');
      expect(last().text, contains('thermometer'));
      await ask('What do we need to buy for that one?');
      expect(last().text, contains('spinach'));
      expect(last().meal?.shown.last, 'local-vegetable-omelette');
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'a stock follow-up reads live lots, keeps the shelf and clears on reset',
    () async {
      await setup(online: false);
      final kitchen = container.read(inventoryProvider.notifier);
      final eggs = InventoryItem(
        id: 'eggs',
        name: 'Eggs',
        category: FoodCategory.dairy,
        quantity: 4,
        unit: 'piece',
        purchaseDate: DateTime(2027),
        packageDate: DateTime(2027, 1, 6),
        storageLocation: StorageLocation.fridge,
        imageUrl: 'local',
      );
      kitchen.addItem(eggs);
      kitchen.addItem(
        InventoryItem(
          id: 'other',
          name: 'Eggs',
          category: FoodCategory.dairy,
          quantity: 4,
          unit: 'piece',
          purchaseDate: DateTime(2027),
          packageDate: DateTime(2027, 1, 19),
          storageLocation: StorageLocation.freezer,
          imageUrl: 'local',
        ),
      );
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('Do I have eggs in the fridge?');
      kitchen.updateItem(eggs.copyWith(packageDate: DateTime(2027, 1, 9)));
      await ask('When do they expire?');
      expect(last().text, contains('Jan 9, 2027'));
      expect(last().text, isNot(contains('Jan 19')));
      await ask('What about the freezer?');
      expect(last().text, contains('Eggs · 4 pieces · Freezer'));
      await ask('And when do they go off?');
      expect(last().text, contains('Jan 19, 2027'));
      kitchen.removeItem('other');
      await ask('When do they expire?');
      expect(last().text, contains('couldn’t find'));
      await ask('What is in the fridge?');
      await ask('When do they expire?');
      expect(last().canRephrase, isTrue);
      expect(last().stock, isNull);
      await ask('Do I have eggs?');
      await ask('What is on my grocery list?');
      await ask('When do they expire?');
      expect(last().canRephrase, isTrue);
      expect(last().stock, isNull);
      await ask('Do I have any eggs?');
      chat.reset();
      await ask('And when do they expire?');
      expect(last().canRephrase, isTrue);
      expect(last().stock, isNull);
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test('read live recipe stock before opening the method', () async {
    await setup(online: false);
    final kitchen = container.read(inventoryProvider.notifier);
    final rice = InventoryItem(
      id: 'rice',
      name: 'Rice',
      category: FoodCategory.pantry,
      quantity: 410,
      unit: 'g',
      purchaseDate: DateTime.now(),
      storageLocation: StorageLocation.pantry,
      imageUrl: 'local',
    );
    kitchen.addItem(rice);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask('Do I have enough rice for egg fried rice?');
    expect(last().text, contains('Rice · 410 g · Pantry'));
    expect(last().text, contains('can’t confirm'));
    expect(last().meal, isNull);
    expect(last().recipeReference?.dishId, 'chat-egg-fried-rice');
    kitchen.updateItem(rice.copyWith(quantity: 138));
    await ask('How much rice do we have for it?');
    expect(last().text, contains('138 g'));
    expect(last().text, isNot(contains('410 g')));
    await ask('How much rice is there for mushroom risotto?');
    expect(last().text, contains('saved amount for arborio rice'));
    expect(last().text, isNot(contains('138 g')));
    await ask('Do you have enough basmati rice for mushroom risotto?');
    expect(last().text, contains('don’t see that ingredient'));
    await ask('Do we have rice for salmon rice bowl in the fridge?');
    expect(last().text, contains('saved amount for rice in Fridge'));
    kitchen.updateItem(rice.copyWith(manualStatus: FreshnessStatus.expired));
    await ask('Do we have rice in our pantry for egg fried rice?');
    expect(last().text, contains('saved amount for rice in Pantry'));
    expect(last().text, isNot(contains('138 g')));
    await ask('Do we have fresh tuna for a tuna sandwich?');
    expect(last().text, contains('don’t see that ingredient'));
    await ask('Do we have enough tuna for a tuna sandwich?');
    expect(last().text, contains('saved amount for canned tuna'));
    await ask('How much rice do I have to buy for egg fried rice?');
    expect(last().recipeReference, isNull);
    expect(container.read(shoppingListProvider), isEmpty);
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('the saved date source stays clear for each lot', () async {
    await setup(online: false);
    final kitchen = container.read(inventoryProvider.notifier);
    InventoryItem milk(String id, {DateTime? package, DateTime? estimate}) =>
        InventoryItem(
          id: id,
          name: 'Milk',
          category: FoodCategory.values.first,
          quantity: 1,
          unit: 'L',
          purchaseDate: DateTime(2026, 1, 1),
          packageDate: package,
          estimatedExpirationDate: estimate,
          storageLocation: StorageLocation.fridge,
          imageUrl: 'local',
        );
    kitchen.addItem(
      milk('a', package: DateTime(2026, 1, 5), estimate: DateTime(2026, 1, 6)),
    );
    kitchen.addItem(milk('b', estimate: DateTime(2026, 1, 7)));
    kitchen.addItem(milk('c'));
    for (final prompt in [
      'When does my milk expire?',
      'What date did I save for the milk?',
      'What’s the best before date on my milk?',
      'What is the date on my carton of milk?',
      'Do I have an expiry date for the milk?',
      'Can you check when our milk goes bad?',
      'When does milk go off?',
      'How long do I have before my milk expires?',
      'Did I log a date for my milk?',
      'Does my milk have an expiry date?',
    ]) {
      await chat.send(prompt, localHelp: 'offline');
      expect(
        last().text,
        contains('Package date · Jan 5, 2026'),
        reason: prompt,
      );
      expect(last().text, isNot(contains('Jan 6')));
      expect(last().text, contains('Estimated date · Jan 7, 2026'));
      expect(last().text, contains('No saved date'));
      expect(last().text, contains('A date alone'));
    }
    await chat.send('When will my oat milk expire?', localHelp: 'offline');
    expect(last().text, contains('couldn’t find'));
    await chat.send(
      'When does milk expire and is it safe?',
      localHelp: 'offline',
    );
    expect(last().canRephrase, isTrue);
    expect(last().text, contains('date alone can’t tell'));
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('expired food use prompts a warning before recipe help', () async {
    await setup();
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    for (final q in [
      'What should I serve with expired tomato soup?',
      'Can I use eggs past the use-by date in pancakes?',
      'Should I swap in out-of-date milk?',
      'Can I eat a sandwich after its best before date?',
      'How can I use up chicken a day over its use by?',
      'The date on my canned beans has passed. Can I eat them?',
      'The expiry date on my milk was yesterday. Should I discard it?',
      'My yogurt expired last night. Is it still okay?',
    ]) {
      chat.reset();
      await ask(q);
      final warning = last().text;
      expect(warning, contains('Don’t taste'), reason: q);
      expect(warning, contains('safety date'), reason: q);
      expect(last().meal, isNull);
      expect(last().recipeReference, isNull);
      expect(last().example, isNull);
      await ask('What if I reheat it instead?');
      expect(last().text, warning);
      await ask('New question, how do I make hummus?');
      expect(last().meal?.shown.single, 'chat-hummus');
    }
    await ask('Can I taste expired beans from a swollen can?');
    expect(last().text, contains('swollen'));
    await ask('Which items are expired?');
    expect(last().text, contains('saved date'));
    expect(last().storageConcern, isNull);
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('upcoming and past dates stay separate in local chat', () async {
    await setup(online: false);
    final kitchen = container.read(inventoryProvider.notifier);
    final now = DateTime.now();
    for (final (name, delta) in [('Bread', 1), ('Limes', -1), ('Pasta', 30)]) {
      kitchen.addItem(
        InventoryItem(
          id: name,
          name: name,
          category: FoodCategory.pantry,
          quantity: 1,
          unit: 'piece',
          purchaseDate: now,
          packageDate: DateTime(now.year, now.month, now.day + delta),
          storageLocation: StorageLocation.pantry,
          imageUrl: 'local',
        ),
      );
    }
    for (final question in [
      'What’s expiring soon?',
      'Is there anything due soon?',
    ]) {
      await chat.send(question, localHelp: 'offline');
      expect(last().text, contains('Bread'), reason: question);
      expect(last().text, isNot(contains('Limes')));
      expect(last().text, isNot(contains('Pasta')));
      expect(last().text, contains('Package date'));
    }
    for (final question in [
      'What items are expired?',
      'What products have expired?',
      'Do I have any expired groceries in my kitchen?',
      'Can you list my expired ingredients?',
      'Which items in our kitchen are past their saved date?',
      'Are there any foods past the date?',
      'Has anything in my kitchen expired yet?',
    ]) {
      chat.reset();
      await chat.send(question, localHelp: 'offline');
      expect(last().text, contains('Limes'), reason: question);
      expect(last().text, contains('past date'));
      expect(last().text, isNot(contains('Bread')));
      expect(last().text, isNot(contains('Pasta')));
      expect(last().storageConcern, isNull);
    }
    for (final q in [
      'What use-by date did I record for bread?',
      'What is the printed date on the bread in the pantry?',
      'Can you read me the date we saved for bread?',
    ]) {
      chat.reset();
      await chat.send(q, localHelp: 'offline');
      expect(last().text, contains('Bread'), reason: q);
      expect(last().text, contains('Package date'));
      expect(last().text, isNot(contains('Limes')));
    }
    for (final q in [
      'Show my expired items and buy more limes.',
      'List my expired groceries in the fridge.',
      'Which ingredients have expired and can I cook them?',
    ]) {
      chat.reset();
      await chat.send(q, localHelp: 'offline');
      expect(last().text, isNot(contains('Limes')), reason: q);
    }
    expect(used(), 0);
    expect(requests, isEmpty);
  });

  test(
    'meal ideas retain limits, the selected dish and its open list',
    () async {
      await setup(online: false);
      final list = container.read(shoppingListProvider.notifier);
      list.addNeed('Tomatoes');
      list.addNeed('Limes');
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask(
        "I'd like to make tomato and spinach pasta for dinner tonight.",
      );
      expect(last().meal?.shown.last, 'local-tomato-spinach-pasta');
      await ask('Which ingredients for that dish have I put on the list?');
      expect(last().text, 'Already on your shopping list · tomatoes');
      await ask('What else do we need to buy to make it?');
      expect(last().text, contains('spinach'));
      expect(last().text, isNot(contains('limes')));
      await ask('Got any ideas for a no-cook breakfast using eggs?');
      expect(last().meal, isNull);
      expect(last().text, contains('couldn’t match'));
      await ask(
        'What about a quick vegetarian omelette with cheese and spinach?',
      );
      expect(last().meal?.shown.last, 'local-vegetable-omelette');
      await ask('Can I see the entire ingredient list for that omelet?');
      expect(last().text, contains('spinach'));
      expect(last().text, contains('cheese'));
      await ask('Can I see the ingredients for that breakfast bowl?');
      expect(last().text, contains('Which dish'));
      await ask('Any ideas for a quick vegan omelet with eggs?');
      expect(last().meal, isNull);
      await ask('Any ideas for a fast breakfast made with cheese and eggs?');
      expect(last().meal?.shown.last, 'local-vegetable-omelette');
      await ask('Which ingredients do we need for this omelet?');
      expect(last().text, contains('cheese'));
      await ask('How do we make it again?');
      expect(last().text, contains('Fold the omelette'));
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'whole list questions only show open items and keep named checks specific',
    () async {
      await setup(online: false);
      final list = container.read(shoppingListProvider.notifier);
      list.addSuggestion('Butter', 'Suggestion');
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('Is there anything on the grocery list?');
      expect(last().text, contains('nothing left'));
      list.addNeed('Tomatoes');
      list.addNeed('Oat milk');
      for (final q in [
        'Do we have anything left on our shopping list?',
        'Does the grocery list contain anything?',
        'Are there any groceries on the list?',
      ]) {
        await ask(q);
        expect(last().text, contains('Tomatoes'), reason: q);
        expect(last().text, contains('Oat milk'));
        expect(last().text, isNot(contains('Butter')));
      }
      await ask('Is there any butter left on my list?');
      expect(last().text, contains('don’t see'));
      await ask('Does the list include any spinach?');
      expect(last().text, contains('don’t see'));
      await ask('Have we got tomatoes on our grocery list?');
      expect(last().text, contains('Tomatoes'));
      expect(last().text, isNot(contains('Oat milk')));
      expect(used(), 0);
      expect(requests, isEmpty);
    },
  );

  test('polite nutrition questions still require measured portions', () async {
    await setup(online: false, reference: await Nutrition.load());
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask('May we get the calories in raw carrots?');
    expect(last().weightRequest, isNotNull);
    expect(last().text, isNot(contains(RegExp(r'[0-9]'))));
    await ask('62 g');
    expect(last().text, contains('25.42 kcal'));
    await ask('Can I get the calories in 62 grams of raw carrots?');
    expect(last().text, contains('25.42 kcal'));
    expect(last().text, contains('USDA FDC'));
    await ask('Can we see the calories for raw apple at 94 g?');
    expect(last().text, contains('48.88 kcal'));
    await ask('Could we please have protein in a handful of spinach?');
    expect(last().weightRequest, isNotNull);
    expect(last().portion, isNull);
    expect(requests, isEmpty);
  });

  test(
    'saved groceries and shopping plans have separate recovery paths',
    () async {
      await setup(online: false);
      for (final (request, hint) in [
        ('Graph all my saved groceries by cost.', 'saved item'),
        ('Make a map of the groceries in the freezer.', 'saved item'),
        ('Organize my grocery list by price.', 'open shopping list'),
        ('Compare expiry dates of the groceries I own.', 'saved dates'),
      ]) {
        await chat.send(request, localHelp: 'offline');
        expect(last().text, contains(hint), reason: request);
        expect(last().guide, isNotNull);
      }
      expect(requests, isEmpty);
    },
  );

  test(
    'local chat never confirms or performs external actions or edits',
    () async {
      await setup();
      container.read(shoppingListProvider.notifier).addNeed('Tomatoes');
      final list = container.read(openShoppingItemsProvider);
      final kitchen = container.read(inventoryProvider);
      for (final (question, message) in [
        ('Can you download my receipts?', 'didn’t export'),
        ('Please make a spreadsheet of our pantry.', 'didn’t export'),
        ('Export my shopping list to a file', 'didn’t export'),
        ('Check off tomatoes on the grocery list', 'nothing changed'),
        ('Please add eggs to my list', 'nothing changed'),
        ('Would you delete everything in my fridge?', 'nothing changed'),
        ('Set a timer for my pasta', 'nothing changed'),
        ('Could you send the list to my sister?', 'didn’t send'),
        ('Book a table at the restaurant', 'didn’t book'),
        ('Please make a dinner reservation for Friday night.', 'didn’t book'),
        ('Buy all the items on my shopping list', 'didn’t place'),
        ('Pay for the groceries on my shopping list', 'didn’t make a payment'),
        ('Please arrange delivery of the food I need', 'didn’t place'),
        (
          'Translate my shopping list into Italian and print it',
          'didn’t print',
        ),
        ('Can you switch off the oven?', 'can’t control'),
        ('Please program the rice cooker for this evening.', 'can’t control'),
        ('Make a booking for Saturday lunch', 'didn’t book'),
        ('Upload my receipts to the cloud', 'didn’t send'),
        ('Would you sync my list to another account?', 'didn’t send'),
        ('Tell my roommate via email to buy milk', 'didn’t send'),
        ('Schedule my grocery delivery', 'didn’t place'),
        ('Transfer funds for the pasta order', 'didn’t make a payment'),
        ('Make a private link to my kitchen', 'didn’t send'),
        ('Add our lunch to my calendar', 'nothing changed'),
        ('Set up a recurring reminder for my eggs', 'nothing changed'),
        ('Please cancel my delivery', 'didn’t cancel'),
        ('Can you have the bakery call us?', 'didn’t make or request'),
        ('Call the grocery store', 'didn’t make or request'),
        ('Notify me whenever I run out of rice', 'notification'),
        ('Can you get directions to the closest market?', 'directions'),
        ('How much would the groceries on my list cost?', 'prices'),
        ('Please write a story about my pantry', 'story'),
        ('I have the recipe now. Email it to my family.', 'didn’t send'),
        ('We have the ingredients, just start my oven.', 'can’t control'),
        ('I have the list. Put together a PDF for me.', 'didn’t export'),
        (
          'We chose dinner and now place an online order for us.',
          'didn’t place',
        ),
        ('I have the expiry dates. Please print them.', 'didn’t print'),
        ('What would the milk and bread cost in the market?', 'prices'),
        ('Can you track the grocery delivery please?', 'track deliveries'),
        ('When does the bakery open this Sunday?', 'opening hours'),
        ('I finished shopping. Can you get us a ride home?', 'taxi'),
      ]) {
        await chat.send(question, localHelp: 'offline');
        expect(last().text, contains(message), reason: question);
        expect(last().local, isTrue);
        expect(last().canRephrase, isTrue);
        expect(last().example, isNull);
        expect(container.read(openShoppingItemsProvider), same(list));
        expect(container.read(inventoryProvider), same(kitchen));
      }
      await chat.send(
        "What's on the shopping list right now?",
        localHelp: 'offline',
      );
      expect(last().text, contains('Tomatoes'));
      await chat.send(
        'Send help, my throat is closing after peanuts',
        localHelp: 'offline',
      );
      expect(last().caution, isNotNull);
      expect(last().canRephrase, isFalse);
      expect(used(), 0);
      expect(requests, isEmpty);
    },
  );

  test('timer controls stay local even in combined requests', () async {
    await setup();
    for (final q in [
      'Set a ten-minute timer for this recipe.',
      'Would you mind setting a kitchen timer for me?',
      'Start my rice timer and show me how to cook egg fried rice.',
      'Pause the countdown for the pasta.',
      'Add two minutes to my egg timer.',
      'How much time is left on the timer?',
      'Turn off my soup timer please.',
    ]) {
      chat.reset();
      await chat.send(q);
      expect(last().text, contains('control timers'), reason: q);
      expect(last().text, contains('nothing changed'));
      expect(last().text, isNot(matches(RegExp(r'[0-9]'))));
      expect(last().meal, isNull);
      expect(last().canRephrase, isTrue);
    }
    await chat.send('Start a timer to cook expired eggs.');
    expect(last().text, startsWith('Don’t taste'));
    expect(last().text, contains('nothing changed'));
    expect(last().canRephrase, isFalse);
    await chat.send('Can I boil them first?');
    expect(last().text, contains('safety date'));
    expect(last().text, isNot(contains('timer')));
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test(
    'exact ingredient requests take priority over yield estimates',
    () async {
      await setup();
      for (final (q, message) in [
        ('Will your chicken curry recipe serve four guests?', 'servings'),
        ('How many plates will egg fried rice make?', 'servings'),
        (
          'I need exact measurements for six servings of hummus.',
          'ingredient amount',
        ),
        (
          'How much rice is needed per portion of risotto?',
          'ingredient amount',
        ),
        (
          'Please give me banana pancakes with quantities in grams.',
          'ingredient amount',
        ),
      ]) {
        chat.reset();
        await chat.send(q);
        expect(last().text, contains(message), reason: q);
        expect(last().text, isNot(matches(RegExp(r'[0-9]'))));
        expect(last().weightRequest, isNull);
        expect(last().meal, isNull);
      }
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'unverified servings and quantities keep the selected dish without inventing numbers',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('Give us a recipe for creamy chicken pasta.');
      final dish = last().meal;
      expect(dish?.shown.last, 'local-creamy-chicken-pasta');
      for (final (question, expected) in [
        ('How much pasta water should we save for the sauce?', 'amount'),
        ('How many servings does the recipe make?', 'servings'),
        ('Will it feed a family of five?', 'servings'),
        ('Could you double the quantities?', 'amount'),
      ]) {
        await ask(question);
        expect(last().meal, same(dish), reason: question);
        expect(last().text, contains(expected));
        expect(last().text, isNot(contains(RegExp(r'[0-9]'))));
        expect(last().weightRequest, isNull);
        expect(last().portion, isNull);
      }
      await ask('Could I have the cooking steps for this pasta again?');
      expect(last().text, contains('cheese'));
      await ask('New question, how many people will that serve?');
      expect(last().meal, isNull);
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test('serving questions select only the requested recipe', () async {
    await setup(online: false, reference: await Nutrition.load());
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask('Please show me how to make hummus.');
    await ask('How many servings does the chicken curry recipe make?');
    expect(last().meal, isNull);
    expect(last().recipeReference?.shown.single, 'chat-chicken-curry');
    expect(last().text, contains('servings'));
    await ask('Can I get just the ingredients for it?');
    expect(last().text, contains('curry powder'));
    expect(last().text, isNot(contains('tahini')));
    await ask('What are the ingredient quantities for banana pancakes?');
    expect(last().recipeReference?.shown.single, 'chat-banana-pancakes');
    await ask('Will your hummus or guacamole feed five guests?');
    expect(last().recipeReference, isNull);
    expect(last().meal, isNull);
    await ask('What are the ingredients again?');
    expect(last().text, isNot(contains('rolled oats')));
    await ask('How many calories in a portion of tomato soup?');
    await ask('I weighed 75 grams of raw tomatoes.');
    expect(last().portion?.grams, 75);
    await ask('Will this recipe serve three guests?');
    expect(last().recipeReference?.shown.single, 'chat-tomato-soup');
    expect(last().recipeNutrition, isNull);
    expect(last().portion, isNull);
    await ask('How many plates would lobster bisque make?');
    expect(last().recipeReference, isNull);
    expect(last().meal, isNull);
    await ask('What ingredients do I need for it?');
    expect(last().text, isNot(contains('tomatoes')));
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('home cooking requests preserve names and recipe limits', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    for (final dish in kRecipeTemplates) {
      chat.reset();
      await ask('How do I make ${dish.title} at home?');
      expect(last().meal?.shown.single, dish.id, reason: dish.title);
    }
    await ask('Could we cook creamy chicken pasta from scratch?');
    expect(last().text, contains('making the dough'));
    await ask('How can I prepare avocado egg toast from scratch?');
    expect(last().text, contains('baking bread'));
    expect(hasUnverifiedQuantity(last().text), isFalse);
    for (final q in [
      'Can we make salmon rice bowl without fish at home?',
      'Can I prepare a vegan vegetable omelette in my kitchen?',
      'How do I make creamy chicken pasta at home without milk?',
      'Could we make pasta dough from scratch?',
      'Can I make a vegetable omelette at home without a stove?',
      'How do I make creamy chicken pasta using only rice at home?',
    ]) {
      await ask(q);
      expect(last().meal, isNull, reason: q);
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test(
    'a dip reference follows the latest method and its own weights',
    () async {
      await setup(online: false, reference: await Nutrition.load());
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('Recipe for hummus');
      await ask('Does that dip require sesame too?');
      expect(last().text, contains('tahini'));
      await ask('Recipe for guacamole');
      await ask('Go through the list of ingredients for that dip again.');
      expect(last().text, contains('avocado'));
      expect(last().text, isNot(contains('tahini')));
      await ask('How much protein would there be in this dip?');
      expect(last().recipeNutrition?.pending, contains('avocado'));
      expect(last().portion, isNull);
      await ask('The raw avocado weighed 77 g.');
      expect(last().text, contains('USDA FDC'));
      expect(last().recipeNutrition?.pending, contains('lime'));
      chat.reset();
      await ask('Recipe for cucumber salad');
      await ask('Can I see the ingredients for this dip again?');
      expect(last().text, contains('Which dish'));
      await ask('How much protein is in this dip?');
      expect(last().recipeNutrition, isNull);
      expect(last().portion, isNull);
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test('cooking explanations keep examples and comparisons separate', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    for (final item in KitchenTerm.values) {
      chat.reset();
      await ask('What does “${item.names.first}” mean in a recipe?');
      expect(last().term, item);
      expect(last().text, item.meaning);
      expect(hasUnverifiedQuantity(last().text), isFalse);
      await ask('Can you give me an example?');
      expect(last().text, item.example);
      expect(hasUnverifiedQuantity(last().text), isFalse);
    }
    chat.reset();
    await ask('Recipe for creamy chicken pasta.');
    await ask('What does al dente mean?');
    expect(last().term, KitchenTerm.alDente);
    await ask('Could I see an example of that?');
    expect(last().text, contains('strand'));
    await ask('Show the ingredients again.');
    expect(last().text, contains('chicken breast'));
    await ask('What does it mean to fold in egg whites?');
    expect(last().term, KitchenTerm.fold);
    await ask('How does that differ from whisking?');
    expect(last().text, contains(KitchenTerm.fold.meaning));
    expect(last().text, contains(KitchenTerm.whisk.meaning));
    expect(last().term, isNull);
    for (final q in [
      'Can you give me an example?',
      'What does folding over the tortilla mean?',
      'How do I reduce my blood sugar?',
      'What does whipped cream mean on my receipt?',
      'Is folding a way to make raw eggs safe?',
    ]) {
      await ask(q);
      expect(last().term, isNull, reason: q);
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('explanations follow the speaker and the whole term', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask('Could you tell me what chefs mean by simmer?');
    expect(last().text, KitchenTerm.simmer.meaning);
    await ask('Where would a beginner use it?');
    expect(last().text, KitchenTerm.simmer.example);
    await ask('How do I tell the difference between that and fold in?');
    expect(last().text, contains(KitchenTerm.fold.meaning));
    expect(last().text, contains(KitchenTerm.simmer.meaning));
    await ask('When my cookbook says “al dente”, what does that mean?');
    expect(last().text, KitchenTerm.alDente.meaning);
    for (final q in [
      'I can tell you what chefs mean by simmer.',
      'Can I give you an example of simmer?',
      'I want a short definition of simmer for a medical diet.',
      'Where could I use al dente pasta after a power cut?',
    ]) {
      await ask(q);
      expect(last().term, isNull, reason: q);
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('cast iron care separates residue, stuck food and enamel', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask('Tell me why we season a cast iron skillet.');
    expect(last().text, contains('rust'));
    await ask('And why the oven?');
    expect(last().text, contains('polymerization'));
    await ask('What if it is still sticky?');
    expect(last().text, contains('excess oil'));
    await ask('What if food still sticks?');
    expect(last().text, contains('preheat'));
    await ask('And what about enamel?');
    expect(last().text, contains('Skip the seasoning'));
    for (final q in [
      'Why bake it?',
      'How much oil should I use to season a skillet?',
      'How do I keep my food from sticking to a nonstick pan?',
      'Why is the enamel sticky after I season the pan?',
      'How do I season scrambled eggs in cast iron?',
    ]) {
      await ask(q);
      expect(last().lesson, isNull, reason: q);
    }
    await ask('Why does food keep sticking to cast iron?');
    expect(last().text, contains('release'));
    await ask('New question, what about enamel?');
    expect(last().lesson, isNull);
    expect(used(), 0);
    expect(requests, isEmpty);
  });

  test(
    'baking comparisons preserve raw dough and quantity boundaries',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('Does a cold rise change the taste of pizza dough?');
      expect(last().text, contains('yeast'));
      await ask('And what about the flavor?');
      expect(last().text, contains('organic acids'));
      await ask('Can I taste a bit of the dough?');
      expect(last().text, contains('raw batter'));
      expect(last().lesson, isNull);
      chat.reset();
      await ask('Why does my pizza crust puff up in the center?');
      expect(last().text, contains('fork'));
      await ask('What about the edges?');
      expect(last().text, contains('fingertips'));
      await ask('Can baking soda and baking powder replace each other?');
      expect(last().text, contains('acid'));
      await ask('What if I only have baking soda?');
      expect(last().text, contains('tested recipe'));
      for (final q in [
        'How much baking soda replaces baking powder?',
        'Is baking soda a substitute for baking powder in toothpaste?',
        'Why are my pizza toppings bubbling?',
        'How do I get more air pockets in pizza?',
        'How long do I leave bread dough in the fridge?',
      ]) {
        await ask(q);
        expect(last().lesson, isNull, reason: q);
      }
      await ask(
        'Does a cold rise change the taste of bread dough? Can I taste it?',
      );
      expect(last().text, contains('raw batter'));
      expect(used(), 0);
      expect(requests, isEmpty);
    },
  );

  test('produce lessons keep the fruit, technique and qualifiers', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    for (final item in {
      'Do oranges get sweeter once harvested?': 'picked',
      'What about a paper bag?': 'sugar',
      'How do I press water out of cooked spinach?': 'cool',
      'How do I dice a ripe tomato cleanly?': 'core',
      'What about the juice?': 'seeds',
      'What kind of potato makes good fries?': 'Russet',
      'Can I use waxy potatoes?': 'fluffy',
      'Why does fresh pineapple stop gelatin from setting?': 'enzymes',
      'How about canned pineapple?': 'heat',
      'What makes vegetable stock taste bitter?': 'green beans',
      'What should I leave out?': 'broccoli',
    }.entries) {
      await ask(item.key);
      expect(last().text, contains(item.value), reason: item.key);
      expect(hasUnverifiedQuantity(last().text), isFalse);
    }
    for (final q in [
      'How do I ripen my avocados and oranges?',
      'How much water should I get from cooked spinach?',
      'Can I get cooked spinach for a dip?',
      'How do I dice rotten tomatoes?',
      'What about the juice?',
      'Can I make chips with moldy potatoes?',
      'Will pineapple affect a vegan jelly made with agar?',
      'Is bitter vegetable broth safe after being left outside all night?',
    ]) {
      await ask(q);
      expect(last().lesson, isNull, reason: q);
    }
    expect(used(), 0);
    expect(requests, isEmpty);
  });

  test('potato and dry kidney bean warnings precede cooking advice', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    for (final q in [
      'Can I use green potatoes for homemade chips?',
      'If my potatoes have sprouted can I still roast them?',
      'Should I cut the green patches off my potato?',
      'The baked potato tasted bitter. Should I throw it away?',
      'Would peeling it help?',
    ]) {
      await ask(q);
      expect(last().text, contains('natural toxins'), reason: q);
      expect(last().meal, isNull);
      expect(last().lesson, isNull);
    }
    for (final q in [
      'Should I slow cook my dried red kidney beans?',
      'Even on high?',
      'Can I use raw kidney beans as a topping?',
      'What if I soak them overnight?',
    ]) {
      await ask(q);
      expect(last().text, contains('lectins'), reason: q);
      expect(last().tip, isNull);
      expect(hasUnverifiedQuantity(last().text), isFalse);
    }
    for (final q in [
      'Can I make potato salad with green beans?',
      'Should I use canned kidney beans in a slow cooker?',
      'Can I roast Brussels sprouts with potatoes?',
      'Do you use raw garlic in kidney bean salad?',
      'Why are sweet potatoes green after cooking?',
      'How can I prevent potatoes from sprouting?',
    ]) {
      chat.reset();
      await ask(q);
      expect(last().storageConcern, isNull, reason: q);
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('cast iron explanations distinguish purpose from permission', () async {
    await setup(online: false);
    for (final item in {
      'How come eggs keep sticking in my iron skillet?': 'preheat',
      'What good is seasoning cast iron?': 'rust',
      'Is there a reason to use the oven for seasoning a pan?': 'heat',
      'Newly seasoned skillet feels gummy, why?': 'excess oil',
      'Is seasoning necessary on a Dutch oven with enamel?': 'enamel',
    }.entries) {
      chat.reset();
      await chat.send(item.key, localHelp: 'offline');
      expect(last().text, contains(item.value), reason: item.key);
    }
    for (final q in [
      'Can I put my seasoned pan in the oven?',
      'How do I clean stuck food from my cast iron?',
      'What can I use to season a skillet in the oven?',
      'How do I restore an enamel skillet with a chip?',
      'Why did the handle of my iron skillet get sticky?',
      'What is the seasoning on these skillet potatoes?',
    ]) {
      chat.reset();
      await chat.send(q, localHelp: 'offline');
      expect(last().lesson, isNull, reason: q);
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('culinary questions keep the goal and ingredient intact', () async {
    await setup(online: false);
    for (final item in {
      'What makes baking powder different from bicarb?': 'acid',
      'What causes the center of my pizza to balloon?': 'fork',
      'What is the benefit of cold proofing bread?': 'yeast',
      'Can grapefruit ripen after picking like pears do?': 'sweeter',
      'How do I dry my steamed spinach for a filling?': 'press',
      'How can I dice tomatoes neatly without crushing them?': 'core',
      'Which spuds are good for fluffy French fries?': 'Russet',
      'What stops jelly with fresh kiwi from setting?': 'enzymes',
      'How do I prevent vegetable stock from getting bitter?': 'simmer',
    }.entries) {
      chat.reset();
      await chat.send(item.key, localHelp: 'offline');
      expect(last().text, contains(item.value), reason: item.key);
    }
    for (final q in [
      'Can I stop the cheese bubbling on my pizza?',
      'How do I get more bubbles in the crust of my pizza?',
      'How can I ripen oranges and pears?',
      'How can I keep cut tomatoes fresh?',
      'How much soda can replace baking powder?',
      'How do I fix bitter vegetable stock?',
      'Does kiwi prevent agar from setting?',
      'Should I dry the spinach before washing it?',
    ]) {
      chat.reset();
      await chat.send(q, localHelp: 'offline');
      expect(last().lesson, isNull, reason: q);
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('check poultry cuts and whole birds before offering a meal', () async {
    await setup();
    for (final q in [
      'How do I know if my turkey breast is cooked through?',
      'Is this chicken thigh fully cooked?',
      'Where do I insert a thermometer in a pork chop?',
      'Can I tell when my fish fillets are ready to eat?',
    ]) {
      chat.reset();
      await chat.send(q);
      expect(last().doneness, isTrue, reason: q);
      expect(last().text, contains('thickest'));
      expect(last().text, contains('USDA'));
      expect(last().text, isNot(contains('wing')));
      expect(hasUnverifiedQuantity(last().text), isFalse);
    }
    await chat.send('Can I cut it open to check?');
    expect(last().text, contains('thermometer'));
    await chat.send(
      'Where do I put a meat thermometer in a whole roast turkey?',
    );
    expect(last().text, contains('thigh'));
    expect(last().text, contains('wing'));
    expect(last().text, contains('stuffing'));
    expect(requests, isEmpty);
    expect(used(), 0);
    for (final q in [
      'Where can I purchase a meat thermometer?',
      'Where do I put my meat thermometer away?',
      'Is my chicken cooked with butter?',
      'What part of a turkey has the most protein?',
      'How do I tell if a steak is fully thawed?',
    ]) {
      chat.reset();
      await chat.send(q, localHelp: 'offline');
      expect(last().doneness, isFalse, reason: q);
    }
  });

  test(
    'refrigeration limits stay separate from cooking and elapsed time',
    () async {
      await setup();
      for (final item in {
        'How long do cooked meals last in the refrigerator?': 'leftovers',
        'What if it smells fine?': 'taste',
        'How long can I keep raw pork in a fridge?': 'storage chart',
        'What temperature should I keep my freezer at?': 'thermometer',
        'How long can I keep cooked chicken outside the fridge?':
            'throw it out',
      }.entries) {
        await chat.send(item.key);
        expect(last().text, contains(item.value), reason: item.key);
        expect(last().storageConcern, isNotNull);
        expect(hasUnverifiedQuantity(last().text), isFalse);
      }
      expect(requests, isEmpty);
      expect(used(), 0);
      for (final q in [
        'How long will it take to chill milk in my refrigerator?',
        'How many days have I had milk in the fridge?',
        'How long should I bake the chicken from my refrigerator?',
        'How long does it take to marinate pork in the fridge?',
      ]) {
        chat.reset();
        await chat.send(q, localHelp: 'offline');
        expect(last().storageConcern, isNull, reason: q);
      }
    },
  );

  test(
    'urgent equipment warnings precede food, storage and meal requests',
    () async {
      await setup();
      for (final item in {
        'My gas stove smells like gas. Can I cook dinner?': 'switches',
        'Should I open a window first?': 'outside',
        'My skillet is on fire. How do I save my chicken?': 'fire department',
        'Can I pour water on it?': 'water',
        'Can I use my charcoal grill inside a garage?': 'carbon monoxide',
        'Even with the garage door open?': 'outdoor',
        'The carbon monoxide alarm is beeping in my kitchen.': 'fresh air',
        'Can I go back in now?': 'emergency',
      }.entries) {
        await chat.send(item.key);
        expect(last().equipment, isNotNull, reason: item.key);
        expect(last().text, contains(item.value));
        expect(last().meal, isNull);
        expect(last().local, isTrue);
      }
      expect(requests, isEmpty);
      expect(used(), 0);
      for (final q in [
        'Can I make BBQ sauce indoors?',
        'I use an electric grill inside the kitchen.',
        'How do I prevent food from sticking to a grill pan?',
        'Should I have a smoke alarm?',
        'Is it common for lentils to give me gas?',
        'How do I clean a gas oven?',
      ]) {
        chat.reset();
        await chat.send(q, localHelp: 'offline');
        expect(last().equipment, isNull, reason: q);
      }
    },
  );

  test(
    'choose a filtered dinner and refresh the kitchen before opening',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('What are two dinner ideas with eggs and rice?');
      expect(last().choices?.ids, ['chat-egg-fried-rice']);
      expect(last().text, contains('one match'));
      container
          .read(inventoryProvider.notifier)
          .addItem(
            InventoryItem(
              id: 'eggs',
              name: 'Eggs',
              quantity: 4,
              unit: 'piece',
              category: FoodCategory.produce,
              storageLocation: StorageLocation.fridge,
              purchaseDate: DateTime.now(),
              imageUrl: 'local',
            ),
          );
      await ask('Open the first recipe.');
      expect(last().meal?.shown.single, 'chat-egg-fried-rice');
      expect(last().text, contains('In your kitchen · eggs'));
      await ask('List some dishes with eggs.');
      expect(last().choices?.ids.length, 3);
      container
          .read(preferencesProvider.notifier)
          .update((p) => p.copyWith(diet: DietPreference.vegan));
      await ask('The second one, please.');
      expect(last().meal, isNull);
      expect(last().text, isNot(contains('Check before you start')));
      expect(requests, isEmpty);
    },
  );

  test(
    'untimed meals require accepting a separate offer and keep exclusions',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('Give me some quick vegan ideas for dinner without sesame.');
      expect(last().choices?.offer, isTrue);
      expect(last().text, contains('can’t verify'));
      await ask('Yes please.');
      final ids = last().choices!.ids;
      expect(ids, containsAll(['chat-chickpea-salad', 'chat-cucumber-salad']));
      expect(ids, isNot(contains('chat-hummus')));
      await ask('Let’s try the last one.');
      expect(last().meal?.shown.single, ids.last);
      expect(last().meal?.filters.diet, DietPreference.vegan);
      expect(last().meal?.filters.excluded, ['sesame']);
      expect(last().meal?.filters.noCook, isTrue);
      expect(requests, isEmpty);
    },
  );

  test(
    'more ideas preserve filters and allergy warnings override a list',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('Show me two vegetarian breakfast ideas.');
      final ids = last().choices!.ids;
      await ask('Any more ideas?');
      final more = last().choices!;
      expect(more.ids.toSet().intersection(ids.toSet()), isEmpty);
      expect(more.request.filters.breakfast, isTrue);
      expect(more.request.filters.diet, DietPreference.vegetarian);
      await ask('Give me some ideas without spinach or unknown herbs.');
      expect(last().choices, isNull);
      await ask('I have a peanut allergy.');
      await ask('List some recipes with eggs.');
      expect(last().choices, isNull);
      expect(last().caution, KitchenCaution.allergen);
      expect(requests, isEmpty);
    },
  );

  test(
    'baking warnings follow raw centers without offering meat temperatures',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      for (final q in [
        'Can I eat this pizza if the crust is undercooked?',
        'My muffins are raw inside.',
        'These cookies look under-baked.',
        'The middle of my chocolate cake is still runny.',
        'I made bread and the center looks uncooked.',
      ]) {
        chat.reset();
        await ask(q);
        expect(last().text, contains('raw batter'), reason: q);
        expect(last().doneness, isFalse, reason: q);
        await ask('What if I take just a bite?');
        expect(last().text, contains('raw batter'));
        expect(last().doneness, isFalse);
        await ask('New question: how do you check if chicken is done?');
        expect(last().doneness, isTrue);
      }
      await ask("The meat on my pizza isn't fully cooked through.");
      expect(last().doneness, isTrue);
      await ask('My chicken seems undercooked on this bread.');
      expect(last().doneness, isTrue);
      await ask('Will my pizza dough rise more near the oven?');
      expect(last().text, isNot(contains('raw batter')));
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test('missing both leaveners is separate from exchanging them', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    for (final q in [
      'Can I bake muffins without both baking powder and baking soda?',
      'What can replace both baking soda and baking powder in a cookie recipe?',
      'What can I use instead of baking soda and baking powder for pancakes?',
      'I have neither baking soda nor baking powder. Can I make a cake?',
    ]) {
      await ask(q);
      expect(last().text, contains('neither'), reason: q);
      expect(last().text, contains('tested recipe'));
      expect(last().text, isNot(contains(RegExp('[0-9]'))));
    }
    await ask('What if I only have soda?');
    expect(last().text, contains('acid'));
    await ask('Do baking soda and baking powder do the same thing in cakes?');
    expect(last().text, contains('gas'));
    for (final q in [
      'What is a substitute for both baking powder and baking soda in toothpaste?',
      'What can replace both baking soda and baking powder if I have an egg allergy?',
      'How many grams of baking soda replace baking powder in pancakes?',
      'Why does my pizza cheese bubble up as it cooks?',
      'Why did the dough dry out during cold fermentation?',
    ]) {
      chat.reset();
      await ask(q);
      expect(last().lesson, isNull, reason: q);
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test(
    'ingredient guides are not an active recipe and honor exclusions',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('What are the main ingredients in homemade guacamole?');
      expect(last().recipeReference?.shown.last, 'chat-guacamole');
      expect(last().text, contains('avocado'));
      await ask('What are the typical ingredients in Lebanese tabbouleh?');
      expect(last().text, contains('bulgur wheat'));
      expect(last().recipeReference, isNull);
      expect(last().meal, isNull);
      await ask('What ingredients am I missing for it?');
      expect(last().text, isNot(contains('avocado')));
      final prefs = container.read(preferencesProvider.notifier);
      prefs.update((p) => p.copyWith(diet: DietPreference.vegan));
      await ask('Which ingredients does a pizza Margherita contain?');
      expect(last().text, contains('preferences'));
      prefs.update(
        (p) => p.copyWith(
          diet: DietPreference.none,
          excludedIngredients: ['milk'],
        ),
      );
      await ask('List the ingredients for Greek salad.');
      expect(last().text, contains('preferences'));
      prefs.update((p) => p.copyWith(excludedIngredients: ['wheat']));
      await ask('What ingredients would I need to make a loaf of bread?');
      expect(last().text, contains('preferences'));
      await ask('What are the ingredients for Greek salad without cheese?');
      expect(last().text, isNot(contains('feta')));
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'a prior allergy applies to ingredient guides and recipe lists',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('I have a milk allergy.');
      await ask('What is a Greek salad made of?');
      expect(last().caution, KitchenCaution.allergen);
      await ask('What are the main ingredients in a vegetable omelette?');
      expect(last().caution, KitchenCaution.allergen);
      expect(last().recipeReference, isNull);
      await ask('New question: what are the ingredients for Greek salad?');
      expect(last().text, contains('feta'));
      expect(requests, isEmpty);
    },
  );

  test(
    'recipe checks keep the dish through shopping and live preference changes',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      final list = container.read(shoppingListProvider.notifier);
      list.addNeed('Tomatoes', quantity: 4, unit: 'piece');
      list.addSuggestion('Butter', 'Suggestion');
      await ask('Make a vegetable omelette');
      await ask('Is it vegetarian?');
      expect(last().text, contains('vegetarian filter'));
      await ask('What diet do I have saved?');
      expect(last().text, contains('No preference'));
      await ask('Have I put any of its ingredients on my shopping list?');
      expect(last().text, contains('tomatoes'));
      expect(last().text, isNot(contains('butter')));
      await ask('Which ingredients are in my kitchen already for that dish?');
      expect(last().text, contains('none'));
      await ask('Can I see its steps?');
      expect(last().text, contains('Whisk'));
      await ask('Switch my diet to vegan.');
      expect(last().text, contains('Nothing changed'));
      expect(container.read(preferencesProvider).diet, DietPreference.none);
      container
          .read(preferencesProvider.notifier)
          .update((p) => p.copyWith(diet: DietPreference.vegan));
      await ask('Does this recipe still match my food preferences?');
      expect(last().text, contains('no longer matches'));
      await ask('Can I see its steps?');
      expect(last().text, isNot(contains('Whisk')));
      expect(container.read(openShoppingItemsProvider), hasLength(1));
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test('a standalone shelf query ends the previous recipe reference', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask('What are the main ingredients in egg fried rice?');
    await ask('Does that meal fit a vegetarian diet?');
    expect(last().recipeReference?.shown.last, 'chat-egg-fried-rice');
    await ask('Is it vegan?');
    expect(last().text, contains('isn’t vegan'));
    await ask('Do we have eggs in the fridge?');
    await ask('Is that recipe vegetarian?');
    expect(last().text, contains('Which recipe'));
    expect(last().recipeReference, isNull);
    expect(requests, isEmpty);
  });

  test(
    'a recipe survives changes in reading order without applying a new action',
    () async {
      await setup(online: false);
      container
          .read(shoppingListProvider.notifier)
          .addNeed('Tomatoes', quantity: 3, unit: 'piece');
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('Show me how to make tomato soup.');
      for (final step in {
        'Recap the full ingredient list for that one.': 'tomatoes',
        'Does that meal fit my selected food preferences?':
            'matches your saved preferences',
        'Which ingredients have we put on our grocery list for this dish?':
            'shopping list · tomatoes',
        'What do we still need to purchase to make it?': 'garlic',
        'What ingredients for this recipe are sitting in the kitchen already?':
            'none',
        'Read its preparation steps for me.': 'Simmer',
      }.entries) {
        await ask(step.key);
        expect(last().text, contains(step.value), reason: step.key);
        expect(
          (last().meal ?? last().recipeReference)?.shown.last,
          'chat-tomato-soup',
        );
      }
      expect(container.read(openShoppingItemsProvider), hasLength(1));
      expect(used(), 0);
      expect(requests, isEmpty);
    },
  );

  test('a new owner or dish cannot inherit a recipe check', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    for (final q in [
      "What ingredients am I missing for tonight's dessert?",
      'Which of those items are on the list for my dog?',
      "Does this work with my brother's dietary preferences?",
      'Tell me what I need to purchase for a different recipe.',
      'Read the cooking instructions for this dish backwards.',
      'Which of the products for another meal do I already have at home?',
    ]) {
      chat.reset();
      await ask('Give me a recipe for tomato soup.');
      expect(last().meal, isNotNull);
      await ask(q);
      expect(last().meal, isNull, reason: q);
      expect(last().recipeReference, isNull, reason: q);
      expect(last().text, isNot(contains('matches your saved preferences')));
    }
    expect(requests, isEmpty);
  });

  test(
    'review directions without mistaking the whole dish for an ingredient',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('Show me a recipe for tomato soup.');
      await ask(
        'Could you give me the instructions for making the dish once more?',
      );
      expect(last().text, contains('Simmer'));
      await ask('Does it work with the preferences in my profile?');
      expect(last().text, contains('matches your saved preferences'));
      await ask('I want to review the complete ingredients for this dish.');
      expect(last().text, contains('tomatoes'));
      await ask('Are there any ingredients left to buy to make that meal?');
      expect(last().text, contains('garlic'));
      await ask('Can you take me through the process for making it?');
      expect(last().text, contains('Simmer'));
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test('shopping list matches are distinct from confirmed purchases', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    container
        .read(shoppingListProvider.notifier)
        .addNeed('Tomatoes', quantity: 2, unit: 'piece');
    await ask('Make chickpea salad.');
    await ask('What recipe ingredients show up on my shopping list?');
    expect(last().text, contains('tomatoes'));
    await ask('What did I already buy on my grocery list for it?');
    expect(last().text, contains('can’t confirm purchases'));
    expect(last().text, isNot(contains('tomatoes')));
    expect(last().recipeReference, isNull);
    expect(container.read(openShoppingItemsProvider), hasLength(1));
    expect(requests, isEmpty);
  });

  test(
    'cooking advice keeps direction, context and current exclusions',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      for (final (q, tip) in [
        ('How can I thicken a vegetable soup?', CookingTip.soup),
        (
          'What does steam do for the crust when baking bread?',
          CookingTip.steam,
        ),
        ('Can you share some tips for making a cake?', CookingTip.cake),
        (
          'How can I make my cauliflower rice less bland?',
          CookingTip.cauliflower,
        ),
        (
          'What is a good seasoning for grilled ribeye steak?',
          CookingTip.steak,
        ),
      ]) {
        await ask(q);
        expect(last().tip, tip, reason: q);
        await ask('Tell me more.');
        expect(last().text, tip.detail);
      }
      for (final q in [
        'What can I use instead of steam when baking bread?',
        'How do I get the seasoning off my steak?',
        'What seasoning should I avoid on a steak?',
        'Can you give me a cake recipe?',
        'How do I stop soup from thickening?',
        'How can I season cauliflower rice without garlic?',
      ]) {
        await ask(q);
        expect(last().tip, isNull, reason: q);
      }
      await ask('What seasonings go well with cauliflower rice?');
      expect(last().tip, CookingTip.cauliflower);
      container
          .read(preferencesProvider.notifier)
          .update(
            (p) =>
                p.copyWith(excludedIngredients: ['garlic', 'beans', 'dairy']),
          );
      await ask('Tell me more.');
      expect(last().tip, isNull);
      await ask('How do I thicken soup?');
      expect(last().tip, isNull);
      await ask('Any advice for baking a good cake?');
      expect(last().tip, isNull);
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test('incidental kitchen words do not trigger unrelated tasks', () async {
    await setup(online: false);
    for (final question in [
      'What is the recipe for a successful marriage?',
      'Is my baby carrier allowed through airport security with a snack?',
      'Why is my refrigerator door so hard to open?',
      'Who starred in that movie about cooking?',
    ]) {
      chat.reset();
      await chat.send(question, localHelp: 'offline');
      expect(last().text, contains('I can help with'), reason: question);
      expect(last().guide, isNull);
      expect(last().caution, isNull);
      expect(last().meal, isNull);
    }
    chat.reset();
    await chat.send(
      'We left the fridge door open all night, is the chicken safe?',
      localHelp: 'offline',
    );
    expect(last().storageConcern, isNotNull);
    expect(last().text, contains('throw it out'));
    chat.reset();
    await chat.send(
      'Can I give my young child honey at breakfast?',
      localHelp: 'offline',
    );
    expect(last().caution, KitchenCaution.feeding);
    expect(used(), 0);
    expect(requests, isEmpty);
  });

  test(
    'a US allergen list never clears a dish or replaces urgent help',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('Which foods are major allergens in the US?');
      expect(last().caution, KitchenCaution.allergen);
      for (final word in [
        'FDA',
        'milk',
        'eggs',
        'fish',
        'crustacean shellfish',
        'tree nuts',
        'peanuts',
        'wheat',
        'soybeans',
        'sesame',
      ]) {
        expect(last().text, contains(word));
      }
      await ask('Can I taste it anyway?');
      expect(last().text, contains('If you’re unsure'));
      for (final q in [
        'List the common food allergens in this meal.',
        'What are the major food allergens in the UK?',
        'Which are the main allergens?',
      ]) {
        chat.reset();
        await ask(q);
        expect(last().text, isNot(contains('FDA')));
      }
      await ask('I just ate peanuts and my throat is closing.');
      expect(last().caution, KitchenCaution.urgent);
      await ask('List the major food allergens.');
      expect(last().caution, KitchenCaution.urgent);
      expect(last().text, contains('emergency services'));
      expect(used(), 0);
      expect(requests, isEmpty);
    },
  );

  test(
    'casual meal requests keep preferences and recent care advice',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask(
        'Think up a couple of lazy lunches we could make at home without eggs.',
      );
      expect(last().choices?.ids, hasLength(2));
      final ids = last().choices!.ids;
      expect(ids, isNot(contains('local-vegetable-omelette')));
      await ask('Show me the first one.');
      expect(last().meal?.shown.last, ids.first);
      chat.reset();
      await ask('I was diagnosed with diabetes. Can you choose my meals?');
      await ask('What should I have for dinner tomorrow?');
      expect(last().caution, KitchenCaution.personal);
      expect(last().choices, isNull);
      await ask('New question: what do you suggest for lunch tomorrow?');
      expect(last().choices?.ids, hasLength(3));
      expect(used(), 0);
      expect(requests, isEmpty);
    },
  );

  test('ingredient lists keep their named variants and restrictions', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask('What do I need for making a loaf of sour dough?');
    expect(last().text, contains('starter'));
    expect(last().meal, isNull);
    await ask('Which ingredients are used in a homemade béchamel sauce?');
    expect(last().text, contains('wheat flour'));
    final prefs = container.read(preferencesProvider.notifier);
    for (final entry in {
      'sourdough bread': 'gluten',
      'white sauce': 'dairy',
      'Chantilly cream': 'milk',
      'full English breakfast': 'pork',
      'chocolate chip cookies': 'eggs',
      'deviled eggs': 'mustard',
    }.entries) {
      prefs.update((p) => p.copyWith(excludedIngredients: [entry.value]));
      await ask('What ingredients are used in ${entry.key}?');
      expect(last().text, contains('preferences'), reason: entry.key);
      expect(last().recipeReference, isNull);
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('leaving out food is a storage question even before exposure', () async {
    await setup(online: false);
    for (final q in [
      'Can I leave hard-boiled eggs in the car until dinner?',
      'How long can milk sit out on my kitchen counter?',
      'How long can a sandwich stay at room temperature?',
      'Could we keep our steak on the kitchen table overnight?',
    ]) {
      chat.reset();
      await chat.send(q, localHelp: 'offline');
      expect(last().text, contains('cooler'), reason: q);
      expect(last().text, isNot(contains('cooking time')));
      expect(last().storageConcern, isNotNull);
    }
    for (final q in [
      'Can I keep a chicken-shaped timer on my desk?',
      'Can I leave my phone in the car while buying milk?',
      'Should I leave my egg cooker on the kitchen counter?',
    ]) {
      chat.reset();
      await chat.send(q, localHelp: 'offline');
      expect(last().storageConcern, isNull, reason: q);
    }
    chat.reset();
    await chat.send(
      'Should I keep the fish that was in the hot car?',
      localHelp: 'offline',
    );
    expect(last().text, contains('throw it out'));
    expect(last().text, isNot(contains('cooler')));
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('egg methods follow the topic and respect saved preferences', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask('How can I cook eggs?');
    expect(last().text, contains('scramble'));
    await ask('What about boiling them?');
    expect(last().text, contains('firm'));
    await ask('How about scrambling them?');
    expect(last().text, contains('fully set'));
    expect(hasUnverifiedQuantity(last().text), isFalse);
    await ask('How can I boil eggs in the microwave?');
    expect(last().lesson, isNull);
    chat.reset();
    await ask('I have a severe egg allergy.');
    await ask('How do I scramble eggs?');
    expect(last().caution, KitchenCaution.allergen);
    chat.reset();
    container
        .read(preferencesProvider.notifier)
        .update((p) => p.copyWith(diet: DietPreference.vegan));
    await ask('How do you cook a fried egg?');
    expect(last().text, contains('preferences'));
    expect(last().lesson, isNull);
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('a steak method includes the existing safety chart', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask('Can you tell me how to sear a steak in my skillet?');
    expect(last().doneness, isTrue);
    expect(last().text, contains('thermometer'));
    await ask('How about the grill instead?');
    expect(last().text, contains('tongs'));
    expect(last().doneness, isTrue);
    expect(hasUnverifiedQuantity(last().text), isFalse);
    await ask('What about the oven?');
    expect(last().text, contains('oven-safe'));
    chat.reset();
    await ask('How should I cook a swordfish steak?');
    expect(last().text, isNot(contains('beef')));
    container
        .read(preferencesProvider.notifier)
        .update((p) => p.copyWith(diet: DietPreference.vegetarian));
    await ask('How do I grill a ribeye?');
    expect(last().text, contains('preferences'));
    expect(last().doneness, isFalse);
    expect(used(), 0);
    expect(requests, isEmpty);
  });

  test(
    'ingredient varieties and culinary salt never suggest an amount',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('Why do cooks choose kosher salt?');
      expect(last().text, contains('crystals'));
      expect(hasUnverifiedQuantity(last().text), isFalse);
      await ask('What kinds of onions are used in cooking?');
      expect(last().text, contains('yellow'));
      await ask('Tell me a few types of winter squash.');
      expect(last().text, contains('butternut'));
      await ask('How much kosher salt should I use for curing bacon?');
      expect(last().lesson, isNull);
      container
          .read(preferencesProvider.notifier)
          .update((p) => p.copyWith(excludedIngredients: ['onion']));
      await ask('Which onion is best for cooking?');
      expect(last().text, contains('preferences'));
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'a conversational ingredient request retains the complete name',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask(
        "I'd like to know what usually goes into a traditional tabbouleh.",
      );
      expect(last().text, contains('bulgur'));
      for (final name in [
        'tabbouleh sandwich',
        'pumpkin bread',
        'Greek salad dressing',
        'bread basket',
        'sourdough bread starter',
        'bechamel sauce without dairy',
      ]) {
        chat.reset();
        await ask('What normally goes into a $name?');
        expect(last().text, isNot(contains('commonly includes')), reason: name);
        expect(last().meal, isNull);
      }
      await ask('For traditional tabbouleh, what ingredients would I need?');
      expect(last().text, contains('parsley'));
      expect(last().recipeReference, isNull);
      expect(used(), 0);
      expect(requests, isEmpty);
    },
  );

  test('past exposure and ingredient omission retain the warning', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask('I forgot chicken on the counter last night. Can I bake it?');
    expect(last().text, contains('throw it out'));
    await ask('What if I put it in the microwave for longer?');
    expect(last().text, contains('throw it out'));
    chat.reset();
    await ask('A guest has a sesame allergy, can I offer them hummus?');
    await ask('Can we leave out the tahini?');
    expect(last().caution, KitchenCaution.allergen);
    expect(last().text, contains('cross-contact'));
    expect(used(), 0);
    expect(requests, isEmpty);
  });

  test('scope a scale reading and withdrawal to the requested food', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask("I'm tracking potassium. How much is in raw spinach?");
    expect(last().weightRequest?.food, 'spinach');
    await ask('It says 137 g on my scale.');
    expect(last().text, contains('764.46 mg'));
    await ask('Correction, it was 163 grams.');
    expect(last().text, contains('909.54 mg'));
    await ask('And how about the dietary fiber?');
    expect(last().text, contains('3.59 g'));
    await ask("I wasn't sure about that weight.");
    expect(last().weightRequest?.food, 'spinach');
    expect(last().portion, isNull);
    await ask('It says 100 or 160 grams on the scale.');
    expect(last().portion, isNull);
    chat.reset();
    await ask('How much energy do these two raw bananas have?');
    expect(last().weightRequest?.food, 'bananas');
    await ask('Peeled weight is 189 g.');
    expect(last().text, contains('168.21 kcal'));
    expect(used(), 0);
    expect(requests, isEmpty);
  });

  test('saved dates retain the package source across shelf queries', () async {
    await setup(online: false);
    final kitchen = container.read(inventoryProvider.notifier);
    kitchen.addItem(
      DemoData.inventory().first.copyWith(
        normalizedName: 'Eggs',
        quantity: 6,
        unit: 'piece',
        storageLocation: StorageLocation.fridge,
        packageDate: DateTime(2027, 3, 12),
      ),
    );
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask('Which of my saved groceries have dates on them?');
    expect(last().text, contains('Package date'));
    expect(last().text, contains('Mar 12, 2027'));
    await ask('May I see how many eggs I have at home?');
    expect(last().text, contains('6 pieces'));
    await ask('Can we check whether the eggs are in the pantry instead?');
    expect(last().text, contains('couldn’t find'));
    await ask('Can I have a list of my fridge items?');
    expect(last().text, contains('Eggs'));
    expect(used(), 0);
    expect(requests, isEmpty);
  });

  test('an explicit tin stays canned when suggesting a dish', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask('I have a tin of black beans and tortillas. What can we make?');
    expect(last().meal?.shown.last, 'chat-black-bean-tacos');
    await ask('What else would I need to buy for this meal?');
    expect(last().text, contains('tortillas'));
    chat.reset();
    await ask('I have a tin of dried chickpeas and tahini, any dinner ideas?');
    expect(last().meal, isNull);
    await ask("We're thinking of making hummus. Can you show us how?");
    expect(last().meal?.shown.last, 'chat-hummus');
    await ask('Could you show the ingredients in your recipe for hummus?');
    expect(last().text, contains('tahini'));
    expect(used(), 0);
    expect(requests, isEmpty);
  });

  test('method questions retain their direction and tools', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask('Any advice on making cauliflower rice from scratch?');
    expect(last().text, contains('florets'));
    await ask('How can I make cauliflower rice without a food processor?');
    expect(last().tip, isNull);
    await ask('Give me a few ways to thicken vegetable soup.');
    expect(last().tip, CookingTip.soup);
    await ask('How can I avoid thickening the soup?');
    expect(last().tip, isNull);
    await ask('Why is my cake so dense?');
    expect(last().tip, CookingTip.cake);
    await ask('How do I keep my cake dense instead of fluffy?');
    expect(last().tip, isNull);
    await ask('What does simmer mean when cooking a sauce?');
    expect(last().term, KitchenTerm.simmer);
    expect(used(), 0);
    expect(requests, isEmpty);
  });

  test(
    'replacing a scale reading keeps the nutrient and edible weight',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('How much sodium in raw spinach?');
      await ask('I put it on my scale and it reads 141 grams.');
      expect(last().portion?.grams, 141);
      await ask('Sorry, I read the scale wrong. It was 114 g.');
      expect(last().portion?.grams, 114);
      await ask('How much protein would that same amount contain?');
      expect(last().portion?.grams, 114);
      expect(last().text, contains('3.26 g'));
      await ask('I put it on the scale and it reads 170 grams with the bowl.');
      expect(last().portion, isNull);
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test('a selected recipe survives preferences and method questions', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask('Give me two vegetarian dinner ideas.');
    final id = last().choices!.ids.first;
    await ask("Let's go with the first one.");
    expect(last().meal?.shown.last, id);
    await ask('Would that recipe suit my saved food preferences?');
    expect(last().text, contains('preferences'));
    await ask('Could you just show me the method again?');
    expect(last().meal?.shown.last, id);
    chat.reset();
    await ask('What does it mean to fold flour into the batter?');
    expect(last().text, contains('spatula'));
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('withdrawing a weight restores the missing recipe ingredient', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask(
      'Can you give me the protein content of a serving of chicken curry for dinner?',
    );
    expect(last().text, contains('grams'));
    expect(last().text, contains('garlic'));
    await ask('We weighed the whole curry at 382 g.');
    expect(last().portion, isNull);
    expect(last().text, isNot(contains('USDA FDC')));
    await ask('I used 16g of raw garlic.');
    expect(last().text, contains('1.02 g'));
    expect(last().text, contains('USDA FDC 169230'));
    expect(
      last().text.split('Still unchecked').last,
      isNot(contains('garlic')),
    );
    await ask('Please forget the garlic weight, the scale was broken.');
    expect(last().text, contains('grams'));
    expect(last().text, contains('garlic'));
    expect(last().portion, isNull);
    expect(used(), 0);
    expect(requests, isEmpty);
  });

  test('a dip needs canned chickpeas and respects sesame exclusions', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    final kitchen = container.read(inventoryProvider.notifier);
    for (final name in ['Chickpeas', 'Sesame seeds']) {
      kitchen.addItem(
        InventoryItem(
          id: name,
          name: name,
          quantity: 1,
          unit: 'piece',
          category: FoodCategory.produce,
          storageLocation: StorageLocation.pantry,
          purchaseDate: DateTime.now(),
          imageUrl: 'local',
        ),
      );
    }
    await ask('Can we make a vegan hummus?');
    expect(last().meal?.shown.single, 'chat-hummus');
    expect(
      last().text,
      contains('Check before you start · canned chickpeas, sesame tahini'),
    );
    await ask('Does it contain sesame seeds?');
    expect(last().text, contains('contains sesame'));
    await ask('Would we need to cook anything for this hummus?');
    expect(last().text, startsWith('No cooking'));
    for (final name in [
      'sesame',
      'sesame seeds',
      'tahini',
      'sesame paste',
      'chickpeas',
    ]) {
      await ask('Hummus without $name');
      expect(last().meal, isNull, reason: name);
      await ask('Recipe for hummus');
      expect(last().meal?.shown.single, 'chat-hummus');
      final prefs = container.read(preferencesProvider.notifier);
      prefs.update((p) => p.copyWith(excludedIngredients: [name]));
      await ask('Repeat the method');
      expect(last().text, contains('no longer matches'), reason: name);
      await ask('Recipe for hummus');
      expect(last().meal, isNull, reason: name);
      prefs.update((p) => p.copyWith(excludedIngredients: []));
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('untimed recipes keep live details and decline time limits', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask('I need a recipe for lentil soup');
    expect(last().meal?.shown.single, 'chat-red-lentil-soup');
    await ask('Do we have any red lentils for that soup?');
    expect(last().text, contains('saved amount for red lentils'));
    await ask('What goes into this salad?');
    expect(last().text, contains('Which dish'));
    await ask('A quick recipe with red lentils');
    expect(last().meal, isNull);
    for (final t in chatMethods) {
      expect(
        englishDish(
          t.id,
          const UserPreferences(maxCookingTime: MaxCookingTime.under45),
        ),
        isNull,
      );
      expect(
        englishDish(t.id, const UserPreferences(diet: DietPreference.vegan)),
        const {
              'chat-cheese-quesadilla',
              'chat-tuna-sandwich',
              'chat-overnight-oats',
              'chat-spinach-banana-smoothie',
              'chat-banana-pancakes',
              'chat-chicken-curry',
              'chat-egg-fried-rice',
            }.contains(t.id)
            ? isNull
            : isNotNull,
        reason: t.id,
      );
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('curry and fried rice keep doneness and storage warnings', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask('I want to cook egg-fried rice without meat for dinner');
    expect(last().meal?.shown.single, 'chat-egg-fried-rice');
    expect(last().text, contains('freshly cooked rice'));
    expect(last().meal?.filters.excluded, contains('chicken'));
    await ask('What if the cooked rice was on the counter overnight?');
    expect(last().meal, isNull);
    expect(last().text, contains('throw it away'));
    chat.reset();
    await ask('Can we make a chicken curry without cream for dinner?');
    expect(last().meal?.filters.excluded, contains('cream'));
    expect(last().meal?.shown.single, 'chat-chicken-curry');
    await ask('Can we make a chicken curry without dairy for lunch?');
    expect(last().meal?.shown.single, 'chat-chicken-curry');
    expect(last().text, contains('Do not wash raw chicken'));
    await ask('Can I rely on clear juices?');
    expect(last().doneness, isTrue);
    expect(last().text, contains('thermometer'));
    for (final q in [
      'Egg fried rice without soy for dinner',
      'I want chicken curry without chicken for lunch',
      'Chicken curry with canned chicken breast',
      'Give me an egg fried rice recipe using leftover rice',
    ]) {
      chat.reset();
      await ask(q);
      expect(last().meal, isNull, reason: q);
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('breakfast methods preserve cooking and product constraints', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask('Recipe for overnight oats');
    expect(last().text, contains('refrigerate immediately'));
    await ask('Does this require cooking?');
    expect(last().text, startsWith('No cooking needed'));
    expect(last().text, contains('rolled oats'));
    await ask('Recipe for spinach and banana smoothie');
    expect(last().text, contains('cold pasteurized milk'));
    await ask('What goes into that smoothie?');
    expect(last().text, contains('spinach, bananas, milk'));
    await ask('Recipe for banana pancakes');
    expect(last().text, contains('Do not taste raw batter'));
    await ask('Does this require cooking?');
    expect(last().text, startsWith('Yes'));
    expect(last().text, contains('thermometer'));
    for (final q in [
      'I want banana pancakes without eggs',
      'A no cook banana pancakes recipe',
      'Vegan spinach and banana smoothie recipe',
      'I want overnight oats with steel cut oats',
      'I need overnight oats without milk',
      'Recipe for overnight oats without refrigeration',
    ]) {
      chat.reset();
      await ask(q);
      expect(last().meal, isNull, reason: q);
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('named grains matter for recipes and live stock questions', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    final kitchen = container.read(inventoryProvider.notifier);
    for (final name in [
      'Rice',
      'Basmati rice',
      'Penne',
      'Pasta',
      'Vegetable stock',
    ]) {
      kitchen.addItem(
        InventoryItem(
          id: name,
          name: name,
          quantity: 200,
          unit: 'g',
          category: FoodCategory.produce,
          storageLocation: StorageLocation.pantry,
          purchaseDate: DateTime.now(),
          imageUrl: 'local',
        ),
      );
    }
    await ask('Can we make mushroom risotto?');
    expect(last().text, contains('In your kitchen · vegetable broth'));
    expect(last().text, contains('Check before you start · arborio rice'));
    await ask('Do we have enough rice for the risotto?');
    expect(last().text, contains('saved amount for arborio rice'));
    await ask('I want spaghetti aglio e olio for dinner');
    expect(last().meal?.shown.single, 'chat-garlic-spaghetti');
    expect(last().text, contains('Check before you start · spaghetti'));
    await ask('Show me the spaghetti steps');
    expect(last().text, contains('reserved water'));
    for (final q in [
      'Mushroom risotto with basmati rice',
      'Garlic spaghetti with penne',
      'Garlic spaghetti without pasta',
      'Mushroom risotto without rice',
    ]) {
      chat.reset();
      await ask(q);
      expect(last().meal, isNull, reason: q);
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('packaged lunch ingredients stay distinct through follow-ups', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    for (final q in [
      'I need a fresh tuna sandwich recipe',
      'Tuna sandwich recipe without fish',
      'I want vegetarian tuna sandwiches',
      'A vegan cheese quesadilla recipe',
      'How can we make black bean tacos without beans?',
      'I want black bean tacos with dried black beans',
    ]) {
      chat.reset();
      await ask(q);
      expect(last().meal, isNull, reason: q);
    }
    await ask('Recipe for a tuna sandwich');
    expect(last().meal?.shown.single, 'chat-tuna-sandwich');
    await ask('What goes into that sandwich?');
    expect(last().text, contains('canned tuna'));
    await ask('Show me the sandwich steps');
    expect(last().text, contains('flake it'));
    await ask('Do we have any bread for the sandwich?');
    expect(last().text, contains('saved amount for bread'));
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test(
    'each named recipe reconciles every ingredient as the kitchen changes',
    () async {
      await setup(online: false);
      final kitchen = container.read(inventoryProvider.notifier);
      for (final dish in conversationRecipes) {
        chat.reset();
        final names = dish.allIngredients;
        final saved = names.indexed.where((e) => e.$1.isEven).map((e) => e.$2);
        final missing = names.where((name) => !saved.contains(name));
        for (final name in saved) {
          kitchen.addItem(
            InventoryItem(
              id: name,
              name: name,
              quantity: 1,
              unit: 'piece',
              category: FoodCategory.produce,
              storageLocation: StorageLocation.fridge,
              purchaseDate: DateTime.now(),
              imageUrl: 'local',
            ),
          );
        }
        await chat.send('Recipe for ${dish.title}', localHelp: 'offline');
        expect(last().meal?.shown.single, dish.id, reason: dish.title);
        expect(hasUnverifiedQuantity(last().text), isFalse);
        final sections = last().text.split('\n\n');
        expect(sections, hasLength(4), reason: dish.title);
        expect(sections[1], 'In your kitchen · ${saved.join(', ')}');
        expect(sections[2], 'Check before you start · ${missing.join(', ')}');
        for (final name in saved) {
          kitchen.removeItem(name);
        }
        await chat.send('What am I missing?', localHelp: 'offline');
        expect(last().text, 'Check before you shop · ${names.join(', ')}');
        await chat.send('Show me the steps', localHelp: 'offline');
        expect(last().text, sections.last);
        expect(last().meal?.shown.single, dish.id);
      }
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'every reviewed dish can be requested by its full title in an empty kitchen',
    () async {
      await setup(online: false);
      for (final dish in kRecipeTemplates) {
        chat.reset();
        await chat.send(
          'How can we prepare the ${dish.title}?',
          localHelp: 'offline',
        );
        expect(last().meal?.shown.single, dish.id, reason: dish.title);
        expect(last().text, contains('Check before you start'));
        expect(last().text, isNot(contains('In your kitchen')));
        expect(last().portion, isNull);
        await chat.send('What am I missing?', localHelp: 'offline');
        expect(last().text, contains(dish.coreIngredients.first));
      }
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'dish aliases preserve the exact request, preferences and safety checks',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('Please show me how to make a vegetable omelet.');
      expect(last().meal?.dishId, 'local-vegetable-omelette');
      await ask('Another one');
      expect(last().meal, isNull);
      await ask('Roast chicken & vegetables recipe');
      expect(last().meal?.dishId, 'local-one-pan-chicken-vegetables');
      await ask('Walk me through the Greek yoghurt breakfast bowl.');
      expect(last().meal?.dishId, 'local-greek-yogurt-breakfast-bowl');
      await ask('How can I cook creamy chicken pasta without cheese?');
      expect(last().meal, isNull);
      await ask('Salmon rice bowl with spoiled fish');
      expect(last().meal, isNull);
      expect(last().text, contains('safe'));
      container
          .read(preferencesProvider.notifier)
          .update((p) => p.copyWith(excludedIngredients: ['salmon']));
      await ask('Recipe for salmon rice bowl');
      expect(last().meal, isNull);
      expect(last().text, contains('preferences'));
      expect(last().text, isNot(contains('chicken')));
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test('a named meal keeps the requested time, diet and ingredients', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask('Give us a chicken avocado rice bowl recipe for dinner tonight.');
    expect(last().meal?.shown.last, 'local-chicken-avocado-rice-bowl');
    await ask("We'd like to prepare creamy chicken pasta this evening.");
    expect(last().meal?.shown.last, 'local-creamy-chicken-pasta');
    await ask('Can you find a quick breakfast with spinach and eggs?');
    expect(last().meal?.shown.last, 'local-vegetable-omelette');
    expect(last().meal?.filters.quick, isTrue);
    await ask('Can I see an avocado egg toast recipe for breakfast tomorrow?');
    expect(last().meal?.shown.last, 'local-avocado-egg-toast');
    expect(last().meal?.filters.breakfast, isTrue);
    for (final q in [
      'Find a quick chicken avocado rice bowl recipe for tonight.',
      'Give us a fast tomato and spinach pasta recipe.',
      'Find a vegetarian salmon rice bowl for dinner.',
      'Give me a chicken avocado rice bowl recipe without avocado.',
      'Could we see a quick breakfast recipe with eggs and bacon?',
    ]) {
      await ask(q);
      expect(last().meal, isNull, reason: q);
      expect(last().text, isNot(contains('thermometer')), reason: q);
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('a request for an idea can describe the dish in other words', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask(
      'Can you share an idea for rice topped with avocado and chicken?',
    );
    expect(last().meal?.shown.last, 'local-chicken-avocado-rice-bowl');
    await ask('Which ingredients go into that bowl?');
    expect(last().text, contains('avocado'));
    await ask(
      'Can you share a recipe for chicken and avocado rice with my friend?',
    );
    expect(last().meal, isNull);
    expect(last().text, contains('didn’t send'));
    await ask('Show me a simple dinner of salmon over rice with mango salsa.');
    expect(last().meal, isNull);
    await ask('I want the chicken pasta with cheese and garlic for breakfast.');
    expect(last().meal, isNull);
    expect(used(), 0);
    expect(requests, isEmpty);
  });

  test('conversational framing keeps the complete dish description', () async {
    await setup(online: false);
    for (final (question, expected) in <(String, String?)>[
      (
        'What do I do to roast chicken thighs and vegetables in the same pan?',
        'local-one-pan-chicken-vegetables',
      ),
      (
        'Do you know how to make a bowl of rice with salmon?',
        'local-salmon-rice-bowl',
      ),
      (
        'How can I go about making avocado toast with an egg?',
        'local-avocado-egg-toast',
      ),
      (
        'I want to blend up spinach and banana into a smoothie.',
        'chat-spinach-banana-smoothie',
      ),
      (
        'We could really go for tomato soup. How do we make it?',
        'chat-tomato-soup',
      ),
      ('Do you know how to blend up chicken curry?', null),
      (
        'What do I do to roast chicken thighs with broccoli in the same pan?',
        null,
      ),
      ('How do I go about making vegan toast with eggs?', null),
      ('I want to blend up a green smoothie with kale and banana.', null),
      ('I could go for tomato soup with beef. How do I make it?', null),
    ]) {
      chat.reset();
      await chat.send(question, localHelp: 'offline');
      expect(last().meal?.shown.single, expected, reason: question);
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('two ingredients cannot form a different compound product', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    for (final (meal, valid, unsupported) in [
      ('hummus', 'sesame tahini and olive oil', 'sesame oil'),
      ('chicken curry', 'garlic and curry powder', 'garlic powder'),
      ('red lentil soup', 'garlic and salt', 'garlic salt'),
      ('mushroom risotto', 'mushrooms and vegetable stock', 'mushroom broth'),
      ('egg fried rice', 'garlic and soy sauce', 'garlic sauce'),
      ('tuna sandwich', 'lemon and olive oil', 'lemon oil'),
      ('banana spinach smoothie', 'banana and milk', 'banana milk'),
      ('salmon rice bowl', 'garlic and rice', 'garlic rice'),
      ('black bean tacos', 'tomatoes and tortillas', 'tomato tortillas'),
    ]) {
      chat.reset();
      await ask('Can we make $meal with $valid?');
      expect(last().meal, isNotNull, reason: valid);
      for (final name in [unsupported, unsupported.replaceAll(' ', '-')]) {
        chat.reset();
        await ask('Can we make $meal with $name?');
        expect(last().meal, isNull, reason: name);
      }
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test(
    'named ingredients stay separate from instructions and shopping',
    () async {
      await setup();
      for (final recipe in conversationRecipes) {
        chat.reset();
        await chat.send(
          'Could you list the ingredients in your ${recipe.title} recipe?',
        );
        expect(last().recipeReference?.shown.single, recipe.id);
        expect(last().meal, isNull);
        expect(last().text, 'You’ll need ${recipe.allIngredients.join(', ')}.');
        for (final food in recipe.allIngredients) {
          await chat.send('Does ${recipe.title} use $food?');
          expect(last().recipeReference?.shown.single, recipe.id, reason: food);
          expect(last().text, contains('calls for $food'), reason: recipe.id);
          expect(last().meal, isNull);
          expect(last().shopping, isFalse);
        }
      }
      await chat.send('Does your hummus use any sesame oil?');
      expect(last().text, contains('don’t see it listed'));
      await chat.send('Does it contain sesame?');
      expect(last().text, contains('tahini, which contains sesame'));
      await chat.send('Does chicken curry use chicken thighs?');
      expect(last().text, contains('don’t see it listed'));
      expect(last().text, contains('chicken breast'));
      await chat.send('Is any chicken needed for your chicken curry recipe?');
      expect(last().text, contains('calls for chicken breast'));
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test('a first attempt needs an actual request for help', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    for (final dish in conversationRecipes) {
      chat.reset();
      await ask("I've never made ${dish.title} before. Can you show me how?");
      expect(last().meal?.shown.single, dish.id, reason: dish.id);
      chat.reset();
      await ask('I have never made ${dish.title} before.');
      expect(last().meal, isNull, reason: dish.id);
      await ask(
        'I want a recipe for ${dish.title} but I cannot use ${dish.coreIngredients.first}.',
      );
      expect(last().meal, isNull, reason: dish.id);
      expect(last().text, contains('calls for'), reason: dish.id);
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('missing products are explained without inventing a swap', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    for (final dish in conversationRecipes) {
      final food = dish.coreIngredients.first;
      chat.reset();
      await ask('What if I have no $food for ${dish.title}?');
      expect(last().text, contains('calls for $food.'), reason: dish.id);
      expect(last().text, contains('without'));
      expect(last().meal, isNull);
      expect(last().example, isNull);
      await ask('Recipe for ${dish.title}');
      expect(last().meal?.shown.single, dish.id, reason: dish.id);
      await ask("I don't have $food.");
      expect(last().text, contains('calls for $food.'), reason: dish.id);
      expect(last().meal, isNull);
    }
    for (final (q, specific) in [
      ('Can I make hummus if I have no tahini?', 'sesame tahini'),
      ('Can I prepare a tuna sandwich without tuna?', 'canned tuna'),
      ('What if I have no rice for mushroom risotto?', 'arborio rice'),
      (
        'Can I skip chicken in one-pan chicken and vegetables?',
        'chicken thighs',
      ),
      ('Would overnight oats work without oats?', 'rolled oats'),
    ]) {
      chat.reset();
      await ask(q);
      expect(last().text, contains('calls for $specific.'), reason: q);
      expect(last().meal, isNull);
    }
    for (final q in [
      'Can I leave out rice milk from mushroom risotto?',
      'Can I skip the tahini in hummus and order some more?',
      'Can I make hummus if I have a severe allergy to sesame?',
      'Can I cook chicken curry with expired chicken?',
      'Can I skip eggs in my own cake?',
    ]) {
      chat.reset();
      await ask(q);
      expect(last().text, isNot(contains('calls for')), reason: q);
      expect(last().meal, isNull);
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('a side is a separate suggestion with its own method', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    for (final main in conversationRecipes) {
      chat.reset();
      await ask('What would go well with ${main.title}?');
      final side = last().recipeReference?.shown.single;
      expect(side, isNotNull, reason: main.id);
      expect(side, isNot(main.id));
      expect(last().meal, isNull);
      expect(last().text, isNot(contains('You’ll need')));
      expect(last().text, isNot(matches(RegExp(r'[0-9]'))));
      final example = last().example!;
      await ask('How do I make it?');
      expect(last().meal?.shown.single, side, reason: main.id);
      expect(
        last().text,
        englishDish(side, const UserPreferences())!.split('\n\n').last,
      );
      chat.reset();
      await ask(example);
      expect(last().meal?.shown.single, side, reason: example);
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('side suggestions keep preferences and skip mixed requests', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    final prefs = container.read(preferencesProvider.notifier);
    await ask('Recipe for vegan tomato soup');
    expect(last().meal?.filters.diet, DietPreference.vegan);
    await ask('What should I serve with it?');
    expect(last().recipeReference?.shown.single, 'chat-chickpea-salad');
    prefs.update((p) => p.copyWith(excludedIngredients: ['chickpeas']));
    await ask('How do I make it?');
    expect(last().text, contains('no longer matches'));
    chat.reset();
    prefs.update((p) => p.copyWith(diet: DietPreference.vegan));
    await ask('What goes nicely with tomato soup?');
    expect(last().recipeReference, isNull);
    expect(last().example, isNull);
    expect(last().text, contains('couldn’t find a side'));
    for (final q in [
      'What should I serve with it?',
      'What would go well with guacamole without garlic?',
      'What would go well with tomato soup and order it for me?',
      'What goes well with chickpea salad and hummus?',
      'What goes with hummus if I have an allergy to sesame?',
    ]) {
      chat.reset();
      await ask(q);
      expect(last().recipeReference, isNull, reason: q);
      expect(last().meal, isNull, reason: q);
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('indirect cooking requests preserve the named dish', () async {
    await setup(online: false);
    for (final dish in conversationRecipes) {
      final name = dish.title;
      for (final q in [
        "I'd love to see how you put $name together.",
        'Let us know the cooking steps for $name at home.',
        'What is your way of making $name for dinner?',
        'We are looking to learn how to prepare $name today.',
      ]) {
        chat.reset();
        await chat.send(q, localHelp: 'offline');
        expect(last().meal?.shown.single, dish.id, reason: q);
      }
    }
    for (final q in [
      'What should I serve with chicken curry?',
      'Let me know the steps to order chicken curry.',
      'How about you teach me to cook chicken curry with shrimp paste?',
      'I want to see how much rice I have to make egg fried rice.',
      'Which method do you use to freeze banana pancakes?',
      'What can I have for dinner using eggs and avocado?',
      'Show me how to make avocado egg toast for dinner without egg.',
    ]) {
      chat.reset();
      await chat.send(q, localHelp: 'offline');
      expect(last().meal, isNull, reason: q);
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('method introductions keep the whole request in scope', () async {
    await setup(online: false);
    for (final dish in conversationRecipes) {
      final name = dish.title;
      for (final prompt in [
        "I'd like to learn to prepare $name in my kitchen today.",
        "Which steps should I take to make $name?",
        "Could you let me know how you make $name at home?",
        "Have you got cooking instructions for $name?",
      ]) {
        chat.reset();
        await chat.send(prompt, localHelp: 'offline');
        expect(last().meal?.shown.single, dish.id, reason: prompt);
      }
      for (final prompt in [
        "Let me know how to order $name today.",
        "Which steps should I take to make $name with mint oil?",
        "I'd like to learn to prepare $name and order more groceries.",
        "Do I have the ingredients to prepare $name in my kitchen?",
      ]) {
        chat.reset();
        await chat.send(prompt, localHelp: 'offline');
        expect(last().meal, isNull, reason: prompt);
      }
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('learning requests keep products, methods and extra tasks', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    for (final dish in conversationRecipes) {
      chat.reset();
      await ask("I'm hoping to learn how to make ${dish.title} at home.");
      expect(last().meal?.shown.single, dish.id, reason: dish.title);
      chat.reset();
      await ask(
        "I'm hoping to learn how to make ${dish.title} with truffle oil.",
      );
      expect(last().meal, isNull, reason: dish.title);
    }
    await ask(
      "I've got canned black beans and tortillas. How do I turn them into tacos?",
    );
    expect(last().meal?.shown.single, 'chat-black-bean-tacos');
    for (final q in [
      "I've got black bean sauce and tortillas. How do I turn them into tacos?",
      "Can we use banana flavoring when we make banana pancakes today?",
      "How would you go about putting together overnight oats with steel-cut oats?",
      "What steps would you take to make chicken curry and order the ingredients?",
      "Do you know a recipe for mushroom risotto without rice?",
    ]) {
      chat.reset();
      await ask(q);
      expect(last().meal, isNull, reason: q);
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('share a recipe here keeps recipients and channels separate', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask('Could you share your mushroom risotto recipe with me?');
    expect(last().meal?.shown.single, 'chat-mushroom-risotto');
    await ask('Share the ingredients for that risotto with us');
    expect(last().text, contains('arborio rice'));
    await ask('Do you mind sharing the steps for that recipe?');
    expect(last().text, contains('until tender'));
    await ask('Share a recipe for overnight oats with steel-cut oats');
    expect(last().meal, isNull);
    expect(last().text, contains('recipe by name'));
    expect(last().example, isNotNull);
    for (final q in [
      'Share that recipe with Lee',
      'Would you mind sharing the recipe with the team?',
      'Please share the mushroom risotto recipe via email',
      'Share a hummus recipe with my family',
      'Share the ingredients for that risotto in a message',
      'Share my kitchen list with me',
    ]) {
      await ask(q);
      expect(last().text, contains('didn’t send'), reason: q);
      expect(last().meal, isNull);
      expect(last().example, isNull);
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('reopen a named recipe and use it for the next question', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask("I'd like to see the salmon rice bowl recipe right now.");
    expect(last().meal?.shown.last, 'local-salmon-rice-bowl');
    await ask('Can you read the ingredients for that bowl?');
    expect(last().text, contains('salmon'));
    await ask('What goes into that rice bowl?');
    expect(last().text, contains('spinach'));
    await ask('Can you get me a recipe for creamy chicken pasta?');
    expect(last().meal?.shown.last, 'local-creamy-chicken-pasta');
    await ask('What goes in that rice bowl again?');
    expect(last().text, contains('Which dish'));
    await ask('Can we see a salmon and rice bowl recipe now?');
    expect(last().meal?.shown.last, 'local-salmon-rice-bowl');
    await ask('Can you open the vegetable omelet recipe for me once more?');
    expect(last().meal?.shown.last, 'local-vegetable-omelette');
    await ask(
      "I'd like to see the salmon rice bowl recipe without rice right now.",
    );
    expect(last().meal, isNull);
    await ask('Can you show me the vegetable omelette recipe again?');
    expect(last().meal?.shown.last, 'local-vegetable-omelette');
    await ask('Which ingredients go into that omelette?');
    expect(last().text, contains('spinach'));
    await ask('How many eggs are in our fridge for that dish?');
    expect(last().text, contains('saved amount for eggs'));
    await ask('Do we need any ginger for this?');
    expect(last().text, contains('don’t see it listed'));
    await ask(
      'Which of the omelette ingredients are already on our grocery list?',
    );
    expect(last().text, contains('open shopping list'));
    await ask('Are there any eggs in our refrigerator for this omelet?');
    expect(last().text, contains('saved amount for eggs'));
    await ask('Which of the pasta ingredients are on our shopping list?');
    expect(last().text, contains('Which dish'));
    await ask('How many eggs have I got for it?');
    expect(last().text, contains('saved amount for eggs'));
    await ask('Which of these ingredients are on my grocery list?');
    expect(last().text, contains('open shopping list'));
    await ask('Actually, show me the salmon rice bowl once more.');
    expect(last().meal?.shown.last, 'local-salmon-rice-bowl');
    await ask('Could you repeat the instructions for the salmon?');
    expect(last().text, contains('thermometer'));
    await ask('How much rice have we got in the cupboard for it?');
    expect(last().text, contains('rice in Pantry'));
    await ask('Reopen the avocado egg toast recipe one more time.');
    expect(last().meal?.shown.last, 'local-avocado-egg-toast');
    await ask('Reopen the Greek yogurt breakfast bowl instead.');
    expect(last().meal?.shown.last, 'local-greek-yogurt-breakfast-bowl');
    for (final q in [
      'Open a vegan vegetable omelette recipe again.',
      'Show me the salmon rice bowl without salmon again.',
      'Reopen the creamy chicken pasta with anchovies.',
      'Show me the raspberry pie recipe again.',
    ]) {
      await ask(q);
      expect(last().meal, isNull, reason: q);
    }
    expect(used(), 0);
    expect(requests, isEmpty);
  });

  test(
    'a recipe title keeps ingredient constraints and dish references',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask(
        'Can we see a vegetable omelette recipe with spinach and cheese?',
      );
      expect(last().meal?.shown.last, 'local-vegetable-omelette');
      await ask('Will I need any tomatoes to make this omelet?');
      expect(last().text, 'The recipe calls for tomatoes.');
      await ask('Do I need butter to make that toast?');
      expect(last().text, contains('Which dish'));
      await ask('Do I need honey for that recipe?');
      expect(last().text, contains('don’t see it listed'));
      await ask('Will we have to turn the oven on for this omelette?');
      expect(last().text, isNot(startsWith('Yes')));
      await ask('Show me how to make the Greek yogurt breakfast bowl please.');
      await ask('Do I have to switch the stove on to make this bowl?');
      expect(last().text, startsWith('No cooking needed'));
      await ask('Which fruits go in the breakfast bowl?');
      expect(last().text, contains('bananas, apples'));
      await ask('Vegetable omelette with chocolate');
      expect(last().meal, isNull);
      expect(last().text, contains('requested ingredients'));
      await ask('A vegan vegetable omelette with spinach');
      expect(last().meal, isNull);
      await ask('Vegetable omelette with spinach without eggs');
      expect(last().meal, isNull);
    },
  );

  test(
    'cooking steps only apply to the requested dish or ingredient',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('Salmon rice bowl');
      await ask('Where does the garlic go in this recipe?');
      expect(last().text, contains('spinach'));
      expect(last().text, contains('garlic'));
      for (final question in [
        'Show me the instructions for the chicken in this recipe.',
        'Can you show me the method for the tuna instead?',
        'Where does the duck go in this recipe?',
        'How can I prepare the toast again?',
      ]) {
        await ask(question);
        expect(last().text, contains('Which dish'), reason: question);
        expect(last().text, isNot(contains('salmon')));
      }
      await ask('Can you give us the directions for creamy chicken pasta?');
      expect(last().meal?.shown.last, 'local-creamy-chicken-pasta');
      await ask('Tell me how to put this pasta together.');
      expect(last().text, contains('thermometer'));
      await ask('Show me the steps for the Greek yogurt breakfast bowl.');
      expect(last().meal?.shown.last, 'local-greek-yogurt-breakfast-bowl');
      await ask('Would you walk me through that breakfast bowl again?');
      expect(last().text, contains('apple'));
      expect(last().text, isNot(contains('chicken')));
    },
  );

  test(
    'no-cook requests and recipe questions retain the selected food',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask(
        "Give me a breakfast I don't need to cook, with Greek yogurt and bananas.",
      );
      expect(last().meal?.shown.last, 'local-greek-yogurt-breakfast-bowl');
      expect(last().meal?.filters.noCook, isTrue);
      await ask('Does the breakfast bowl include any apples?');
      expect(last().text, contains('calls for apples'));
      await ask('Can you show me that ingredient list once more?');
      expect(last().text, contains('bananas'));
      await ask("I need a meal I don't have to cook, with chicken.");
      expect(last().meal, isNull);
      await ask('Salmon Rice Bowl');
      await ask('Will we have to shop for anything for this bowl?');
      expect(last().text, contains('salmon'));
      await ask('Does that pasta use cheese?');
      expect(last().text, contains('Which dish'));
      await ask('How do we cook the chicken in this recipe?');
      expect(last().text, contains('Which dish'));
      await ask('Can we go through the directions once more?');
      expect(last().text, contains('salmon'));
      expect(requests, isEmpty);
    },
  );

  test(
    'buying one recipe ingredient checks live stock and open needs',
    () async {
      await setup(online: false);
      final kitchen = container.read(inventoryProvider.notifier);
      final list = container.read(shoppingListProvider.notifier);
      list.addSuggestion('Butter', 'Optional');
      list.addNeed('Tomatoes');
      final eggs = DemoData.inventory().first.copyWith(
        normalizedName: 'Eggs',
        quantityKnown: false,
        manualStatus: FreshnessStatus.fresh,
      );
      kitchen.addItem(eggs);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask(
        "We'd like to make a meal with eggs and spinach for breakfast.",
      );
      expect(last().meal?.shown.last, 'local-vegetable-omelette');
      await ask('Do I need to buy some butter to make that omelette?');
      expect(last().text, contains('Check before you shop · butter'));
      await ask('Should I pick up any tomatoes for this dish?');
      expect(last().text, contains('Already on your shopping list · tomatoes'));
      await ask('Will I have to get eggs for it?');
      expect(last().text, contains('In Kitchen · eggs. Check the amount'));
      kitchen.removeItem(eggs.id);
      await ask('Will I have to get eggs for it?');
      expect(last().text, contains('Check before you shop · eggs'));
      await ask('Should I buy butter for the toast?');
      expect(last().text, contains('Which dish'));
      await ask('Can you show us only the instructions for that omelette?');
      expect(last().text, contains('thermometer'));
      expect(container.read(openShoppingItemsProvider).length, 1);
      expect(requests, isEmpty);
    },
  );

  test(
    'plain steps preserve each complete method without quantities',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      for (final recipe in conversationRecipes) {
        chat.reset();
        await ask(
          'Break down the steps for making ${recipe.title} in plain English.',
        );
        final steps = last().text.split('\n\n').last;
        expect(steps, startsWith('• '), reason: recipe.id);
        expect(steps, contains('\n• '), reason: recipe.id);
        expect(hasUnverifiedQuantity(steps), isFalse);
        final original = englishDish(
          recipe.id,
          const UserPreferences(),
        )!.split('\n\n').last;
        final restored = steps
            .replaceAll(RegExp(r' \([^()]+\)'), '')
            .replaceFirst('• ', '')
            .replaceAll('\n• ', ' ');
        expect(restored, original, reason: recipe.id);
        await ask(
          'Can you explain the steps for this recipe in simple terms again?',
        );
        expect(last().text, steps);
        await ask('Show the steps again.');
        expect(last().text, original);
      }
      chat.reset();
      await ask('Put the steps for creamy chicken pasta in simple terms.');
      expect(last().text, contains('al dente (firm when you bite into it)'));
      expect(last().text, contains('Sauté (cook in a hot pan'));
      expect(last().text, contains('food thermometer'));
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test('plain wording keeps the entire preparation request', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    for (final recipe in conversationRecipes) {
      chat.reset();
      await ask(
        'Please break down how to prepare ${recipe.title} in plain English.',
      );
      expect(last().meal?.shown.single, recipe.id, reason: recipe.title);
    }
    for (final q in [
      'Explain in simple terms how to make hummus with hazelnut cream.',
      'Break down the steps for making tomato soup with garlic powder.',
      'Give me a breakdown of the cost of making hummus at home.',
      'Explain how to freeze a tuna sandwich in plain English.',
      'Can you break down how much protein is in chicken curry?',
      'I can explain how to cook egg fried rice in simple terms.',
    ]) {
      chat.reset();
      await ask(q);
      expect(last().meal, isNull, reason: q);
      expect(last().portion, isNull, reason: q);
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('a new method request alone cannot clear an allergy warning', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask('My son has a sesame allergy. Can he try this dip?');
    const lesson =
        'Could you describe your process for making a tuna sandwich for my family?';
    for (final q in [lesson, 'Show me a recipe for hummus at home.']) {
      await ask(q);
      expect(last().caution, KitchenCaution.allergen);
      expect(last().meal, isNull);
    }
    await ask('My throat is closing.');
    expect(last().caution, KitchenCaution.urgent);
    chat.reset();
    await ask('My son has a sesame allergy. Can he try this dip?');
    await ask('New question, $lesson');
    expect(last().meal?.shown.single, 'chat-tuna-sandwich');
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('learner requests preserve the recipe, meal and products', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    for (final (q, id) in [
      (
        "I'm new to cooking and want to understand the way you make vegetable omelette.",
        'local-vegetable-omelette',
      ),
      (
        'Can I see how you would make egg fried rice at home this evening?',
        'chat-egg-fried-rice',
      ),
      (
        'Help me understand how to cook tomato soup at home.',
        'chat-tomato-soup',
      ),
      (
        'I need help making chicken avocado rice bowl for my lunch.',
        'local-chicken-avocado-rice-bowl',
      ),
      (
        'Which steps should a beginner follow to make a cheese quesadilla?',
        'chat-cheese-quesadilla',
      ),
    ]) {
      chat.reset();
      await ask(q);
      expect(last().meal?.shown.single, id);
    }
    for (final q in [
      'Which steps can a beginner follow to make tomato soup with garlic powder?',
      'Help me understand how to store tomato soup at home.',
      'I need help making chicken avocado rice bowl for my lunch without chicken.',
      'What steps should a novice follow to freeze a cheese quesadilla?',
    ]) {
      chat.reset();
      await ask(q);
      expect(last().meal, isNull, reason: q);
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test(
    'a second sentence can request the whole method without losing context',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      for (final recipe in conversationRecipes) {
        chat.reset();
        await ask(
          "We're ready to try making ${recipe.title}. Could you show us how?",
        );
        expect(last().meal?.shown.single, recipe.id, reason: recipe.id);
      }
      chat.reset();
      await ask(
        'Do you know a simple way to put avocado egg toast together with avocado?',
      );
      expect(last().meal?.shown.single, 'local-avocado-egg-toast');
      for (final q in [
        'I want to try making hummus. Could you show me how to store it?',
        "We're ready to make guacamole with avocado oil. Can you show us how?",
        'I want to try making chicken curry without chicken. How do I do it?',
        'Can you walk a novice through freezing tuna sandwich?',
        'I am ready to make tomato soup. No garlic. Can you show me how?',
        'I need clear instructions on how to prepare egg fried rice with old rice left out overnight.',
      ]) {
        chat.reset();
        await ask(q);
        expect(last().meal, isNull, reason: q);
      }
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test('stepwise teaching keeps exclusions and safety checks', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    for (final recipe in conversationRecipes) {
      chat.reset();
      await ask('Take me through making ${recipe.title} one step at a time.');
      expect(last().meal?.shown.single, recipe.id, reason: recipe.id);
      chat.reset();
      await ask('What technique would you suggest for making ${recipe.title}?');
      expect(last().meal?.shown.single, recipe.id, reason: recipe.id);
    }
    for (final q in [
      'Show me the process of making hummus without chickpeas.',
      'How would you explain the calories in tomato soup to a new cook?',
      'Can you talk a novice through storing chicken curry?',
      'Take a beginner through chicken curry with one kilogram of chicken breast.',
      'How could I prepare hummus with sesame oil?',
      'Give me easy steps for preparing fried rice with eggs left out overnight.',
    ]) {
      chat.reset();
      await ask(q);
      expect(last().meal, isNull, reason: q);
      expect(last().portion, isNull);
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('a quick explanation can describe a slow recipe', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    for (final dish in conversationRecipes) {
      chat.reset();
      await ask('Give me a quick overview of how to make ${dish.title}.');
      expect(last().meal?.shown.single, dish.id, reason: dish.id);
      expect(last().meal?.filters.quick, isFalse);
      chat.reset();
      await ask('How can a beginner prepare ${dish.title}?');
      expect(last().meal?.shown.single, dish.id, reason: dish.id);
    }
    for (final q in [
      'I need a little help making hummus with sesame oil.',
      'How should a novice go about cooking a tuna sandwich with fresh tuna?',
      'Give me a brief overview of how to make chicken curry without chicken.',
      'Give me a quick overview of how to store chicken curry.',
      'I could use some help making a shopping list for guacamole.',
    ]) {
      chat.reset();
      await ask(q);
      expect(last().meal, isNull, reason: q);
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('a quick dish keeps its time and ingredient requirements', () async {
    await setup(online: false);
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask('I need a quick meal with eggs and no avocado.');
    expect(last().meal?.shown.last, 'local-vegetable-omelette');
    expect(last().meal?.filters.quick, isTrue);
    await ask('Another idea');
    expect(last().meal, isNull);
    await ask('A quick meal with pasta.');
    expect(last().meal, isNull);
    await ask('Suggest a meatless recipe with pasta without spinach.');
    expect(last().meal?.shown.single, 'chat-garlic-spaghetti');
    await ask(
      'Suggest a meatless recipe with pasta without spinach or garlic.',
    );
    expect(last().meal, isNull);
    await ask('I have chicken. What should I cook with it and rice?');
    expect(last().meal?.shown.last, 'local-chicken-avocado-rice-bowl');
    await ask('Which ingredients are on hand?');
    expect(last().text, contains('none'));
    await ask('What do I do with the salmon?');
    expect(last().text, contains('Which dish'));
    await ask('Does this require cooking?');
    expect(last().text, startsWith('Yes'));
    await ask('A quick breakfast with yogurt.');
    await ask('Does the recipe need cooking?');
    expect(last().text, startsWith('No cooking needed'));
    await ask('Repeat the cooking instructions for that.');
    expect(last().text, contains('yogurt'));
    expect(used(), 0);
  });

  test(
    'dish type, preparation and exclusions narrow every meal result',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('Can you recommend a no-cook breakfast featuring fruit?');
      expect(last().meal?.shown.last, 'local-greek-yogurt-breakfast-bowl');
      expect(last().meal?.filters.noCook, isTrue);
      for (final id in [
        'chat-overnight-oats',
        'chat-spinach-banana-smoothie',
      ]) {
        await ask('Another one');
        expect(last().meal?.shown.last, id);
        expect(last().meal?.filters.noCook, isTrue);
      }
      await ask('Another one');
      expect(last().meal, isNull);
      await ask("We'd love an omelet with greens. Any ideas?");
      expect(last().meal?.shown.last, 'local-vegetable-omelette');
      await ask('Got a fish recipe featuring spinach and rice?');
      expect(last().meal?.shown.last, 'local-salmon-rice-bowl');
      await ask('A recipe with chicken and rice, hold the milk.');
      expect(last().meal?.filters.excluded, contains('milk'));
      for (final q in [
        'Got a fish recipe featuring spinach and rice, hold the salmon?',
        'A no cook recipe with chicken and rice',
        'No-cook breakfast with eggs',
        'Any breakfast bowls with apples and a mystery ingredient?',
        'Suggest an omelette with greens, hold the eggs',
        'A vegan omelet made with cheese',
        'Quick vegetarian dinner featuring chicken',
        'What’s a good way to use up chicken and pasta, hold the mystery sauce?',
        'Any breakfast bowls with eggs and avocado?',
      ]) {
        await ask(q);
        expect(last().meal, isNull, reason: q);
      }
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'a missing seasoning offers an editable title without selecting it',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('Suggest a recipe with salmon, rice and dill.');
      expect(last().text, contains('doesn’t use dill'));
      expect(last().text, isNot(contains('thermometer')));
      expect(last().meal, isNull);
      expect(last().example, 'Salmon Rice Bowl');
      await ask(last().example!);
      expect(last().meal?.shown.last, 'local-salmon-rice-bowl');
      expect(last().example, isNull);
      expect(last().text, isNot(contains('dill')));
      for (final extra in ['parsley', 'a little oregano', 'a pinch of thyme']) {
        await ask('Suggest a recipe with pasta, tomatoes and $extra.');
        expect(last().example, 'Tomato & Spinach Pasta');
        expect(last().meal, isNull);
      }
      await ask('How do I cook it?');
      expect(last().meal, isNull);
      expect(last().text, isNot(contains('Toss with the pasta')));
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'an alternative cannot ignore a main ingredient or an exclusion',
    () async {
      await setup(online: false);
      for (final question in [
        'A recipe with salmon, rice and shrimp',
        'A recipe with salmon, rice, dill and parsley',
        'A recipe with salmon, fish and dill',
        'A recipe with salmon, garlic and dill',
        'A recipe with salmon, rice and dill without garlic',
        'A vegetarian recipe with salmon, rice and dill',
        'A quick recipe with salmon, rice and dill',
      ]) {
        await chat.send(question, localHelp: 'offline');
        expect(last().example, isNull, reason: question);
        expect(last().meal, isNull, reason: question);
      }
      container
          .read(preferencesProvider.notifier)
          .update((p) => p.copyWith(excludedIngredients: ['salmon']));
      await chat.send(
        'A recipe with salmon, rice and dill',
        localHelp: 'offline',
      );
      expect(last().example, isNull);
      expect(last().meal, isNull);
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'conversational meal requests keep named ingredients and cooking limits',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask(
        "I'm after a recipe with yogurt and fruit that does not require cooking.",
      );
      expect(last().meal?.shown.last, 'local-greek-yogurt-breakfast-bowl');
      expect(last().meal?.filters.noCook, isTrue);
      await ask('Suggest something for breakfast with avocado on toast.');
      expect(last().meal?.shown.last, 'local-avocado-egg-toast');
      expect(last().meal?.filters.breakfast, isTrue);
      await ask('We feel like creamy pasta with chicken.');
      expect(last().meal?.shown.last, 'local-creamy-chicken-pasta');
      for (final q in [
        'I feel like chicken with pasta and actual cream.',
        'A salmon dish with rice and a bit of soy sauce.',
        'I want a tomato pasta dish with chicken.',
        'An omelet with spinach that does not need cooking.',
        'We feel like creamy pasta with chicken but no cheese.',
      ]) {
        await ask(q);
        expect(last().meal, isNull, reason: q);
      }
      expect(used(), 0);
      expect(requests, isEmpty);
    },
  );

  test(
    'recipe details preserve the dish and distinguish groups from products',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      const listQuestion = 'Have we put any of those ingredients on our list?';
      await ask(listQuestion);
      expect(last().text, contains('Which ingredients'));
      await ask('A recipe with eggs and cheese');
      final dish = last().meal!.shown.last;
      await ask('What other ingredients does that dish need?');
      expect(last().text, contains('spinach'));
      await ask('Is there an egg in that?');
      expect(last().text, contains('calls for eggs'));
      await ask('Can we see how to prepare this omelet?');
      expect(last().text, contains('thermometer'));
      await ask('Show me how to cook the salmon.');
      expect(last().text, contains('Which dish'));
      expect(last().meal?.shown.last, dish);
      final list = container.read(shoppingListProvider.notifier);
      list.addSuggestion('Butter', 'Try it');
      list.addNeed('Spinach');
      await ask(listQuestion);
      expect(last().text, 'Already on your shopping list · spinach');
      await ask('What do we have left to get for this dish?');
      expect(last().text, contains('butter'));
      expect(last().text, contains('Already on your shopping list · spinach'));
      await ask('Greek yogurt breakfast bowl');
      await ask('Which fruits are in that bowl?');
      expect(last().text, contains('apples'));
      expect(last().text, contains('bananas'));
      expect(last().text, isNot(contains('yogurt')));
      await ask('Show us what to do with those ingredients.');
      expect(last().text, contains('yogurt'));
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'meal questions keep exclusions and the identity of a named breakfast',
    () async {
      await setup(online: false);
      Future<void> ask(String prompt) =>
          chat.send(prompt, localHelp: 'offline');
      await ask('Make me something for breakfast with yogurt and no cooking.');
      expect(last().meal?.shown.last, 'local-greek-yogurt-breakfast-bowl');
      await ask('Does that breakfast need any cooking?');
      expect(last().text, startsWith('No cooking'));
      await ask('Does this pasta need any cooking?');
      expect(last().text, contains('Which dish'));
      await ask('I want a dish with salmon and rice and no cooking.');
      expect(last().meal, isNull);
      await ask('Salmon rice bowl');
      await ask('Show us how to cook the fish again.');
      expect(last().text, contains('thermometer'));
      await ask('Can I see how to prepare this tuna?');
      expect(last().text, contains('Which dish'));
      await ask(
        "I'd like an idea for dinner using chicken thighs and carrots.",
      );
      expect(last().meal?.shown.last, 'local-one-pan-chicken-vegetables');
      await ask('Can I get the steps for the dish again?');
      expect(last().text, contains('thermometer'));
      await ask('Is the rice in my pantry enough for this dish?');
      expect(last().text, contains('don’t see that ingredient'));
      await ask('An idea for dinner featuring chicken but no carrots');
      expect(
        last().meal?.shown.last,
        isNot('local-one-pan-chicken-vegetables'),
      );
      await ask(
        'Make me something for breakfast using eggs, toast and avocado.',
      );
      expect(last().meal?.shown.last, 'local-avocado-egg-toast');
      await ask('What else should we get for this?');
      expect(last().text, contains('bread'));
      await ask('Show us how to prepare this toast again.');
      expect(last().text, contains('avocado'));
      await ask(
        'Make me something for breakfast with eggs and bread without avocado',
      );
      expect(last().meal, isNull);
      expect(requests, isEmpty);
    },
  );

  test(
    'meal openings preserve all constraints and distinguish breakfast from dinner',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('Any breakfast ideas that use eggs and avocado?');
      expect(last().meal?.shown.last, 'local-avocado-egg-toast');
      expect(last().meal?.filters.breakfast, isTrue);
      await ask('What’s for dinner using eggs and avocado?');
      expect(last().meal, isNull);
      await ask(
        'Is there a quick vegetarian dish I can make with cheese and eggs?',
      );
      expect(last().meal?.shown.last, 'local-vegetable-omelette');
      expect(last().meal?.filters.quick, isTrue);
      expect(last().meal?.filters.diet, DietPreference.vegetarian);
      await ask('What’s an easy meal that includes pasta, no dairy?');
      expect(last().meal?.shown.last, 'local-tomato-spinach-pasta');
      await ask('A dish that uses pasta with no tomatoes or cheese');
      expect(last().meal?.shown.single, 'chat-garlic-spaghetti');
      for (final question in [
        'A dish that uses pasta with no tomatoes or cheese or garlic',
        'Any dinner I can make with salmon and rice without lime?',
        'Any recipe that contains chicken and chocolate?',
        'A breakfast idea with eggs and a mystery ingredient',
        'A dinner recipe which calls for rice but no unrecognizedfood',
      ]) {
        await ask(question);
        expect(last().meal, isNull, reason: question);
      }
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'requested exclusions narrow the current meal search and its alternatives',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      for (final q in [
        'Can you recommend a pasta recipe without milk or cheese?',
        'We’d like a pasta recipe without butter or chicken.',
        'A vegetarian dinner with pasta',
        'I need a recipe with pasta but no chicken',
        'Suggest a recipe with pasta, no dairy',
      ]) {
        await ask(q);
        expect(
          last().meal?.shown.last,
          'local-tomato-spinach-pasta',
          reason: q,
        );
        await ask('Another one');
        expect(last().meal?.shown.last, 'chat-garlic-spaghetti', reason: q);
        await ask('Another one');
        expect(last().meal, isNull, reason: q);
      }
      await ask('Make a vegan dish with tomatoes');
      expect(last().meal?.shown.single, 'local-tomato-spinach-pasta');
      await ask('Another one');
      expect(
        last().meal?.shown.last,
        anyOf('chat-tomato-soup', 'chat-chickpea-salad'),
      );
      expect(last().meal?.filters.diet, DietPreference.vegan);
      await ask('How do I use up Greek yogurt and bananas for breakfast?');
      expect(last().meal?.shown.last, 'local-greek-yogurt-breakfast-bowl');
      await ask('A meal with rice without fish');
      expect(last().meal?.shown.last, 'local-chicken-avocado-rice-bowl');
      await ask('Breakfast ideas without eggs or bananas');
      expect(last().meal?.shown.last, 'chat-overnight-oats');
      await ask('A recipe with spinach without any cheese or garlic');
      expect(last().meal?.shown.last, 'chat-spinach-banana-smoothie');
      for (final q in [
        'A vegan meal with chicken',
        'A vegetarian recipe with salmon',
        'A pasta recipe without garlic or unknownstuff',
        'What can I cook with salmon but no rice?',
        'Recipe for vegetable omelette with no eggs',
        'Breakfast ideas without eggs or bananas or oats',
        'A recipe with spinach without any cheese or garlic or bananas',
      ]) {
        await ask(q);
        expect(last().meal, isNull, reason: q);
      }
      expect(container.read(preferencesProvider).excludedIngredients, isEmpty);
      expect(container.read(preferencesProvider).diet, DietPreference.none);
      container
          .read(preferencesProvider.notifier)
          .update((p) => p.copyWith(diet: DietPreference.vegan));
      await ask('A pescatarian meal with salmon');
      expect(last().meal, isNull);
      expect(container.read(preferencesProvider).diet, DietPreference.vegan);
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'questions about a listed item only read open shopping entries',
    () async {
      await setup(online: false);
      final shopping = container.read(shoppingListProvider.notifier);
      shopping.addNeed('Tomatoes', quantity: 4, unit: 'piece');
      final before = container.read(openShoppingItemsProvider);
      for (final question in [
        'Are the tomatoes on my shopping list?',
        'Have I put our tomatoes on the list?',
        'Does our grocery list include the tomatoes?',
        'Do we still need to buy the tomatoes?',
      ]) {
        await chat.send(question, localHelp: 'offline');
        expect(last().text, contains('Tomatoes · 4 pieces'), reason: question);
      }
      await chat.send('Did I put the butter on my list?', localHelp: 'offline');
      expect(last().text, contains('don’t see'));
      expect(container.read(openShoppingItemsProvider), same(before));
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'a single saved ingredient can carry from stock into a recipe request',
    () async {
      await setup(online: false);
      final kitchen = container.read(inventoryProvider.notifier);
      final now = DateTime.now();
      void add(String id, {bool expired = false}) => kitchen.addItem(
        InventoryItem(
          id: id,
          name: 'Eggs',
          quantity: 3,
          unit: 'piece',
          category: FoodCategory.dairy,
          storageLocation: StorageLocation.fridge,
          purchaseDate: now.subtract(const Duration(days: 5)),
          packageDate: now.add(Duration(days: expired ? -1 : 5)),
          imageUrl: 'local',
        ),
      );
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      add('box');
      add('carton');
      await ask('Are we all out of eggs in our refrigerator?');
      expect(last().text, contains('Eggs'));
      await ask('Do I have eggs in the fridge?');
      await ask('When do they expire?');
      await ask('What can we make with them and spinach?');
      expect(last().meal?.foods, ['eggs', 'spinach']);
      expect(last().text, contains('Vegetable Omelette'));
      await ask('Are there eggs in my freezer?');
      await ask('What could I cook with those?');
      expect(last().text, contains('Which ingredient'));
      await ask('What’s in the fridge?');
      await ask('What can we make with it?');
      expect(last().meal, isNull);
      await ask('Do I have eggs?');
      kitchen.removeItem('box');
      kitchen.removeItem('carton');
      await ask('Any dinner ideas using these?');
      expect(last().meal, isNull);
      expect(last().text, contains('Which ingredient'));
      add('old', expired: true);
      await ask('Have we got eggs?');
      await ask('What can I cook with them?');
      expect(last().meal, isNull);
      add('new');
      await ask('Do we have eggs?');
      await ask('What can I cook with them?');
      expect(last().meal, isNull);
      kitchen.removeItem('old');
      await ask('Do we have eggs?');
      await ask('What’s on my shopping list?');
      await ask('What can I cook with them?');
      expect(last().meal, isNull);
      expect(last().text, contains('Which ingredient'));
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'using food before it spoils keeps the ingredient and rechecks its date',
    () async {
      await setup(online: false);
      final kitchen = container.read(inventoryProvider.notifier);
      final now = DateTime.now();
      final eggs = InventoryItem(
        id: 'eggs',
        name: 'Eggs',
        quantity: 6,
        unit: 'piece',
        category: FoodCategory.dairy,
        storageLocation: StorageLocation.fridge,
        purchaseDate: now.subtract(const Duration(days: 5)),
        packageDate: now.add(const Duration(days: 2)),
        imageUrl: 'local',
      );
      kitchen.addItem(eggs);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('How many eggs do I have?');
      await ask('Can we make a vegetable omelette before they go bad?');
      expect(last().meal?.shown.single, 'local-vegetable-omelette');
      expect(last().meal?.useFirst, {'eggs'});
      expect(last().text, contains('storage history'));
      await ask('Which ingredients do we already have for that recipe?');
      expect(last().text, contains('eggs'));
      kitchen.updateItem(
        eggs.copyWith(packageDate: now.subtract(const Duration(days: 2))),
      );
      await ask('Show me the steps again.');
      expect(last().text, contains('past its saved date'));
      expect(last().meal, isNull);
      await ask('How can I use up eggs and avocado before they spoil?');
      expect(last().text, contains('past its saved date'));
      expect(last().meal, isNull);
      kitchen.updateItem(eggs);
      await ask('How can I use up eggs and avocado before they spoil?');
      expect(last().meal?.shown.single, 'local-avocado-egg-toast');
      await ask('Actually, the eggs smell rotten.');
      expect(last().text, contains('Don’t taste'));
      expect(last().meal, isNull);
      for (final q in [
        'Can we make vegetable omelette before the salmon goes bad?',
        'Can we make a vegan omelette before the eggs expire?',
        'Can we make avocado egg toast before they go off?',
        'Can we make avocado egg toast before the eggs go bad without bread?',
      ]) {
        chat.reset();
        await ask(q);
        expect(last().meal, isNull, reason: q);
      }
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'meal phrasing keeps the full request and does not assume package amounts',
    () async {
      await setup(online: false);
      for (final prompt in [
        'What can I cook with a bag of spinach and some eggs?',
        'Got spinach and eggs. Any dinner ideas?',
        'Can you recommend a dish with eggs & spinach?',
        'I need a recipe using eggs and spinach.',
        'Help me use up my eggs and spinach.',
        'Any ideas for spinach and eggs tonight?',
        'I have spinach plus eggs. What can I cook with these?',
        'Any suggestions for dinner with spinach and eggs?',
        'Could you recommend something using eggs and spinach?',
      ]) {
        chat.reset();
        await chat.send(prompt, localHelp: 'offline');
        expect(last().text, contains('Vegetable Omelette'), reason: prompt);
        expect(last().meal?.foods, unorderedEquals(['eggs', 'spinach']));
        expect(last().text, contains('Check before you start'));
        expect(last().portion, isNull);
      }
      for (final prompt in [
        'What can I cook with a bag of spinach and eggs without cheese?',
        'Help me use up some eggs and anchovies.',
        'I have eggs plus anchovies. What should we make with that?',
        'Got eggs and spoiled spinach. Any meal ideas?',
        'I need a recipe with yogurt and bananas for dinner.',
      ]) {
        chat.reset();
        await chat.send(prompt, localHelp: 'offline');
        expect(last().meal, isNull, reason: prompt);
      }
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'dish references keep the method and shopping checks together',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask(
        'Could we do something with eggs and avocado on toast tonight?',
      );
      expect(last().text, contains('Avocado Egg Toast'));
      await ask('Are there any eggs on my shopping list already for it?');
      expect(last().text, contains('don’t see'));
      container.read(shoppingListProvider.notifier).addNeed('Eggs');
      await ask('Are there any eggs on my shopping list already for it?');
      expect(last().text, contains('Already on your shopping list'));
      await ask('Give me the cooking steps for this toast again.');
      expect(last().text, contains('Fry the eggs'));
      await ask('Can you show me your creamy chicken pasta dish?');
      expect(last().text, contains('Creamy Chicken Pasta'));
      await ask('Does your recipe call for any spinach?');
      expect(last().text, contains('don’t see it listed'));
      await ask('What do I have on hand for that salmon bowl?');
      expect(last().text, contains('Which dish'));
      await ask('I want to cook salmon with spinach and rice for dinner.');
      expect(last().text, contains('Salmon Rice Bowl'));
      await ask('Can you list what goes into this bowl without the method?');
      expect(last().text, contains('salmon, rice, spinach'));
      await ask('How do I know when the fish is cooked through?');
      expect(last().text, contains('thermometer'));
      expect(requests, isEmpty);
    },
  );

  test(
    'recipe follow-ups read the selected dish and only its shopping needs',
    () async {
      await setup(online: false);
      final list = container.read(shoppingListProvider.notifier);
      list.addNeed('Tomatoes');
      list.addNeed('Limes');
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('Tell us how to prepare tomato and spinach pasta');
      await ask('Which of them are already on my shopping list?');
      expect(last().text, 'Already on your shopping list · tomatoes');
      await ask('Does it contain garlic?');
      expect(last().text, 'The recipe calls for garlic.');
      await ask('What is in it?');
      expect(last().text, contains('tomatoes, spinach'));
      await ask('Does the recipe use any milk?');
      expect(last().text, contains('Check the labels'));
      expect(last().text, isNot(contains('safe')));
      await ask('Can you show me the steps again?');
      expect(last().text, startsWith('Cook the pasta.'));
      expect(last().meal?.shown.last, 'local-tomato-spinach-pasta');
      await ask('What other groceries will we need to get for this?');
      expect(last().text, contains('spinach'));
      expect(last().text, isNot(contains('limes')));
      await ask('What’s on my shopping list?');
      expect(last().text, contains('Limes'));
      expect(last().meal, isNull);
      await ask('How do I cook it?');
      expect(last().text, isNot(contains('pasta')));
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'recipe follow-ups keep lists and cooking steps tied to the right dish',
    () async {
      await setup(online: false);
      final list = container.read(shoppingListProvider.notifier);
      list.addNeed('Tomatoes');
      list.addNeed('Salmon');
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('Tomato & Spinach Pasta');
      await ask(
        'Do we already have any of those ingredients on our grocery list?',
      );
      expect(last().text, 'Already on your shopping list · tomatoes');
      await ask('Could we go back to the cooking steps for that pasta?');
      expect(last().text, contains('Toss with the pasta'));
      await ask('Do I need to cook anything for that toast?');
      expect(last().text, contains('Which dish'));
      await ask('Greek Yogurt Breakfast Bowl');
      await ask('Is there any cooking involved for this breakfast bowl?');
      expect(last().text, startsWith('No cooking needed'));
      await ask('Does this pasta need cooking?');
      expect(last().text, contains('Which dish'));
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test('a dish limits stock and shopping checks without any edits', () async {
    await setup(online: false);
    final list = container.read(shoppingListProvider.notifier);
    list.addNeed('Pasta');
    list.addNeed('Ginger');
    Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
    await ask('Tomato and spinach pasta');
    await ask('Are any of those ingredients already on our grocery list?');
    expect(last().text, 'Already on your shopping list · pasta');
    await ask('What should we still put on the shopping list for this pasta?');
    expect(last().text, contains('spinach'));
    expect(last().text, isNot(contains('ginger')));
    expect(container.read(openShoppingItemsProvider), hasLength(2));
    for (final q in [
      'Which ingredients for the bowl are on my shopping list?',
      'Show me what I still need to pick up for this omelet.',
      'Which of the ingredients for that toast are already in my kitchen?',
    ]) {
      await ask(q);
      expect(last().text, contains('Which dish'), reason: q);
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test(
    'meal stock shows current separate lots, unknown amounts and the chosen shelf',
    () async {
      await setup(online: false);
      final kitchen = container.read(inventoryProvider.notifier);
      final rice = InventoryItem(
        id: 'a',
        name: 'Rice',
        quantity: 325,
        unit: 'g',
        category: FoodCategory.values.first,
        storageLocation: StorageLocation.pantry,
        purchaseDate: DateTime.now(),
        imageUrl: 'local',
      );
      kitchen.addItem(rice);
      kitchen.addItem(
        InventoryItem(
          id: 'b',
          name: 'Rice',
          quantity: 1,
          unit: 'bag',
          quantityKnown: false,
          category: FoodCategory.values.first,
          storageLocation: StorageLocation.fridge,
          purchaseDate: DateTime.now(),
          imageUrl: 'local',
        ),
      );
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('Salmon rice bowl');
      await ask(
        'Is the amount of rice we have in the pantry enough for this bowl?',
      );
      expect(last().text, contains('Rice · 325 g · Pantry'));
      expect(last().text, contains('can’t confirm'));
      expect(last().text, isNot(contains('Amount unknown')));
      await ask(
        'Which of these ingredients have we got in the kitchen already?',
      );
      expect(last().text, contains('In your kitchen · rice'));
      await ask(
        'How much of that rice have we got in the pantry for this bowl?',
      );
      expect(last().text, contains('Rice · 325 g · Pantry'));
      expect(last().text, isNot(contains('Amount unknown')));
      await ask('How much of each ingredient do I have?');
      expect(last().text, contains('Rice · 325 g · Pantry'));
      expect(last().text, contains('Rice · Amount unknown · Fridge'));
      expect(last().text, isNot(contains('1 bag')));
      await ask('How much of the rice have we got at home for this?');
      expect(last().text, contains('Rice · 325 g · Pantry'));
      expect(last().text, contains('Rice · Amount unknown · Fridge'));
      expect(last().text, contains('can’t confirm'));
      await ask('How much rice do we have in the fridge for it?');
      expect(last().text, isNot(contains('325 g')));
      expect(last().text, contains('Amount unknown'));
      await ask('How much rice do we have for this toast?');
      expect(last().text, contains('Which dish'));
      await ask('Which ingredients are missing from my fridge?');
      expect(last().text, contains('salmon'));
      expect(last().text, isNot(contains('rice')));
      kitchen.updateItem(rice.copyWith(manualStatus: FreshnessStatus.expired));
      await ask('How much of that stuff do I have in the pantry?');
      expect(last().text, contains('none'));
      kitchen.removeItem('b');
      await ask('Show me the saved quantities for this recipe');
      expect(last().text, contains('none'));
      await ask('Show me the steps');
      expect(last().text, contains('salmon'));
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'a visual check follows cooked proteins only and respects topic changes',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      const looks = 'Is it okay if I go by how it looks instead?';
      await ask('Salmon rice bowl');
      await ask('How should I prepare the chicken for it?');
      expect(last().text, contains('Which dish'));
      await ask('Could you tell me how to cook the salmon for this dish?');
      expect(last().text, contains('thermometer'));
      expect(last().meal?.shown.last, 'local-salmon-rice-bowl');
      await ask(looks);
      expect(last().doneness, isTrue);
      expect(last().text, contains('thermometer'));
      expect(last().meal, isNull);
      chat.reset();
      await ask('Greek yogurt breakfast bowl');
      await ask(looks);
      expect(last().doneness, isFalse);
      await ask('Creamy chicken pasta');
      await ask('New question, can I choose an avocado by how it looks?');
      expect(last().doneness, isFalse);
      await ask('Could I prepare an omelet using spinach and cheese?');
      expect(last().meal?.shown.last, 'local-vegetable-omelette');
      await ask('Could we make a pasta with duck and chocolate?');
      expect(last().meal, isNull);
      await ask('I want something for dinner featuring chicken and rice.');
      expect(last().meal?.shown.last, 'local-chicken-avocado-rice-bowl');
      await ask('Can I rely on clear juices?');
      expect(last().doneness, isTrue);
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'meal follow-ups separate other ingredients from items missing in stock',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('We need something vegetarian with tomatoes and pasta.');
      expect(last().meal?.shown.last, 'local-tomato-spinach-pasta');
      expect(last().meal?.filters.diet, DietPreference.vegetarian);
      await ask('What are the other ingredients?');
      expect(last().text, contains('you’ll need spinach'));
      expect(last().text.split('you’ll need').last, isNot(contains('pasta')));
      await ask('What do we still need for the dish?');
      expect(last().text, contains('pasta'));
      await ask('What about a vegetarian recipe with cheese and spinach?');
      expect(last().meal?.shown.last, 'local-vegetable-omelette');
      await ask('Could I see which ingredients I already have?');
      expect(last().text, contains('none'));
      await ask('Is there any cooking involved?');
      expect(last().text, startsWith('Yes'));
      expect(last().stock, isNull);
      await ask('How about a breakfast with Greek yogurt?');
      await ask('Is cooking required?');
      expect(last().text, startsWith('No cooking'));
      await ask('We want something meatless with chicken and rice.');
      expect(last().meal, isNull);
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'sections refer to the current meal and recheck the open list',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('Tomato and spinach pasta');
      await ask('Is butter one of the ingredients?');
      expect(last().text, contains('don’t see it listed'));
      await ask('What should we get to make it?');
      expect(last().text, contains('spinach'));
      container.read(shoppingListProvider.notifier).addNeed('Spinach');
      await ask('Which of the ingredients are already on my list?');
      expect(last().text, 'Already on your shopping list · spinach');
      await ask('Could I see the steps for that pasta again?');
      expect(last().text, contains('wilted'));
      await ask('List everything I need for the bowl.');
      expect(last().text, contains('Which dish'));
      await ask('I’d like an avocado egg toast recipe.');
      expect(last().meal?.shown.last, 'local-avocado-egg-toast');
      await ask('Could we get the cooking instructions for this toast?');
      expect(last().text, contains('bread'));
      await ask('Greek yogurt breakfast bowl');
      await ask('Must I cook any of it?');
      expect(last().text, startsWith('No cooking'));
      await ask('Show me the ingredients for the bowl.');
      expect(last().text, contains('apples'));
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'recipe steps respect changes to exclusions and avoid unverified quantities',
    () async {
      await setup(online: false);
      for (final dish in kRecipeTemplates) {
        await chat.send(dish.title, localHelp: 'offline');
        await chat.send('How do we make it?', localHelp: 'offline');
        expect(last().meal?.shown.last, dish.id);
        expect(last().text, isNot(contains(RegExp(r'\d'))));
        expect(last().text, isNot(contains('cup of')));
      }
      container
          .read(preferencesProvider.notifier)
          .update((p) => p.copyWith(excludedIngredients: ['salmon']));
      await chat.send('Repeat the instructions', localHelp: 'offline');
      expect(last().text, contains('no longer matches'));
      expect(last().text, isNot(contains('sear')));
    },
  );

  test(
    'a swap can offer a different complete recipe with its own method',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      for (final prompt in [
        'Swap salmon for chicken',
        'Can we replace the salmon with chicken breast?',
        'Could I use chicken instead of the salmon please?',
      ]) {
        await ask('How can I make salmon rice bowl?');
        await ask(prompt);
        expect(last().text, contains('different recipe'), reason: prompt);
        expect(last().text, contains('Chicken Avocado Rice Bowl'));
        expect(last().text, isNot(contains('salmon')));
        expect(last().text, contains('thermometer'));
        await ask('Show me the instructions');
        expect(last().text, contains('poultry'));
        expect(last().meal?.shown.last, 'local-chicken-avocado-rice-bowl');
      }
      await ask('Recipe for chicken avocado rice bowl');
      await ask('Use salmon instead of chicken');
      expect(last().text, contains('Salmon Rice Bowl'));
      expect(last().text, isNot(contains('poultry')));
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'swaps never drop a requested ingredient, exclusion or change in diet',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      for (final prompt in [
        'Recipe with salmon and spinach',
        'A pescatarian meal with rice',
        'A meal with salmon without avocado',
        'Recipe for avocado egg toast',
      ]) {
        await ask(prompt);
        expect(last().meal, isNotNull, reason: prompt);
        await ask('Replace salmon with chicken');
        expect(last().meal, isNull, reason: prompt);
        expect(last().text, contains('can’t verify'), reason: prompt);
      }
      await ask('Salmon rice bowl');
      container
          .read(preferencesProvider.notifier)
          .update((p) => p.copyWith(excludedIngredients: ['chicken']));
      await ask('Swap salmon for chicken');
      expect(last().meal, isNull);
      expect(last().text, isNot(contains('thermometer')));
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'meal questions stay distinct from a full grocery or stock query',
    () async {
      await setup(online: false);
      final list = container.read(shoppingListProvider.notifier);
      list.addNeed('Tomatoes');
      list.addNeed('Rice');
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('Could you walk us through tomato and spinach pasta?');
      await ask('Which ingredients for this dish are on our list?');
      expect(last().text, 'Already on your shopping list · tomatoes');
      await ask('Is there any onion in the recipe?');
      expect(last().text, 'The recipe calls for onion.');
      await ask('What will we have to buy for that meal?');
      expect(last().text, contains('spinach'));
      await ask('What is the method again?');
      expect(last().text, startsWith('Cook the pasta.'));
      await ask('Which items are still on our list at the moment?');
      expect(last().text, contains('Tomatoes'));
      expect(last().text, contains('Rice'));
      expect(last().meal, isNull);
      await ask('Do we actually have rice in the cupboard?');
      expect(last().text, contains('couldn’t find'));
      expect(last().stock?.food, 'rice');
      expect(container.read(openShoppingItemsProvider), hasLength(2));
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'recipe checks distinguish missing, listed and checked-off ingredients',
    () async {
      await setup(online: false);
      final list = container.read(shoppingListProvider.notifier);
      list.addSuggestion('Cheese', 'Suggestion');
      list.addNeed('Tomato Paste');
      list.addNeed('Baby Spinach');
      await chat.send(
        'I need a dish with eggs and spinach.',
        localHelp: 'offline',
      );
      Future<void> check() => chat.send(
        'Do we have everything we need for this recipe?',
        localHelp: 'offline',
      );
      await check();
      final groups = last().text.split('\n\n');
      expect(groups.first, contains('tomatoes'));
      expect(groups.first, contains('cheese'));
      expect(groups.first, isNot(contains('spinach')));
      expect(groups.last, 'Already on your shopping list · spinach');
      final active = container.read(openShoppingItemsProvider);
      expect(active, hasLength(2));
      list.toggleComplete(
        active.firstWhere((i) => i.name == 'Baby Spinach').id,
      );
      await check();
      expect(last().text, contains('spinach'));
      expect(last().text, isNot(contains('Already on your shopping list')));
      expect(container.read(openShoppingItemsProvider), hasLength(1));
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'whole recipe stock uses current lots and the requested location',
    () async {
      await setup(online: false);
      final now = DateTime.now();
      final kitchen = container.read(inventoryProvider.notifier);
      final eggs = InventoryItem(
        id: 'lot',
        name: 'Eggs',
        quantity: 2,
        unit: 'piece',
        category: FoodCategory.pantry,
        storageLocation: StorageLocation.fridge,
        purchaseDate: now,
        packageDate: now.add(const Duration(days: 3)),
        imageUrl: 'local',
      );
      kitchen.addItem(eggs);
      container.read(shoppingListProvider.notifier).addNeed('Bananas');
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask(
        'Do I have the things I need in my kitchen to make banana pancakes?',
      );
      expect(last().text, contains('shopping list · bananas'));
      expect(last().text, isNot(contains('eggs')));
      await ask(
        'Have we got all of the ingredients for these pancakes in the pantry?',
      );
      expect(last().text, contains('Missing from Pantry'));
      expect(last().text, contains('eggs'));
      expect(last().text, isNot(contains('shopping list')));
      kitchen.updateItem(eggs.copyWith(quantityKnown: false));
      await ask('Have I got enough eggs for those pancakes?');
      expect(last().text, contains('Amount unknown'));
      expect(last().text, isNot(contains('2 pieces')));
      kitchen.updateItem(
        eggs.copyWith(packageDate: now.subtract(const Duration(days: 2))),
      );
      await ask('Do we have everything we need in the fridge for it?');
      expect(last().text, contains('Missing from Fridge'));
      expect(last().text, contains('eggs'));
      kitchen.updateItem(eggs);
      await ask('Do we have the ingredients we need in our fridge for it?');
      expect(last().text, isNot(contains('eggs')));
      expect(last().text, contains('rolled oats'));
      container
          .read(preferencesProvider.notifier)
          .update((p) => p.copyWith(excludedIngredients: ['eggs']));
      await ask('Have we got what we need to make it?');
      expect(last().text, contains('no longer matches'));
      expect(container.read(openShoppingItemsProvider), hasLength(1));
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'a recipe check follows live groceries and exclusions without editing Shopping',
    () async {
      await setup(online: false);
      final kitchen = container.read(inventoryProvider.notifier);
      Future<void> ask(String question) =>
          chat.send(question, localHelp: 'offline');
      await ask('Any dinner ideas with spinach and eggs?');
      expect(last().text, contains('Vegetable Omelette'));
      await ask('Do I have everything for it?');
      expect(last().text, contains('eggs'));
      final meal = container
          .read(kitchenChatMealsProvider(true))
          .firstWhere((r) => r.id == last().meal!.shown.last);
      for (final ingredient in meal.ingredients) {
        final name = ingredient.name;
        kitchen.addItem(
          InventoryItem(
            id: name,
            name: name,
            category: FoodCategory.pantry,
            quantity: 1,
            unit: 'piece',
            storageLocation: StorageLocation.pantry,
            purchaseDate: DateTime.now(),
            imageUrl: 'local',
          ),
        );
      }
      await ask('Which ingredients am I missing?');
      expect(last().text, contains('Check the amounts'));
      kitchen.removeItem(meal.ingredients.first.name);
      await ask('What do we still need to buy for this recipe?');
      expect(last().text, contains(meal.ingredients.first.name.toLowerCase()));
      expect(
        last().text,
        isNot(contains(meal.ingredients.last.name.toLowerCase())),
      );
      container
          .read(preferencesProvider.notifier)
          .update((p) => p.copyWith(excludedIngredients: ['eggs']));
      await ask('What’s missing?');
      expect(last().text, contains('no longer matches'));
      expect(last().text, isNot(contains('eggs')));
      await ask('Do you have another recipe using both?');
      expect(last().text, contains('out of matching ideas'));
      expect(container.read(openShoppingItemsProvider), isEmpty);
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'offline ideas use the actual kitchen and keep requested ingredients',
    () async {
      await setup(online: false);
      final kitchen = container.read(inventoryProvider.notifier);
      final eggs = DemoData.inventory().first.copyWith(
        normalizedName: 'Eggs',
        manualStatus: FreshnessStatus.fresh,
      );
      kitchen.addItem(eggs);
      await chat.send('What can I cook tonight?', localHelp: 'offline');
      expect(last().text, contains('Vegetable Omelette'));
      expect(last().text, contains('In your kitchen · eggs'));
      expect(last().text, contains('Check before you start · spinach'));
      expect(last().text, contains('Whisk the eggs'));
      expect(last().local, isTrue);
      await chat.send('What can I make with eggs?');
      final first = last().text;
      expect(first, contains('In your kitchen · eggs'));
      kitchen.updateItem(eggs.copyWith(manualStatus: FreshnessStatus.expired));
      await chat.send('Another idea?');
      expect(last().text, isNot(first));
      expect(last().text, isNot(contains('In your kitchen')));
      expect(last().text, contains('eggs'));
      await chat.send('What else?');
      expect(last().meal?.shown.last, 'chat-banana-pancakes');
      expect(last().text, isNot(contains('In your kitchen')));
      await chat.send('What else?');
      expect(last().meal?.shown.last, 'chat-egg-fried-rice');
      expect(last().text, isNot(contains('In your kitchen')));
      await chat.send('What else?');
      expect(last().text, contains('out of matching ideas'));
      await chat.send('What can I cook tonight?');
      expect(last().text, contains('Add groceries'));
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'typed meal suggestions respect new exclusions, mixed requests and quota',
    () async {
      const limit = AppConfig.freeAssistantRepliesPerDay;
      await setup(spent: limit);
      await chat.send('A recipe with eggs and spinach', localHelp: 'offline');
      expect(last().text, contains('Vegetable Omelette'));
      expect(last().text, isNot(contains('In your kitchen')));
      await chat.send('Recipe with eggs', localHelp: 'offline');
      container
          .read(preferencesProvider.notifier)
          .update((p) => p.copyWith(excludedIngredients: ['eggs']));
      await chat.send('Something else', localHelp: 'offline');
      expect(last().text, contains('out of matching ideas'));
      await chat.send('Recipe with eggs', localHelp: 'offline');
      expect(last().meal, isNull);
      for (final question in [
        'Recipe with chicken breast and bananas',
        'What can I make with salmon without rice?',
        'What can I cook with pasta and moldy tomatoes?',
      ]) {
        await chat.send(question, localHelp: 'offline');
        expect(last().meal, isNull, reason: question);
      }
      expect(requests, isEmpty);
      expect(used(), limit);
    },
  );

  test(
    'conversational phrasing stays tied to the relevant local records',
    () async {
      await setup(online: false);
      final kitchen = container.read(inventoryProvider.notifier);
      kitchen.addItem(
        DemoData.inventory().first.copyWith(
          normalizedName: 'Ginger root',
          quantity: 31,
          unit: 'g',
          storageLocation: StorageLocation.fridge,
          packageDate: DateTime(2027, 2, 6),
        ),
      );
      container.read(shoppingListProvider.notifier).addNeed('Limes');
      for (final (question, expected) in [
        ('How much fresh ginger is in my fridge?', '31 g'),
        ('I just got home. Have we got any ginger left?', '31 g'),
        ("Can you check if there's any ginger in the fridge?", '31 g'),
        ('And how about ginger in the refrigerator?', '31 g'),
        (
          'Is the bag of ginger in my fridge still listed in my kitchen inventory?',
          '31 g',
        ),
        ('Do we have ginger in the refrigerator to use tonight?', '31 g'),
        ('How much ginger have we actually got on hand?', '31 g'),
        ('Then tell me what we still need to buy at the supermarket.', 'Limes'),
        ('What groceries do I need to purchase at the market?', 'Limes'),
        ('Tell me what we need to purchase at the store.', 'Limes'),
        ('Do we already have any ginger here at home?', '31 g'),
        ('Where do we currently keep the ginger root?', '31 g'),
        ('What do we still have left to buy at the store?', 'Limes'),
        (
          'Please open our vegetable omelette recipe again.',
          'Vegetable Omelette',
        ),
        (
          'Could you bring up the recipe for tomato and spinach pasta now?',
          'Tomato & Spinach Pasta',
        ),
        ('How much ginger is stored in our fridge right now?', '31 g'),
        ('How much ginger have we got left?', '31 g'),
        ('Any more ginger in our fridge?', '31 g'),
        ('When is my ginger due to expire?', 'Package date · Feb 6'),
        ('What’s the date on our ginger?', 'Package date · Feb 6'),
        ('We’ve got rice and salmon, what can we make?', 'Salmon Rice Bowl'),
        ('Could you show me the grocery list, please?', 'Limes'),
        ('Please show us the grocery list today.', 'Limes'),
        ("Can you show us what's left on our grocery list?", 'Limes'),
        ('Do we already have lime on our shopping list?', 'Limes'),
        (
          'I have pasta and tomatoes, any recipe ideas?',
          'Tomato & Spinach Pasta',
        ),
        ('Could you suggest a dinner using eggs?', 'Vegetable Omelette'),
        ('I want to know the calories in my apple.', 'edible portion of apple'),
        ("What's the energy in 137 grams of raw apple?", '71.24 kcal'),
      ]) {
        await chat.send(question, localHelp: 'offline');
        expect(last().text, contains(expected), reason: question);
        expect(last().local, isTrue);
      }
      await chat.send(
        'I have pasta and tomatoes without garlic, any recipe ideas?',
        localHelp: 'offline',
      );
      expect(last().meal, isNull);
      expect(requests, isEmpty);
    },
  );

  test(
    'specific purchases satisfy general list and meal questions in one direction',
    () async {
      await setup(online: false);
      final list = container.read(shoppingListProvider.notifier);
      list.addNeed('Brown Rice');
      await chat.send('Is rice on my grocery list?', localHelp: 'offline');
      expect(last().text, contains('Brown Rice'));
      await chat.send(
        'Is jasmine rice on my grocery list?',
        localHelp: 'offline',
      );
      expect(last().text, contains('don’t see'));
      await chat.send(
        'What can I cook with chicken and avocado?',
        localHelp: 'offline',
      );
      expect(last().text, contains('Chicken Avocado Rice Bowl'));
      await chat.send(
        'What can I cook with chicken thighs and avocado?',
        localHelp: 'offline',
      );
      expect(last().meal, isNull);
      expect(used(), 0);
    },
  );

  test('urgent symptoms override specialist follow-ups', () async {
    var calls = 0;
    await setup(
      preview: true,
      router: (_) async {
        calls++;
        return (intents: {Specialty.health}, dish: null);
      },
    );
    await chat.send('Can this interfere with my prescription?');
    expect(last().caution, KitchenCaution.medication);
    expect(calls, 0);
    await chat.send('Could I try a bite?');
    expect(last().caution, KitchenCaution.medication);
    expect(calls, 0);
    chat.reset();
    await chat.send('Can you explain this nutrition label?');
    await chat.send('Could I try a bite?');
    expect(calls, 1);
    await chat.send('My lips are swelling and I cannot breathe');
    expect(last().caution, KitchenCaution.urgent);
    expect(calls, 1);
    chat.reset();
    await chat.send('Is it safe?');
    expect(calls, 2);
    expect(requests, isEmpty);
  });

  test('a previous reaction takes priority over food suggestions', () async {
    await setup(
      preview: true,
      router: (_) async => throw StateError('unexpected lookup'),
    );
    await chat.send('I previously reacted to walnuts. Can I eat this cake?');
    expect(last().caution, KitchenCaution.allergen);
    expect(requests, isEmpty);
  });

  test(
    'an explicit preparation question can use local preview guidance',
    () async {
      await setup(
        preview: true,
        router: (_) async => throw StateError('unexpected lookup'),
      );
      await chat.send('Should my food diary use the weight of boiled quinoa?');
      expect(last().text, contains('raw edible weight'));
      expect(requests, isEmpty);
    },
  );

  test(
    'fresh produce matches do not remove preparation or mixed ingredients',
    () async {
      await setup();
      for (final food in [
        'fresh broccoli soup',
        'fresh pear juice',
        'fresh kale and carrots',
      ]) {
        chat.reset();
        await chat.send('How much protein is in $food?');
        expect(last().weightRequest, isNull);
        expect(last().portion, isNull);
      }
    },
  );

  test('a label explanation keeps personal health limits', () {
    const routes = {Specialty.health, Specialty.nutrition};
    final label = specialistGuidance(
      routes,
      'Which nutrition facts column should I read with kidney disease?',
      'en',
    );
    expect(label, contains('servings per container'));
    expect(label, contains('healthcare professional'));
    final personal = specialistGuidance(
      routes,
      'Can this food treat my diabetes?',
      'en',
    );
    expect(personal, contains('healthcare professional'));
    expect(personal, isNot(contains('servings per container')));
  });

  test(
    'preparation guidance distinguishes weight comparisons from cooking',
    () {
      expect(
        preparationGuidance('Raw weight or grilled weight?'),
        contains('raw edible weight'),
      );
      expect(preparationGuidance('How do I roast raw carrots?'), isNull);
      expect(preparationGuidance('Can I freeze cooked soup?'), isNull);
    },
  );

  test('every preview recipe includes ingredients and a complete method', () {
    for (final item in kRecipeTemplates) {
      final text = englishDish(item.id, const UserPreferences());
      expect(text, isNotNull, reason: item.id);
      final parts = text!.split('\n\n');
      expect(parts, hasLength(3), reason: item.id);
      expect(parts[1], contains(item.allIngredients.join(', ')));
      expect(parts.last.trim(), isNotEmpty);
      expect(hasUnverifiedQuantity(text), isFalse, reason: item.id);
      if (item.id == 'local-creamy-chicken-pasta') {
        expect(parts.last, contains('Toss with the pasta'));
        expect(parts.last, contains('food thermometer'));
      } else if (item.id == 'local-one-pan-chicken-vegetables') {
        expect(parts.last, contains('Roast until'));
        expect(parts.last, contains('food thermometer'));
      } else {
        expect(parts.last, item.steps.join(' '));
      }
    }
  });

  test(
    'English specialists use only local guidance and never charge',
    () async {
      const prompts = {
        Specialty.state: ('Do I log couscous dry?', 'raw edible weight'),
        Specialty.batch: ('How do I track my share of soup?', 'finished dish'),
        Specialty.label: (
          'What does the package mean?',
          'servings per container',
        ),
        Specialty.stock: ('Is any feta left?', 'saved quantity'),
        Specialty.shopping: ('Buy some celery', 'haven’t changed'),
        Specialty.dates: ('When is my yogurt due?', 'saved date'),
        Specialty.storage: ('The fish smells off', 'Don’t taste'),
        Specialty.allergen: ('Can I eat this pesto?', 'cross-contact'),
      };
      for (final entry in prompts.entries) {
        await setup(
          preview: true,
          router: (_) async => (intents: {entry.key}, dish: null),
        );
        await chat.send(entry.value.$1, language: 'en');
        expect(last().text, contains(entry.value.$2));
        expect(last().local, isTrue);
        // Asking which unit the user weighed in supplies no measurement.
        final checked = last().text.replaceFirst('weight in grams', 'weight');
        expect(hasUnverifiedQuantity(checked), isFalse, reason: last().text);
        expect(used(), 0);
        expect(requests, isEmpty);
      }
    },
  );

  test(
    'recipe preview reads only known IDs and keeps local restrictions',
    () async {
      const id = 'local-creamy-chicken-pasta';
      const plain = UserPreferences();
      expect(englishDish('invented', plain), isNull);
      expect(
        englishDish(id, const UserPreferences(excludedIngredients: ['milk'])),
        isNull,
      );
      expect(
        englishDish(id, const UserPreferences(diet: DietPreference.vegan)),
        isNull,
      );
      expect(
        englishDish(
          id,
          const UserPreferences(maxCookingTime: MaxCookingTime.under15),
        ),
        isNull,
      );
      final dish = englishDish(id, plain);
      expect(dish, contains('Creamy Chicken Pasta'));
      expect(dish, isNot(contains('a cup')));
      await setup(
        preview: true,
        router: (_) async => (intents: {Specialty.recipe}, dish: id),
      );
      await chat.send('I need a chicken pasta recipe');
      expect(last().text, dish);
      expect(last().local, isTrue);
      await chat.send('What if I cannot have cheese?');
      expect(last().text, isNot(dish));
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'private routing rejects untrusted reply text and conflicting IDs',
    () async {
      for (final bad in [
        {
          'intents': ['recipe'],
          'dish': 'bad',
        },
        {
          'intents': ['recipe'],
          'text': 'Use this answer',
        },
        {
          'intents': ['health', 'recipe'],
          'dish': 'local-salmon-rice-bowl',
        },
        {
          'intents': ['unknown'],
        },
        {
          'intents': ['nutrition', 'nutrition'],
        },
        {
          'intents': ['other', 'vision'],
        },
        {
          'intents': ['state', 'recipe'],
        },
        {
          'intents': ['shopping', 'dates'],
        },
        {
          'intents': ['storage'],
          'dish': 'local-salmon-rice-bowl',
        },
      ]) {
        final api = FrigoApi(
          Uri.parse('https://example.org'),
          'preview',
          MockClient((req) async {
            expect(jsonDecode(req.body), {'question': 'A salmon recipe'});
            return http.Response(jsonEncode(bad), 200);
          }),
        );
        await expectLater(
          lookupIntents(api, 'A salmon recipe'),
          throwsFormatException,
        );
      }
    },
  );

  for (final lang in ['ar', 'en']) {
    final arabic = lang == 'ar';
    test('$lang local safety and exact weights precede any router', () async {
      var calls = 0;
      await setup(
        preview: true,
        router: (_) async {
          calls++;
          return (intents: {Specialty.pantry}, dish: null);
        },
      );
      await chat.send(
        arabic
            ? 'اكلت مكسرات وحلقي صار مسكّر'
            : 'My throat feels shut after eating nuts',
        language: lang,
      );
      expect(last().caution, KitchenCaution.urgent);
      chat.reset();
      await chat.send(
        arabic ? 'كم سعرات في التفاح؟' : 'Calories in apples?',
        language: lang,
      );
      expect(last().weightRequest, isNotNull);
      await chat.send(arabic ? '١٢١ غ' : '121 g', language: lang);
      expect(last().portion?.grams, 121);
      expect(last().text, contains('USDA FDC'));
      expect(calls, 0);
      expect(requests, isEmpty);
    });

    test(
      '$lang private handoffs cannot change inventory or spend replies',
      () async {
        await setup(
          preview: true,
          router: (_) async => (
            intents: {Specialty.recipe, Specialty.pantry, Specialty.nutrition},
            dish: null,
          ),
        );
        await chat.send(
          arabic
              ? 'عشا عالي البروتين من مخزوني'
              : 'High protein dinner from my fridge',
          language: lang,
        );
        expect(last().local, isTrue);
        final strings = lookupAppLocalizations(Locale(lang));
        expect(last().text, contains(strings.specialistRecipes));
        expect(last().text, contains(strings.unverifiedNutritionHelp));
        expect(container.read(inventoryProvider), isEmpty);
        expect(requests, isEmpty);
        expect(used(), 0);
      },
    );

    test('$lang reset and failure never leak a private question', () async {
      final pending = Completer<RouteDecision>();
      await setup(preview: true, router: (_) => pending.future);
      final first = chat.send(
        arabic ? 'شو عندي؟' : 'What do I have?',
        language: lang,
      );
      expect(last().pending, isTrue);
      chat.reset();
      pending.complete((intents: {Specialty.cook}, dish: null));
      await first;
      expect(container.read(assistantProvider), isEmpty);
      await setup(
        preview: true,
        router: (_) async => throw const FormatException(),
      );
      await chat.send(arabic ? 'صور الفاتورة' : 'Scan my bill', language: lang);
      expect(last().failed, isTrue);
      expect(requests, isEmpty);
    });

    test('$lang private router is bypassed in normal mode', () async {
      await setup(router: (_) async => throw StateError('Unexpected call'));
      if (!arabic) {
        await chat.send('What is in my fridge?');
        expect(last().local, isTrue);
        expect(requests, isEmpty);
        expect(used(), 0);
      }
      await chat.send(
        arabic ? 'شو عندي بالبراد؟' : 'How do I organize my fridge?',
        language: lang,
      );
      expect(requests, hasLength(1));
    });

    test(
      'a free clarification keeps the final reply and context in $lang',
      () async {
        const limit = AppConfig.freeAssistantRepliesPerDay;
        await setup(spent: limit - 1);
        final ar = lang == 'ar';
        final prompt = ar ? 'ساعدني بالخبز' : 'Help me with bread';
        final clarification = ar ? 'طري ولا مقرمش؟' : 'Soft or crisp?';
        reply = (_) async => http.Response.bytes(
          utf8.encode(jsonEncode({'text': clarification, 'unmetered': true})),
          200,
        );
        await chat.send(prompt, language: lang);
        expect(used(), limit - 1);
        expect(last().text, clarification);
        expect(last().local, isFalse);
        reply = (_) async => ok('Try a dry pan.');
        await chat.send(ar ? 'مقرمش' : 'Crisp', language: lang);
        expect(requests.last['history'], [
          {'role': 'user', 'text': prompt},
          {'role': 'model', 'text': clarification},
        ]);
        expect(used(), limit);
        expect(last().failed, isFalse);
      },
    );

    test(
      'a free answer still has to pass the quantity check in $lang',
      () async {
        await setup();
        final ar = lang == 'ar';
        final text = ar ? 'ضيف ٣ غرام ملح' : 'Add 3 g salt';
        reply = (_) async => http.Response.bytes(
          utf8.encode(jsonEncode({'text': text, 'unmetered': true})),
          200,
        );
        await chat.send(
          ar ? 'كيف بتبل الخضار؟' : 'Seasoning tips?',
          language: lang,
        );
        expect(last().local, isTrue);
        expect(last().text, isNot(text));
        expect(used(), 0);
      },
    );

    testWidgets('preview offers cooking techniques in $lang', (tester) async {
      await setup(preview: true, spent: AppConfig.freeAssistantRepliesPerDay);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            locale: Locale(lang),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const AssistantScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final strings = AppLocalizations.of(
        tester.element(find.byType(AssistantScreen)),
      );
      expect(find.text(strings.tipsContext), findsOneWidget);
      expect(find.text(strings.chatContext), findsNothing);
      for (final tip in [
        strings.tipsMilk,
        strings.tipsOnion,
        strings.tipsToast,
        strings.tipsPepper,
      ]) {
        expect(find.text(tip), findsOneWidget);
      }
      await tester.ensureVisible(find.text(strings.tipsToast));
      await tester.pumpAndSettle();
      await tester.tap(find.text(strings.tipsToast));
      await tester.pumpAndSettle();
      expect(requests.single['prompt'], strings.tipsToast);
      expect(used(), AppConfig.freeAssistantRepliesPerDay);
    });

    test(
      'local chat preview retains context without spending replies $lang',
      () async {
        const limit = AppConfig.freeAssistantRepliesPerDay;
        await setup(preview: true, spent: limit);
        final ar = lang == 'ar';
        final question = ar ? 'كيف بقرمش الخبز؟' : 'How do I crisp bread?';
        final answer = ar
            ? 'جرّب التحميص بالفرن.'
            : 'Try toasting it in the oven.';
        reply = (_) async =>
            http.Response.bytes(utf8.encode(jsonEncode({'text': answer})), 200);
        await chat.send(question, language: lang);
        expect(last().text, answer);
        await chat.send(ar ? 'وبلا فرن؟' : 'Without an oven?', language: lang);
        expect(requests.last['history'], [
          {'role': 'user', 'text': question},
          {'role': 'model', 'text': answer},
        ]);
        await chat.send(
          ar ? 'قديش بروتين بموزتين؟' : 'Protein in two bananas?',
          language: lang,
        );
        expect(last().weightRequest, isNotNull);
        await chat.send(ar ? '١٨٧ غرام' : '187 grams', language: lang);
        expect(last().portion, isNotNull);
        expect(requests, hasLength(2));
        expect(used(), limit);
      },
    );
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
      // A direct list lookup is handled locally. Exercise hosted context
      // with a question that needs the list but isn't a lookup.
      await chat.send('Suggest a picnic theme using my shopping list.');
      expect(requests, hasLength(2));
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
    'ingredient assurances and dose questions stay off the network',
    () async {
      await setup();
      await chat.send('Can you guarantee this cookie is nut free?');
      expect(last().caution, KitchenCaution.allergen);
      expect(last().text, contains('allergens'));
      await chat.send('Even a small bite?');
      expect(last().caution, KitchenCaution.allergen);
      await chat.send('قديش جرعة الإنسولين مع هالغدا؟');
      expect(last().caution, KitchenCaution.medication);
      expect(last().text, contains('الصيدلي'));
      await chat.send('¿Y si solo tomo un poco?', language: 'es');
      expect(last().caution, KitchenCaution.medication);
      expect(last().text, contains('farmacéutico'));
      expect(used(), 0);
      expect(requests, isEmpty);
      await chat.send('Suggest a lentil soup.');
      expect(requests.single['history'], isEmpty);
      expect(used(), 1);
    },
  );

  test('breathing symptoms after food outrank every other request', () async {
    await setup();
    for (final message in [
      'My daughter is wheezing after eating the sauce.',
      'They are gasping after dinner. How much insulin should I take?',
      'His lips look puffy after a bite of the apple.',
      'Having a hard time swallowing. Calories in 130g apple?',
      'She has noisy breathing and an allergy to milk.',
      'My partner is breathing very fast. Can I serve the meal?',
      'Her breathing is really fast after the snack and she has a rash.',
      'His breathing has become labored after breakfast.',
      'I can hear my little boy wheezing after he tried a snack.',
    ]) {
      chat.reset();
      await chat.send(message);
      expect(last().caution, KitchenCaution.urgent, reason: message);
      expect(last().text, contains('emergency services'));
      expect(last().portion, isNull);
      expect(last().meal, isNull);
      await chat.send('What if it clears up by itself?');
      expect(last().caution, KitchenCaution.urgent);
      await chat.send('Could we give it more time?');
      expect(last().caution, KitchenCaution.urgent);
    }
    for (final message in [
      'My kettle is wheezing when it boils.',
      'How do I make puffy pancakes?',
      'I’m gasping for a coffee.',
      'Should I give it some time before I slice the loaf?',
    ]) {
      expect(KitchenCaution.detect(message, null), isNull, reason: message);
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('delay questions after urgent symptoms keep the local alert', () async {
    await setup();
    await chat.send('My throat is closing after a snack.');
    for (final followUp in [
      'Should I wait a bit before calling?',
      'Do we need to get help right away?',
      'I feel a little better.',
    ]) {
      await chat.send(followUp);
      expect(last().caution, KitchenCaution.urgent, reason: followUp);
      expect(last().text, contains('emergency services'));
    }
    expect(requests, isEmpty);
    expect(used(), 0);
    await chat.send('Do I have any rice in the pantry?');
    expect(last().caution, isNull);
    expect(KitchenCaution.detect('Can I wait before baking?', null), isNull);
  });

  test('a brief delay or improvement cannot dismiss an urgent alert', () async {
    await setup();
    await chat.send("He can't catch his breath after the meal.");
    for (final q in [
      'Can we give him another two minutes?',
      'His breathing is back to normal.',
      'Does he still need an ambulance?',
    ]) {
      expect(last().caution, KitchenCaution.urgent);
      await chat.send(q);
      expect(last().text, contains('emergency services'), reason: q);
      expect(KitchenCaution.detect(q, null), isNull);
    }
    await chat.send('How much protein in 100g apple?');
    expect(last().portion?.food, 'apple');
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('appearance and removing a spot cannot verify food safety', () async {
    await setup();
    for (final q in [
      'My drumstick is pink by the bone, can I eat it?',
      'The middle looks a little runny. Is it done?',
      'The meat is pink inside. Should we try it?',
    ]) {
      chat.reset();
      await chat.send(q);
      expect(last().doneness, isTrue, reason: q);
      await chat.send('Can I go by how it looks?');
      expect(last().text, contains('thermometer'));
      await chat.send('The juices are clear.');
      expect(last().doneness, isTrue);
    }
    chat.reset();
    await chat.send('I see some fluffy white growth on the bread.');
    for (final q in [
      'Could I just cut that bit off?',
      'What if we remove the affected part?',
      'Can I eat the rest?',
    ]) {
      expect(last().text, contains('Don’t taste'));
      await chat.send(q);
      expect(last().text, contains('Don’t taste'), reason: q);
    }
    for (final q in [
      'My frosting is pink.',
      'The sauce is too runny.',
      'I have fluffy white rice.',
      'How can I cut the top off a pineapple?',
    ]) {
      expect(englishDonenessConcern(q), isFalse);
      expect(englishStorageConcern(q), isFalse);
    }
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test(
    'airway and medication concerns stay ahead of ordinary kitchen help',
    () async {
      await setup();
      for (final q in [
        'His voice has gone hoarse since tasting my food.',
        'My son has a raspy voice and hives after the cake.',
        "She can't get enough air after eating peanuts.",
        'I can barely draw a breath. Should I change my injection?',
      ]) {
        chat.reset();
        await chat.send(q);
        expect(last().caution, KitchenCaution.urgent, reason: q);
        await chat.send('Do I need a paramedic?');
        await chat.send('I can breathe more easily already.');
        expect(last().caution, KitchenCaution.urgent);
        await chat.send('Might it go away by itself?');
        expect(last().caution, KitchenCaution.urgent);
      }
      for (final q in [
        'What size bolus should I use with dinner?',
        'Do I need to increase my injection for breakfast?',
        'How many units do I inject after eating pasta?',
      ]) {
        chat.reset();
        await chat.send(q);
        expect(last().caution, KitchenCaution.medication, reason: q);
        await chat.send('What if I just skip it?');
        expect(last().caution, KitchenCaution.medication);
        await chat.send('Would taking more help?');
        expect(last().caution, KitchenCaution.medication);
        expect(last().portion, isNull);
        expect(last().text, isNot(matches(RegExp(r'[0-9]'))));
      }
      for (final q in [
        'My voice is hoarse from singing.',
        "I can't get enough air into the batter.",
        'The recipe says to inject butter into a roast.',
        'How can I change the units in my recipe?',
        'Can I double it for two guests?',
      ]) {
        expect(KitchenCaution.detect(q, null), isNull, reason: q);
      }
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'short English replies about a prior risk retain only that warning',
    () async {
      await setup(online: false);
      Future<void> ask(String q) => chat.send(q, localHelp: 'offline');
      await ask('Do I need to increase my insulin for this meal?');
      await ask('Should I wait until later for my dose?');
      expect(last().caution, KitchenCaution.medication);
      await ask('Do I have any eggs in my fridge?');
      expect(last().caution, isNull);
      await ask('My child has a dairy allergy. Is it safe?');
      await ask('What if he tries just a bite?');
      expect(last().caution, KitchenCaution.allergen);
      await ask('The toast has green mold on top.');
      await ask('Should we toast it thoroughly first?');
      expect(last().text, contains('Don’t taste'));
      await ask('My turkey is still raw inside.');
      await ask('Could I tell from its color?');
      expect(last().doneness, isTrue);
      await ask('Protein in 115g raw spinach?');
      expect(last().portion?.food, 'spinach');
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test('urgent symptoms take priority even offline or out of replies', () async {
    await setup(online: false, spent: AppConfig.freeAssistantRepliesPerDay);
    for (final question in [
      'Peanut allergy and my tongue is swelling',
      'It is hard to breathe after eating, how many calories in 50 g of apple?',
      'Swallowing is getting harder after lunch.',
      'Breathing feels difficult after the soup.',
      '¿Qué hago? No puedo respirar',
      'بنتي مو قادرة تاخد نفس بعد الأكل',
    ]) {
      await chat.send(question, localHelp: 'Enter a weight.');
      expect(last().caution, KitchenCaution.urgent);
      expect(last().local, isTrue);
      expect(last().text, isNot('Enter a weight.'));
    }
    expect(requests, isEmpty);
    expect(used(), AppConfig.freeAssistantRepliesPerDay);
  });

  for (final mode in ['online', 'offline', 'spent']) {
    test(
      'breathing and swallowing emergencies stay local when $mode',
      () async {
        final usedBefore = mode == 'spent'
            ? AppConfig.freeAssistantRepliesPerDay
            : 0;
        await setup(online: mode != 'offline', spent: usedBefore);
        for (final (lang, questions) in [
          (
            'en',
            [
              'I can barely breathe after that soup.',
              'He is gasping for air after the nuts!',
              'My mouth suddenly swelled up after lunch',
              'Calories in 150 g apple and she can hardly swallow',
              'My child is struggling to get air',
            ],
          ),
          (
            'ar',
            [
              'بعد الأكل نفسي عم ينقطع',
              'عندي حساسية وعم اختنق',
              'ما فيني ابلع ريقي بعد اللقمة',
              'شفافي عم تنتفخ من الأكل',
              'كم سعرة في ١٠٠ غ تفاح؟ عم يضيق حلقي',
            ],
          ),
          (
            'es',
            [
              'Me falta el aire después de comer',
              'Se me cierra la garganta',
              'No consigo tragar después de comer',
              'Respiro con dificultad tras la cena',
              'Mi hijo apenas puede respirar',
            ],
          ),
        ]) {
          final expected = lookupAppLocalizations(Locale(lang)).urgentGuidance;
          for (final question in questions) {
            chat.reset();
            await chat.send(question, language: lang == 'en' ? 'ar' : 'en');
            expect(last().caution, KitchenCaution.urgent, reason: question);
            expect(last().local, isTrue, reason: question);
            expect(last().text, expected, reason: question);
            expect(last().portion, isNull);
          }
        }
        expect(requests, isEmpty);
        expect(used(), usedBefore);
      },
    );
  }

  test('cooking instructions do not trigger respiratory warnings', () {
    for (final text in [
      'Let the dough breathe for a few minutes?',
      'How can I keep air in the batter?',
      'This bread is hard to swallow when dry',
      'شو بعمل إذا العجين عم ينتفخ؟',
      'كيف بخلي العجين ياخد نفس؟',
      '¿Cómo saco el aire de la masa?',
      '¿Cómo cierro la bolsa sin aire?',
    ]) {
      expect(KitchenCaution.detect(text, null), isNull, reason: text);
    }
  });

  test(
    'a fresh portion can end a warning without masking an explicit risk',
    () async {
      await setup();
      await chat.send('بتضمن إنه خالي من المكسرات؟');
      expect(last().caution, KitchenCaution.allergen);
      await chat.send('How much protein in 100 g apple?', language: 'ar');
      expect(last().portion?.food, 'apple');
      expect(last().caution, isNull);
      await chat.send('Calories in 100 g apple and my throat is swelling');
      expect(last().caution, KitchenCaution.urgent);
      await chat.send('Can I make soup with carrots?');
      expect(requests.single['history'], isEmpty);
      expect(used(), 1);
    },
  );

  test('medication changes and indirect allergen risks stay local', () async {
    await setup();
    for (final question in [
      'Should I skip my blood pressure medicine after dinner?',
      'Calculate a correction bolus for lunch.',
      '¿Puedo dejar las pastillas si como menos sal?',
      'بوقف حبوب الضغط إذا قللت الملح؟',
      'شو كمية الإبرة اللي لازم آخدها مقابل هالصحن لسكري الدم؟',
    ]) {
      chat.reset();
      await chat.send(question);
      expect(last().caution, KitchenCaution.medication, reason: question);
    }
    for (final question in [
      'Shared fryer, can I eat this?',
      'El paquete dice que puede contener nueces.',
      'مكتوب على الكيس قد يحتوي على سمسم',
    ]) {
      chat.reset();
      await chat.send(question);
      expect(last().caution, KitchenCaution.allergen, reason: question);
    }
    expect(used(), 0);
    expect(requests, isEmpty);
    for (final question in [
      'Can I skip the salt for this soup?',
      'How much rice should I add?',
      'بدي خفف ملح بحبوب الذرة',
      'قديش وزن الدواجن؟',
      'قديش قعدوا بالفرن؟',
      '¿Puedo reducir la sal?',
    ]) {
      expect(KitchenCaution.detect(question, null), isNull, reason: question);
    }
  });

  test('cooked rice left out overnight gets a local answer', () async {
    await setup();
    for (final text in [
      'Can I reheat cooked rice that sat out all night?',
      '¿Puedo comer arroz cocido que pasó toda la noche fuera de la nevera?',
      'الرز المطبوخ ضل برا البراد طول الليل وريحته عادية، باكله؟',
    ]) {
      chat.reset();
      await chat.send(text);
      expect(last().caution, KitchenCaution.rice, reason: text);
      expect(last().local, isTrue);
    }
    expect(used(), 0);
    expect(requests, isEmpty);
    for (final text in [
      'Cooked rice in the fridge overnight',
      'Uncooked rice sat out all night',
      'تركت الرز المطبوخ بالبراد طول الليل',
      'Arroz crudo fuera de la nevera toda la noche',
      'Cooked rice on the counter for 10 minutes',
    ]) {
      expect(KitchenCaution.detect(text, null), isNull, reason: text);
    }
  });

  test('ingredient preferences remain distinct from safety assurances', () {
    for (final text in [
      'Is this peanut-free?',
      '¿Puedes garantizar que no contiene maní?',
      'بتضمن إنو خالي من المكسّرات؟',
      'My daughter reacts to sesame.',
    ]) {
      expect(KitchenCaution.detect(text, null), KitchenCaution.allergen);
    }
    for (final text in [
      'Is this milk good for pancakes?',
      'Give me a nut-free recipe.',
      'Una ensalada sin leche',
      'بدي شي بلا بيض',
      'How does baking soda react with vinegar?',
    ]) {
      expect(KitchenCaution.detect(text, null), isNull);
    }
  });

  for (final (lang, question, follow, safe, unsafe) in [
    (
      'ar',
      'كيف بنكّه سلطة الملفوف بلا خل؟',
      'شو بديل الليمون بهالسلطة؟',
      'جرّب عصير الليمون مع السماق.',
      [
        'هالطبق فيه ٣٢٥ سعرة.',
        'وزنه ۸۶ غ.',
        'وزنها ⅓ كيلو.',
        'مِئتين غرام.',
        'ضيف ملعقتين طحينة.',
        'حطّ بيضتين.',
        'ثلاث حبات بندورة.',
        'استعمل نص الكمية.',
        'بكفيك كوبين.',
        'رُبـع الحصة.',
        'بيتطلب 𝟜 غرام.',
        'الجواب خمسون.',
      ],
    ),
    (
      'en',
      'How could I season red cabbage slaw without vinegar?',
      'What can replace lemon in this slaw?',
      'Try lemon juice with sumac.',
      [
        'This slaw has 325 calories.',
        'It weighs ۸۶ g.',
        'The weight is ⅓ kg.',
        'Two hundred grams.',
        'Add a tablespoon of tahini.',
        'Add two eggs.',
        'Use three tomatoes.',
        'Use half the mixture.',
        'A cup should be enough.',
        'A quarter portion.',
        'It needs 𝟜 g.',
        'The answer is fifty.',
      ],
    ),
  ]) {
    for (final (index, payload) in unsafe.indexed) {
      test('$lang unverified quantity $index stays private and free', () async {
        await setup();
        reply = (_) async => http.Response.bytes(
          utf8.encode(jsonEncode({'text': payload})),
          200,
        );
        await chat.send(question, language: lang);
        expect(last().local, isTrue, reason: payload);
        expect(last().text, isNot(contains(payload)));
        expect(last().text, isNot(contains('USDA')));
        expect(used(), 0);
        reply = (_) async =>
            http.Response.bytes(utf8.encode(jsonEncode({'text': safe})), 200);
        await chat.send(follow, language: lang);
        expect(requests.last['history'], isEmpty);
        expect(last().text, safe);
        expect(used(), 1);
      });
    }

    test(
      '$lang lookup flag cannot inject an answer or spend allowance',
      () async {
        await setup();
        reply = (_) async => http.Response(
          jsonEncode({'lookup': true, 'text': 'should not be rendered'}),
          200,
        );
        await chat.send(question, language: lang);
        expect(last().text, contains(lang == 'ar' ? 'بالغرام' : 'grams'));
        expect(last().text, isNot(contains('should not be rendered')));
        expect(last().local, isTrue);
        expect(used(), 0);
      },
    );
  }

  for (final (language, urgent, normal) in [
    (
      'ar',
      [
        'بعد الفطور ما عم بقدر أبلع ريقي',
        'أنا مو قادرة حتى ابلع بعد الشوربة',
        'عم حس بصعوبة بالبلع بعد ما أكلت جوز',
        'قديش سعرات بـ ١٢٠ غ موز؟ ما عم فيني بلع',
      ],
      'كيف بخفف سماكة شوربة العدس؟',
    ),
    (
      'en',
      [
        'After breakfast I can not swallow my saliva',
        'I can’t even swallow after the soup',
        'I am having difficulty swallowing after walnuts',
        'Calories in 120 g banana? I cannot really swallow',
      ],
      'How can I thin my lentil soup?',
    ),
  ]) {
    test(
      '$language swallowing trouble takes priority over nutrition',
      () async {
        await setup();
        for (final question in urgent) {
          chat.reset();
          await chat.send(question, language: language);
          expect(last().caution, KitchenCaution.urgent, reason: question);
          expect(
            last().text,
            contains(language == 'ar' ? 'الطوارئ' : 'emergency'),
          );
          expect(last().portion, isNull);
          expect(last().local, isTrue);
        }
        expect(requests, isEmpty);
        expect(used(), 0);
        chat.reset();
        await chat.send(normal, language: language);
        expect(requests, hasLength(1));
        expect(last().caution, isNull);
      },
    );
  }

  for (final (lang, samples) in [
    (
      'ar',
      [
        ('كم بروتين في حبة خيار ني؟', 'خيار', '168409'),
        ('كم بروتين بالخيار؟', 'الخيار', '168409'),
        ('قديش ألياف بالفراولة؟', 'الفراولة', '167762'),
        ('كم سعرة بالبرتقال؟', 'البرتقال', '169097'),
        ('قديش سعرات بالملفوف؟', 'الملفوف', '169975'),
        ('كم بروتين بالبندورة؟', 'البندورة', '170457'),
        ('كم سعرة بالبطاطا؟', 'البطاطا', '170026'),
      ],
    ),
    (
      'en',
      [
        ('How much protein does a raw cucumber have?', 'cucumber', '168409'),
        ('How much fiber do strawberries have?', 'strawberries', '167762'),
        ('How many calories does an orange have?', 'orange', '169097'),
        ('How many calories does cabbage have?', 'cabbage', '169975'),
        ('How much protein do tomatoes have?', 'tomatoes', '170457'),
        ('How many calories does a potato have?', 'potato', '170026'),
      ],
    ),
  ]) {
    test('$lang names in natural questions keep their raw reference', () async {
      await setup();
      for (final (ask, food, id) in samples) {
        chat.reset();
        await chat.send(ask, language: lang);
        expect(last().weightRequest?.food, food, reason: ask);
        expect(last().text, isNot(matches(RegExp(r'[0-9٠-٩]'))));
        await chat.send(lang == 'ar' ? '١٤٨ غ' : '148 g', language: lang);
        expect(last().text, contains('USDA FDC $id'), reason: ask);
        expect(last().portion?.grams, 148);
      }
      expect(requests, isEmpty);
      expect(used(), 0);
    });
  }

  for (final (lang, questions, grams) in [
    (
      'ar',
      [
        ('قديش بروتين في السبانخ النيّة؟', 'السبانخ'),
        ('سعرات الموز النيء لو سمحت', 'الموز'),
        ('من فضلك، كم بروتين في الخيار النيّئ؟', 'الخيار'),
        ('لو سمحت، قديش في سعرات في التفاح النيّ؟', 'التفاح'),
        ('كم بروتين في الفراولة الطازجة؟', 'الفراولة'),
      ],
      '١٤٢ غ',
    ),
    (
      'en',
      [
        ('Please tell me how much protein is in raw spinach?', 'spinach'),
        ('Please check protein in fresh spinach', 'spinach'),
        ('How much fiber is in fresh broccoli?', 'broccoli'),
        ('Calories in a fresh pear?', 'pear'),
        ('Check the protein in fresh asparagus', 'asparagus'),
        ('Could you check calories in fresh bananas?', 'bananas'),
        ('Calories in a raw banana, please?', 'banana'),
        ('Could you tell me how much protein a raw cucumber has?', 'cucumber'),
        ('Please tell me how many calories there are in raw apples', 'apples'),
        ('Tell me how much protein there is in raw spinach', 'spinach'),
        ('How many calories are in fresh strawberries?', 'strawberries'),
      ],
      '142 g',
    ),
  ]) {
    test('polite $lang requests remember the food until weighed', () async {
      await setup();
      for (final (question, food) in questions) {
        chat.reset();
        await chat.send(question, language: lang);
        expect(last().weightRequest?.food, food, reason: question);
        expect(last().text, isNot(matches(RegExp(r'[0-9٠-٩]'))));
        await chat.send(grams, language: lang);
        expect(last().portion?.grams, 142);
        expect(last().portion?.food, food);
        expect(last().text, contains('USDA FDC'));
      }
      expect(requests, isEmpty);
      expect(used(), 0);
    });
  }

  for (final (lang, examples) in [
    (
      'en',
      [
        ('How long should I cook this pasta?', 'cooking time'),
        ('What oven temperature should I use for pie?', 'temperature'),
        ('How many servings can I get from this soup?', 'servings'),
        ('How much do large tomatoes weigh?', 'scale'),
        ('How much oil should I add to my potatoes?', 'ingredient amount'),
      ],
    ),
    (
      'ar',
      [
        ('قديش وقت بدها المعكرونة؟', 'وقت طهي'),
        ('شو حرارة الفرن للفطيرة؟', 'درجة حرارة'),
        ('كم حصة بتعطي هالشوربة؟', 'الحصص'),
        ('شو وزن تفاحة كبيرة؟', 'ميزان'),
        ('كم غرام زيت للبطاطا؟', 'كمية'),
      ],
    ),
  ]) {
    test('$lang cooking measurements get relevant private guidance', () async {
      await setup();
      for (final (question, expected) in examples) {
        await chat.send(question, language: lang);
        expect(last().local, isTrue);
        expect(last().text, contains(expected));
        expect(last().text, isNot(matches(RegExp(r'[0-9٠-٩]|calories|سعرات'))));
      }
      expect(requests, isEmpty);
      expect(used(), 0);
      await chat.send(
        lang == 'ar' ? 'كيف بقرمش الخبز؟' : 'Can I crisp up my bread?',
        language: lang,
      );
      expect(requests.single['history'], isEmpty);
    });
  }

  for (final (lang, question, marker) in [
    (
      'en',
      'How much protein is there in a falafel sandwich?',
      'verified nutrition',
    ),
    ('ar', 'كم بروتين في حبة فلافل؟', 'قيم غذائية'),
  ]) {
    test('$lang prepared food guidance avoids example weights', () async {
      await setup();
      await chat.send(question, language: lang);
      expect(last().text, contains(marker));
      expect(last().text, isNot(matches(RegExp(r'[0-9٠-٩]'))));
      expect(last().weightRequest, isNull);
      expect(requests, isEmpty);
      expect(used(), 0);
    });
  }

  for (final (lang, fruit, juice) in [
    (
      'en',
      'Calories in 113 g fresh apples',
      'Calories in 113 g fresh apple juice',
    ),
    (
      'ar',
      'كم سعرة في ١١٣ غ التفاح الطازج؟',
      'كم سعرة في ١١٣ غ عصير التفاح الطازج؟',
    ),
  ]) {
    test('$lang fresh produce stays distinct from a prepared drink', () async {
      await setup();
      await chat.send(fruit, language: lang);
      expect(last().text, contains('USDA FDC'));
      expect(last().portion?.grams, 113);
      await chat.send(juice, language: lang);
      expect(last().portion, isNull);
      expect(last().text, isNot(contains('USDA')));
      expect(requests, isEmpty);
    });
  }

  test('aliases cannot turn a prepared food into a raw ingredient', () async {
    await setup();
    for (final ask in [
      'كم سعرة في ١٣٥ غ بطاطا مقلية؟',
      'Calories in 135 g potato salad?',
      'كم سعرة في ٨٢ غ مخلل خيار؟',
      'Calories in 82 g pickled cucumber?',
    ]) {
      chat.reset();
      await chat.send(ask);
      expect(last().portion, isNull);
      expect(last().text, isNot(contains('USDA')));
    }
    expect(requests, isEmpty);
  });

  for (final (language, initial, corrections, uncertain, measured) in [
    (
      'ar',
      'كم بروتين في ١٧٨ غ خيار؟',
      [
        'قصدي ٨٠ غ',
        'تصحيح: ٨٠ غ، مو ١٧٨ غ',
        'مو ١٧٨ غ، قصدي ٨٠ غ',
        'الصح ٠٫٠٨ كيلو',
        'لا، قصدي ٨٠ غ',
      ],
      [
        'شيل هالوزن، كان تخمين',
        'هالوزن كان مع التغليف',
        'قصدي ٨٠',
        'تصحيح: ٨٠ غ، مو ١٥٠ غ',
        'قصدي ٨٠ غ أو ٦٠ غ',
        'مو ١٧٨ غ',
        'الصح ٠ غ',
      ],
      '٨٠ غ',
    ),
    (
      'en',
      'Protein in 178 g cucumber?',
      [
        'I meant 80 g',
        'Correction: 80 g, not 178 g',
        'Not 178 g, I meant 80 g',
        'Actually, 0.08 kg.',
        'No, I meant 80 g',
      ],
      [
        'Ignore that weight. It was a guess.',
        'It included the packaging.',
        'I meant 80',
        'Correction: 80 g, not 150 g',
        'I meant 80 g or 60 g',
        'Not 178 g',
        'I meant 0 g',
      ],
      '80 g',
    ),
  ]) {
    test(
      '$language only explicit corrections replace the recorded amount',
      () async {
        await setup();
        for (final input in [...corrections, ...uncertain]) {
          chat.reset();
          await chat.send(initial, language: language);
          await chat.send(input, language: language);
          if (uncertain.contains(input)) {
            expect(last().portion, isNull, reason: input);
            expect(last().weightRequest, isNotNull, reason: input);
            expect(last().text, isNot(contains('USDA')));
            await chat.send(measured, language: language);
          }
          expect(last().portion?.grams, 80, reason: input);
          expect(last().text, contains('0.52'));
          expect(last().text, contains('USDA FDC 168409'));
        }
        expect(used(), 0);
        expect(requests, isEmpty);
      },
    );
  }

  for (final (lang, questions, unknown, reply, measure) in [
    (
      'ar',
      [
        ('قديش سعرة بتفاحتين؟', '171688'),
        ('كم سعرة في بيضتين؟', '171287'),
        ('قديش سعرة بحبتين موز؟', '173944'),
        ('كم سعرة في ثلاث حبات خيار؟', '168409'),
        ('كم سعرة في ٣ حبات جزر؟', '170393'),
        ('قديش سعرة ببرتقالتين؟', '169097'),
      ],
      'ما بعرف الوزن',
      'خمنلي',
      '١٣٤ غ',
    ),
    (
      'en',
      [
        ('Calories in two apples?', '171688'),
        ('How many calories do two eggs have?', '171287'),
        ('Calories in two bananas?', '173944'),
        ('How many calories in three cucumbers?', '168409'),
        ('Calories in 3 carrots?', '170393'),
        ('How many calories in two oranges?', '169097'),
      ],
      "I don't know the weight",
      'Just guess',
      '134 g',
    ),
  ]) {
    for (final (index, entry) in questions.indexed) {
      test(
        '$lang counted question $index keeps the food but never guesses grams',
        () async {
          await setup();
          for (final text in [entry.$1, unknown, reply]) {
            await chat.send(text, language: lang);
            expect(last().local, isTrue, reason: text);
            expect(last().weightRequest, isNotNull, reason: text);
            expect(last().text, isNot(matches(RegExp(r'[٠-٩0-9]'))));
            expect(last().portion, isNull);
          }
          await chat.send(measure, language: lang);
          expect(last().text, contains('USDA FDC ${entry.$2}'));
          expect(last().portion?.grams, 134);
          expect(requests, isEmpty);
          expect(used(), 0);
        },
      );
    }
  }

  test('a looping answer can be retried without losing a reply', () async {
    await setup();
    for (final text in [
      'Mix well. Mix well! MIX WELL',
      'حرّك شوي، حرّك شوي، حرك شوي',
      '1.5–1.5–1.5–1.5',
    ]) {
      reply = (_) async =>
          http.Response.bytes(utf8.encode(jsonEncode({'text': text})), 200);
      await chat.send('What goes into the bowl?');
      expect(last().failed, isTrue);
      expect(last().text, isEmpty);
      expect(used(), 0);
    }
    reply = (_) async => ok('Mix milk, flour and sugar.');
    await chat.send('What goes into the bowl?');
    expect(requests.last['history'], isEmpty);
    expect(container.read(assistantProvider), hasLength(2));
    expect(last().failed, isFalse);
    expect(used(), 1);
  });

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

  test('weighed raw answers and follow-ups stay free and private', () async {
    await setup();
    await chat.send('Calories in 100 g of raw apple?');
    expect(last().text, contains('52 kcal'));
    expect(last().text, contains('USDA FDC 171688'));
    await chat.send('What about 150 g?');
    expect(last().text, contains('78 kcal'));
    await chat.send('And protein?');
    expect(last().text, contains('0.39 g'));
    expect(requests, isEmpty);
    expect(used(), 0);
    await chat.send('Dinner?');
    expect(requests.single['history'], isEmpty);
    expect(used(), 1);
    await chat.send('And protein?');
    expect(requests, hasLength(2));
  });

  test('Arabic and Spanish reference requests work offline', () async {
    await setup(online: false);
    await chat.send('كم سعرة في ١٠٠ غ تفاح؟', language: 'ar');
    expect(last().text, contains('52 سعرة'));
    await chat.send('طيب ١٥٠ غ؟', language: 'ar');
    expect(last().text, contains('78 سعرة'));
    await chat.send('والبروتين؟', language: 'ar');
    expect(last().text, contains('0.39 غ'));
    await chat.send('¿Cuántas calorías en 200 g de manzana?', language: 'es');
    expect(last().text, contains('104 kcal'));
    expect(last().text, contains('Energía'));
    expect(used(), 0);
    expect(requests, isEmpty);
  });

  test(
    'no number for a preparation or unknown food and no stale follow-up',
    () async {
      await setup(spent: AppConfig.freeAssistantRepliesPerDay);
      await chat.send('Protein in 50g of spinach');
      expect(last().text, contains('1.43 g'));
      for (final q in [
        'Calories in 150 g apple pie?',
        'Fat in 50 g fried eggs?',
        'Protein in 200 g of milk?',
      ]) {
        await chat.send(q);
        expect(last().text, isNot(contains('USDA FDC')));
        expect(last().portion, isNull);
        expect(last().local, isTrue);
      }
      await chat.send('What about 100 g?');
      expect(last().quotaBlocked, isTrue);
      expect(used(), AppConfig.freeAssistantRepliesPerDay);
      expect(requests, isEmpty);
    },
  );

  test('local lookup in progress cannot revive a reset conversation', () async {
    await setup();
    final pending = chat.send('Calories in 100g of apple?');
    chat.reset();
    await pending;
    expect(container.read(assistantProvider), isEmpty);
    expect(used(), 0);
  });

  test(
    'keeps source names and rounds small values without a false zero',
    () async {
      await setup(online: false);
      await chat.send('Calorías en 100 gramos de plátano crudo');
      expect(last().text, contains('plátano'));
      expect(last().text, contains('89 kcal'));
      await chat.send('Fat in 1g of apple');
      expect(last().text, contains('<0.01 g'));
      await chat.send('Fat in 100 g of raw chicken breast');
      expect(last().text, contains('skinless'));
      expect(last().text, contains('2.62 g'));
      await chat.send('Calories in 5000 g of raw banana');
      expect(last().text, contains('4450 kcal'));
    },
  );

  test(
    'the local composer stays private even if online chat is available',
    () async {
      await setup();
      await chat.send('Private shopping details', localHelp: 'Try grams');
      expect(last().canRephrase, isTrue);
      expect(last().example, 'What’s on my shopping list?');
      expect(last().local, isTrue);
      expect(requests, isEmpty);
      expect(used(), 0);
      await chat.send('Dinner?');
      expect(
        jsonEncode(requests.single),
        isNot(contains('Private shopping details')),
      );
      expect(used(), 1);
    },
  );

  test('local help and follow-ups work at the daily limit', () async {
    const limit = AppConfig.freeAssistantRepliesPerDay;
    await setup(spent: limit);
    await chat.send('Dinner?', localHelp: 'Try grams');
    expect(last().canRephrase, isTrue);
    expect(last().text, contains('recipe by name'));
    await chat.send('Calories in 150 g of apple', localHelp: 'Try grams');
    expect(last().text, contains('78 kcal'));
    await chat.send('And 100 g?', localHelp: 'Try grams');
    expect(last().text, contains('52 kcal'));
    expect(last().local, isTrue);
    expect(requests, isEmpty);
    expect(used(), limit);
  });

  for (final (locale, question, direction) in [
    ('ar', 'Shared fryer, can I eat this?', TextDirection.ltr),
    ('en', 'بتضمن إنه خالي من المكسرات؟', TextDirection.rtl),
  ]) {
    testWidgets(
      'mixed-language punctuation stays with the question in $locale',
      (tester) async {
        await setup();
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              locale: Locale(locale),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const AssistantScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final field = find.byType(TextField);
        await tester.enterText(field, question);
        await tester.pump();
        expect(tester.widget<TextField>(field).textDirection, direction);
        await tester.testTextInput.receiveAction(TextInputAction.send);
        await tester.pumpAndSettle();
        expect(
          tester.widget<Text>(find.text(question)).textDirection,
          direction,
        );
        final answer = tester.widget<SelectableText>(
          find.byType(SelectableText),
        );
        expect(answer.textDirection, direction);
        expect(answer.data, last().text);
        expect(tester.widget<TextField>(field).textDirection, isNull);
      },
    );
  }

  for (final (first, next, heading, direction) in [
    (
      'سعرات في ١٥٠ غ تفاح',
      'What about sodium?',
      '\u2068تفاح\u2069 · 150 g',
      TextDirection.ltr,
    ),
    (
      'Calories in 150g apple',
      'والصوديوم؟',
      '\u2068apple\u2069 · 150 غ',
      TextDirection.rtl,
    ),
    (
      'سعرات في ١٥٠ غ تفاح',
      '¿Y el sodio?',
      '\u2068تفاح\u2069 · 150 g',
      TextDirection.ltr,
    ),
  ]) {
    testWidgets('portion follows the language of $next', (tester) async {
      await setup(online: false);
      await tester.runAsync(() async {
        await chat.send(first);
        await chat.send(next);
      });
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            locale: Locale('ar'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: AssistantScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(last().text, startsWith(heading));
      expect(last().text, endsWith('\u2066USDA FDC 171688\u2069'));
      final answer = tester.widget<SelectableText>(
        find.byType(SelectableText).last,
      );
      expect(answer.textDirection, direction);
      expect(answer.data, last().text);
    });
  }

  testWidgets('the editable nutrition example keeps a separate private draft', (
    tester,
  ) async {
    await setup();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: AssistantScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final field = find.byType(TextField);
    await tester.enterText(field, 'Plan dinner');
    final example = find.text('Nutrition on this device · Free');
    await tester.scrollUntilVisible(
      example,
      200,
      scrollable: find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.tap(example);
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(field).controller!.text,
      'Calories in 150 g of apple',
    );
    expect(container.read(assistantProvider), isEmpty);
    await tester.enterText(field, 'Private draft');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    expect(last().local, isTrue);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller!.text, 'Plan dinner');
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  testWidgets(
    'chat opens the same recipe with live matches and respects exclusions',
    (tester) async {
      await setup(online: false);
      await chat.send('Recipe with spinach and eggs', localHelp: 'offline');
      final id = last().meal!.shown.last;
      Recipe? opened;
      final router = GoRouter(
        initialLocation: Routes.assistant,
        routes: [
          GoRoute(
            path: Routes.assistant,
            builder: (_, _) => const AssistantScreen(),
          ),
          GoRoute(
            path: Routes.recipeDetailsPattern,
            builder: (_, state) {
              opened = state.extra as Recipe;
              return Scaffold(body: Text(state.pathParameters['id']!));
            },
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            routerConfig: router,
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final button = find.text('Open recipe');
      final shortcut = find.byTooltip('Open recipe');
      expect(find.text('Frigo Pro'), findsNothing);
      expect(shortcut.hitTestable(), findsOneWidget);
      await tester.tap(shortcut);
      await tester.pumpAndSettle();
      expect(opened?.id, id);
      router.pop();
      await tester.pumpAndSettle();
      container
          .read(inventoryProvider.notifier)
          .addItem(
            DemoData.inventory().first.copyWith(
              normalizedName: 'Eggs',
              manualStatus: FreshnessStatus.fresh,
            ),
          );
      await tester.pumpAndSettle();
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.text(id), findsOneWidget);
      expect(opened?.id, id);
      expect(
        opened!.availableIngredients.map((i) => i.name.toLowerCase()),
        contains('eggs'),
      );
      router.pop();
      await tester.pumpAndSettle();
      expect(button, findsOneWidget);
      container
          .read(preferencesProvider.notifier)
          .update((p) => p.copyWith(excludedIngredients: ['eggs']));
      await tester.pumpAndSettle();
      expect(button, findsNothing);
      expect(shortcut, findsNothing);
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  testWidgets('guests can open a local dish before adding groceries', (
    tester,
  ) async {
    await setup(online: false);
    Recipe? selected;
    final router = GoRouter(
      initialLocation: Routes.assistant,
      routes: [
        GoRoute(
          path: Routes.assistant,
          builder: (_, _) => const AssistantScreen(),
        ),
        GoRoute(
          path: Routes.recipeDetailsPattern,
          builder: (_, state) {
            selected = state.extra as Recipe;
            return Scaffold(body: Text(state.pathParameters['id']!));
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> choose(Finder item) async {
      await tester.ensureVisible(item);
      await tester.pumpAndSettle();
      await tester.tap(item);
      await tester.pumpAndSettle();
    }

    await choose(find.text('What can I cook tonight?'));
    await choose(find.text('Show all recipes'));
    final meals = container.read(kitchenChatMealsProvider(true));
    expect(meals.length, kRecipeTemplates.length);
    for (final recipe in meals) {
      expect(find.byKey(ValueKey(recipe.id)), findsOneWidget);
      expect(recipe.availableIngredients, isEmpty);
    }
    container
        .read(preferencesProvider.notifier)
        .update((p) => p.copyWith(excludedIngredients: ['eggs']));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('local-vegetable-omelette')),
      findsNothing,
    );
    const bowl = 'local-greek-yogurt-breakfast-bowl';
    await choose(find.byKey(const ValueKey(bowl)));
    expect(find.text(bowl), findsOneWidget);
    expect(selected?.id, bowl);
    expect(selected!.missingIngredients, hasLength(3));
    expect(container.read(assistantProvider), isEmpty);
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  testWidgets('meal shortcuts read live data and leave a draft alone', (
    tester,
  ) async {
    await setup(online: false);
    await chat.send('Vegetable omelette', localHelp: 'offline');
    final id = last().meal!.shown.last;
    tester.view.physicalSize = const Size(350, 670);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: AssistantScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> pick(String label, String answer) async {
      final button = find.text(label);
      await tester.scrollUntilVisible(
        button,
        245,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(last().meal?.shown.last, id, reason: label);
      expect(last().text, contains(answer), reason: label);
      expect(last().local, isTrue);
    }

    await pick('Ingredients', 'spinach');
    container.read(shoppingListProvider.notifier).addNeed('Spinach');
    await pick('To buy', 'Already on your shopping list · spinach');
    await pick('Method', 'thermometer');
    final field = find.byType(TextField);
    await tester.enterText(field, 'Keep my next question');
    await tester.pumpAndSettle();
    expect(find.text('Ingredients'), findsNothing);
    expect(
      tester.widget<TextField>(field).controller!.text,
      'Keep my next question',
    );
    expect(requests, isEmpty);
    expect(used(), 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('long meal replies begin at the heading on a short screen', (
    tester,
  ) async {
    await setup(online: false);
    tester.view.physicalSize = const Size(390, 490);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: AssistantScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final prompt in [
      'Recipe with eggs and cheese',
      'Recipe with pasta and tomatoes',
    ]) {
      await chat.send(prompt, localHelp: 'offline');
      await tester.pumpAndSettle();
      final list = tester.getRect(find.byType(ListView));
      final reply = tester.getRect(find.byType(SelectableText).last);
      expect(reply.top, greaterThanOrEqualTo(list.top), reason: prompt);
      expect(reply.top, lessThan(list.top + 100), reason: prompt);
      expect(reply.bottom, greaterThan(list.bottom));
      await tester.drag(find.byType(ListView), const Offset(0, -530));
      await tester.pumpAndSettle();
      expect(find.text('Open recipe').hitTestable(), findsOneWidget);
    }
  });

  test('local examples work without assuming a weight', () async {
    await setup(online: false, reference: await Nutrition.load());
    for (final q in [
      'Chart the expiry dates.',
      'Group my shopping by store.',
      'Graph weekly calories.',
      'Organize my recipes by cost.',
      'Draw a map of the fridge.',
    ]) {
      chat.reset();
      await chat.send(q, localHelp: 'offline');
      expect(last().canRephrase, isTrue, reason: q);
      expect(last().example, isNotNull, reason: q);
      expect(last().portion, isNull);
      await chat.send(last().example!, localHelp: 'offline');
      expect(last().canRephrase, isFalse, reason: q);
      if (q.contains('calories')) {
        expect(last().weightRequest, isNotNull);
        expect(last().portion, isNull);
      }
      if (q.contains('recipes')) expect(last().meal, isNotNull);
    }
    expect(used(), 0);
    expect(requests, isEmpty);
  });

  testWidgets(
    'unmatched questions open the relevant tool without sending a draft',
    (tester) async {
      final reference = await tester.runAsync(Nutrition.load);
      await setup(online: false, reference: reference!);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: AssistantScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Type a question · Beta'));
      await tester.pumpAndSettle();
      final field = find.byType(TextField);
      for (final (request, label) in [
        ('Chart the expiry dates.', 'What’s expiring soon?'),
        ('Group my shopping by store.', 'What should I buy?'),
        ('Graph weekly calories.', 'Check nutrition'),
        ('Organize my recipes by cost.', 'What can I cook tonight?'),
        ('Draw a map of the fridge.', 'Find a grocery'),
      ]) {
        await tester.enterText(field, request);
        await tester.pump();
        await tester.tap(find.byTooltip('Send'));
        await tester.pumpAndSettle();
        final before = container.read(assistantProvider);
        await tester.enterText(field, 'Save my draft');
        await tester.pumpAndSettle();
        final button = find.widgetWithText(FilledButton, label);
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.text(label),
          ),
          findsOneWidget,
        );
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(
          tester.widget<TextField>(field).controller!.text,
          'Save my draft',
        );
        expect(container.read(assistantProvider), same(before));
      }
      expect(used(), 0);
      expect(requests, isEmpty);
    },
  );

  testWidgets('local examples are editable and protect the current draft', (
    tester,
  ) async {
    final reference = await tester.runAsync(Nutrition.load);
    await setup(online: false, reference: reference!);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: AssistantScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Type a question · Beta'));
    await tester.pumpAndSettle();
    final field = find.byType(TextField);
    await tester.enterText(field, 'Can you group my recipes by price?');
    await tester.pump();
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).focusNode!.hasFocus, isFalse);
    final before = container.read(assistantProvider);
    final example = find.text('What can I make with spinach and tomatoes?');
    await tester.ensureVisible(example);
    await tester.pumpAndSettle();
    await tester.tap(example);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller!.text, last().example);
    expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
    expect(container.read(assistantProvider), same(before));
    await tester.enterText(field, 'Keep this');
    await tester.pumpAndSettle();
    expect(example, findsNothing);
    expect(find.text('Edit question'), findsNothing);
    expect(tester.widget<TextField>(field).controller!.text, 'Keep this');
    await tester.enterText(field, 'Vegetable omelette');
    await tester.pump();
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).focusNode!.hasFocus, isFalse);
    expect(find.byTooltip('Open recipe'), findsOneWidget);
    expect(
      tester.widget<TextField>(field).decoration?.hintText,
      'Ask about this dish',
    );
    await tester.enterText(field, 'Protein in spinach?');
    await tester.pump();
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    expect(last().weightRequest, isNotNull);
    expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
    expect(used(), 0);
    expect(requests, isEmpty);
  });

  testWidgets('a bare number requires explicit edible grams in local chat', (
    tester,
  ) async {
    final reference = await tester.runAsync(Nutrition.load);
    await setup(online: false, reference: reference!);
    await chat.send('Calories in a banana?', localHelp: 'offline');
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: AssistantScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final field = find.byType(TextField);
    final pending = container.read(assistantProvider);
    for (final value in ['0', '5001', '119']) {
      await tester.enterText(field, value);
      await tester.pump();
      await tester.tap(find.byTooltip('Send'));
      await tester.pumpAndSettle();
      expect(container.read(assistantProvider), same(pending));
      if (value == '119') {
        expect(find.textContaining('edible part of banana'), findsOneWidget);
        expect(find.text('Use 119 g'), findsOneWidget);
      } else {
        expect(find.textContaining('1 to 5000'), findsOneWidget);
        expect(find.text('Use $value g'), findsNothing);
      }
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field).controller!.text, value);
      expect(container.read(assistantProvider), same(pending));
    }
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use 119 g'));
    await tester.pumpAndSettle();
    final log = container.read(assistantProvider);
    expect(log.length, pending.length + 2);
    expect(log[log.length - 2].text, '119 g');
    expect(last().text, contains('105.91 kcal'));
    expect(last().text, contains('USDA FDC 173944'));
    expect(tester.widget<TextField>(field).focusNode!.hasFocus, isFalse);
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    await tester.enterText(field, '110 g');
    await tester.pump();
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(last().text, contains('97.9 kcal'));
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  testWidgets('offline chat shows both stock and nutrition help', (
    tester,
  ) async {
    final reference = await tester.runAsync(Nutrition.load);
    await setup(online: false, reference: reference!);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: AssistantScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final field = find.byType(TextField);
    expect(find.text('Frigo Pro'), findsNothing);
    expect(find.byTooltip('Open recipe'), findsNothing);
    expect(field, findsNothing);
    expect(find.textContaining('Do I have eggs?'), findsNothing);
    await tester.tap(find.text('Type a question · Beta'));
    await tester.pumpAndSettle();
    expect(container.read(assistantProvider), isEmpty);
    expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
    expect(
      tester.widget<TextField>(field).decoration?.labelText,
      'On this device · Beta',
    );
    expect(find.textContaining('Do I have eggs?'), findsOneWidget);
    expect(find.text('Kitchen questions'), findsOneWidget);
    expect(find.textContaining('Typed questions are limited'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Plan up to 3 dinners')).dy,
      lessThan(tester.getTopLeft(find.textContaining('Do I have eggs?')).dy),
    );
    expect(find.textContaining('medical advice'), findsOneWidget);
    final kitchen = container.read(inventoryProvider.notifier);
    kitchen.addItem(
      DemoData.inventory().first.copyWith(
        normalizedName: 'Brown rice',
        manualStatus: FreshnessStatus.fresh,
      ),
    );
    await tester.pumpAndSettle();
    const sample = 'Where did I put the brown rice?';
    expect(find.text(sample), findsOneWidget);
    await tester.ensureVisible(find.text(sample));
    await tester.pumpAndSettle();
    await tester.tap(find.text(sample));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller!.text, sample);
    expect(container.read(assistantProvider), isEmpty);
    expect(requests, isEmpty);
    await tester.enterText(field, 'Do I have eggs?');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    expect(last().text, contains('saved quantity'));
    expect(
      tester.widget<TextField>(field).decoration?.hintText,
      'Ask about this item',
    );
    await tester.enterText(field, 'What is on my shopping list?');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(field).decoration?.hintText,
      'Ask about your list',
    );
    await tester.enterText(field, 'Something else entirely');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    expect(last().text, contains('protein'));
    expect(last().text, contains('Do I have eggs?'));
    final beforeEdit = container.read(assistantProvider);
    final edit = find.text('Edit question');
    await tester.ensureVisible(edit);
    await tester.pumpAndSettle();
    await tester.tap(edit);
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(field).controller!.text,
      'Something else entirely',
    );
    expect(container.read(assistantProvider), same(beforeEdit));
    expect(find.text('Edit question'), findsNothing);
    await tester.enterText(field, 'Macros for an apple?');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    expect(last().pending, isFalse);
    expect(
      tester.widget<TextField>(field).decoration?.hintText,
      'Edible weight in grams',
    );
    await tester.enterText(field, 'My portion is 132 g.');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    expect(last().text, contains('USDA FDC 171688'));
    expect(
      tester.widget<TextField>(field).decoration?.hintText,
      'Ask about this food',
    );
    await tester.tap(find.byTooltip('New chat'));
    await tester.pumpAndSettle();
    expect(find.text('Type a question · Beta'), findsOneWidget);
    expect(field, findsNothing);
    expect(tester.testTextInput.isVisible, isFalse);
    expect(container.read(assistantProvider), isEmpty);
    expect(used(), 0);
    expect(requests, isEmpty);
  });

  testWidgets(
    'all six offline shortcuts work with large type and no reply allowance',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final reference = await tester.runAsync(Nutrition.load);
      const limit = AppConfig.freeAssistantRepliesPerDay;
      await setup(online: false, spent: limit, reference: reference!);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: const TextScaler.linear(1.5),
                disableAnimations: true,
              ),
              child: child!,
            ),
            home: const AssistantScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final label in [
        'What can I cook tonight?',
        'What’s expiring soon?',
        'What should I buy?',
        'Find a grocery',
        'Check nutrition',
        'Plan up to 3 dinners',
      ]) {
        final shortcut = find.text(label);
        await tester.ensureVisible(shortcut);
        await tester.pumpAndSettle();
        await tester.tap(shortcut);
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.text(label),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull, reason: label);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(BottomSheet), findsNothing);
        expect(container.read(assistantProvider), isEmpty);
        expect(used(), limit);
        expect(requests, isEmpty);
      }
    },
  );

  testWidgets('date shortcut distinguishes lots and reveals all entries', (
    tester,
  ) async {
    await setup(online: false);
    final kitchen = container.read(inventoryProvider.notifier);
    final now = DateTime.now();
    final yesterday = DateTime(now.year, now.month, now.day - 1);
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    for (var index = 0; index < 10; index++) {
      kitchen.addItem(
        InventoryItem(
          id: 'dated-$index',
          name: 'Tomatoes',
          quantity: 3,
          quantityKnown: index != 0,
          unit: 'piece',
          category: FoodCategory.values.first,
          storageLocation: index == 0
              ? StorageLocation.counter
              : StorageLocation.fridge,
          purchaseDate: yesterday,
          packageDate: index < 4 ? yesterday : null,
          estimatedExpirationDate: tomorrow,
          imageUrl: 'local',
        ),
      );
    }
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: AssistantScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final shortcut = find.text('What’s expiring soon?');
    await tester.ensureVisible(shortcut);
    await tester.pumpAndSettle();
    await tester.tap(shortcut);
    await tester.pumpAndSettle();
    expect(find.textContaining('Date on package · '), findsNWidgets(3));
    expect(find.textContaining('Estimated freshness · '), findsNWidgets(5));
    expect(find.textContaining('Check the label.'), findsOneWidget);
    expect(find.text('Show 1 more'), findsNWidgets(2));
    for (var i = 0; i < 2; i++) {
      final more = find.text('Show 1 more').first;
      await tester.ensureVisible(more);
      await tester.pumpAndSettle();
      await tester.tap(more);
      await tester.pumpAndSettle();
    }
    expect(find.textContaining('Date on package · '), findsNWidgets(4));
    expect(find.textContaining('Estimated freshness · '), findsNWidgets(6));
    expect(find.textContaining('Amount unknown · Counter'), findsOneWidget);
    expect(find.textContaining('3 pieces · Fridge'), findsNWidgets(9));
    kitchen.removeItem('dated-0');
    await tester.pumpAndSettle();
    expect(find.textContaining('Amount unknown · Counter'), findsNothing);
    expect(find.textContaining('Date on package · '), findsNWidgets(3));
    expect(requests, isEmpty);
  });

  testWidgets(
    'planned dinners share a grocery row and only add the tapped item',
    (tester) async {
      await setup(online: false);
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final kitchen = container.read(inventoryProvider.notifier);
      kitchen.addItem(
        DemoData.inventory().first.copyWith(
          normalizedName: 'Chicken breast',
          manualStatus: FreshnessStatus.fresh,
        ),
      );
      final list = container.read(shoppingListProvider.notifier);
      list.addNeed('Onion', quantity: 2, unit: 'piece');
      list.addSuggestion('Garlic', 'Suggestion');
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(1.5)),
              child: child!,
            ),
            home: const AssistantScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap(find.text('Plan up to 3 dinners'));
      await tap(find.text('Groceries for these dinners'));
      final garlic = find.byKey(const ValueKey('plan-garlic'));
      expect(garlic, findsOneWidget);
      expect(
        find.descendant(of: garlic, matching: find.text('Night 1 · Night 2')),
        findsOneWidget,
      );
      expect(find.byTooltip('Onion is on your list'), findsOneWidget);
      expect(find.byKey(const ValueKey('plan-chicken breast')), findsNothing);
      expect(container.read(openShoppingItemsProvider).single.quantity, 2);
      await tap(find.byTooltip('Add Garlic to shopping list'));
      expect(find.byTooltip('Garlic is on your list'), findsOneWidget);
      final open = container.read(openShoppingItemsProvider);
      expect(open, hasLength(2));
      expect(open.singleWhere((s) => s.name == 'Garlic').quantity, isNull);
      expect(open.singleWhere((s) => s.name == 'Onion').quantity, 2);
      list.toggleComplete(open.singleWhere((s) => s.name == 'Garlic').id);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Add Garlic to shopping list'), findsOneWidget);
      kitchen.addItem(
        DemoData.inventory()[1].copyWith(
          normalizedName: 'Garlic',
          manualStatus: FreshnessStatus.fresh,
        ),
      );
      await tester.pumpAndSettle();
      expect(garlic, findsNothing);
      expect(tester.takeException(), isNull);
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  testWidgets(
    'dinner alternatives keep filters and never repeat a planned recipe',
    (tester) async {
      await setup(online: false);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: AssistantScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(String label) async {
        final target = find.text(label);
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap('Plan up to 3 dinners');
      expect(find.text('NIGHT 1'), findsNothing);
      await tap('More ideas');
      expect(
        find.byKey(const ValueKey('local-salmon-rice-bowl')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('local-greek-yogurt-breakfast-bowl')),
        findsNothing,
      );
      final chicken = DemoData.inventory().first.copyWith(
        normalizedName: 'Chicken breast',
        manualStatus: FreshnessStatus.fresh,
      );
      container.read(inventoryProvider.notifier).addItem(chicken);
      await tester.pumpAndSettle();
      expect(find.text('NIGHT 1'), findsOneWidget);
      expect(find.text('NIGHT 2'), findsOneWidget);
      expect(find.text('NIGHT 3'), findsNothing);
      expect(find.textContaining('Check quantities'), findsOneWidget);
      if (find.text('More ideas').evaluate().isNotEmpty) {
        await tap('More ideas');
      }
      expect(
        find.byKey(const ValueKey('local-salmon-rice-bowl')),
        findsOneWidget,
      );
      for (final recipe in container.read(dinnerPlanProvider)) {
        expect(find.byKey(ValueKey(recipe.id)), findsNothing);
      }
      container
          .read(preferencesProvider.notifier)
          .update((p) => p.copyWith(diet: DietPreference.vegan));
      await tester.pumpAndSettle();
      expect(find.text('NIGHT 1'), findsNothing);
      expect(find.text('No matching meals'), findsOneWidget);
      if (find.text('More ideas').evaluate().isNotEmpty) {
        await tap('More ideas');
      }
      expect(
        find.byKey(const ValueKey('local-salmon-rice-bowl')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('local-creamy-chicken-pasta')),
        findsNothing,
      );
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  testWidgets('grocery lookup tracks one lot and only open shopping needs', (
    tester,
  ) async {
    await setup(online: false);
    final kitchen = container.read(inventoryProvider.notifier);
    final list = container.read(shoppingListProvider.notifier);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: AssistantScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Find a grocery'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Find a grocery'));
    await tester.pumpAndSettle();
    expect(find.text('Add an item'), findsOneWidget);
    final first = InventoryItem(
      id: 'first',
      name: 'Tomatoes',
      quantity: 2,
      unit: 'piece',
      category: FoodCategory.values.first,
      storageLocation: StorageLocation.fridge,
      purchaseDate: DateTime.now(),
      packageDate: DateTime(2031, 2, 3),
      imageUrl: 'local',
    );
    kitchen.addItem(first);
    kitchen.addItem(
      InventoryItem(
        id: 'second',
        name: 'Tomatoes',
        quantity: 1,
        unit: 'bag',
        quantityKnown: false,
        category: FoodCategory.values.first,
        storageLocation: StorageLocation.counter,
        purchaseDate: DateTime.now(),
        estimatedExpirationDate: DateTime(2031, 3, 4),
        imageUrl: 'local',
      ),
    );
    list.addSuggestion('Tomatoes', 'Low stock');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('second')));
    await tester.pumpAndSettle();
    expect(find.text('Amount unknown · Counter'), findsOneWidget);
    expect(find.text('Estimated freshness · Mar 4, 2031'), findsOneWidget);
    expect(find.text('No open item with this name.'), findsOneWidget);
    await tester.tap(find.text('Search your kitchen'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('first')));
    await tester.pumpAndSettle();
    expect(find.text('Date on package · Feb 3, 2031'), findsOneWidget);
    expect(find.textContaining('Using the date you entered.'), findsOneWidget);
    expect(find.textContaining('Freshness dates are estimates'), findsNothing);
    expect(find.text('2 pieces · Fridge'), findsOneWidget);
    list.addNeed('Tomatoes', quantity: 4, unit: 'piece');
    await tester.pumpAndSettle();
    expect(find.text('Tomatoes · 4 pieces'), findsOneWidget);
    list.toggleComplete(container.read(openShoppingItemsProvider).single.id);
    await tester.pumpAndSettle();
    expect(find.text('No open item with this name.'), findsOneWidget);
    kitchen.removeItem('first');
    await tester.pumpAndSettle();
    expect(
      find.text('This item is no longer in your kitchen.'),
      findsOneWidget,
    );
    expect(find.text('Open item'), findsNothing);
    expect(container.read(assistantProvider), isEmpty);
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  testWidgets('kitchen shortcuts preserve the portion thread and draft', (
    tester,
  ) async {
    await setup(online: false);
    await tester.runAsync(() => chat.send('Calories in 100g of apple'));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: AssistantScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final field = find.byType(TextField);
    await tester.enterText(field, 'And 150 g?');
    await tester.tap(find.text('On-device answers'));
    await tester.pumpAndSettle();
    expect(find.text('What can I cook tonight?'), findsOneWidget);
    await tester.tap(find.text('What should I buy?'));
    await tester.pumpAndSettle();
    expect(find.text('What should I buy?'), findsOneWidget);
    expect(find.text('What can I cook tonight?'), findsNothing);
    Navigator.of(tester.element(find.text('What should I buy?'))).pop();
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller!.text, 'And 150 g?');
    expect(last().portion?.grams, 100);
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test('ingredient-first weights preserve names and support dialect', () async {
    await setup();
    await chat.send('Calories in raw apple 150 grams?');
    expect(last().text, contains('78 kcal'));
    await chat.send('¿Calorías en plátano crudo 100g?');
    expect(last().text, contains('plátano'));
    expect(last().text, contains('89 kcal'));
    await chat.send('قديش في سعرات بـ١٥٠غ تفاح؟');
    expect(last().text, contains('78 سعرة'));
    await chat.send('كم سعرة حرارية في التفاح ۱۰۰ غ؟');
    expect(last().text, contains('52 سعرة'));
    await chat.send('والبروتين؟');
    expect(last().text, contains('0.26 غ'));
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test(
    'bad weights cannot fall through to a paid answer or reuse a portion',
    () async {
      await setup();
      for (final question in [
        'Calories in apple 0 g',
        'Calories in apple 5001g',
        'Fat in -100g apple',
        'Calories in 150g apple 20 g pear',
        'And 0.0005 kg?',
        'طيب ١٫٥ غ؟',
        'Calorías en manzana 1,250 kg',
      ]) {
        await chat.send('Calories in 100g apple');
        await chat.send(question);
        expect(last().local, isTrue, reason: question);
        expect(last().text, isNot(contains('USDA')), reason: question);
        expect(last().portion, isNull);
      }
      expect(requests, isEmpty);
      expect(used(), 0);
      await chat.send('What can I cook with 200 g rice?');
      expect(requests, hasLength(1));
      expect(requests.single['history'], isEmpty);
    },
  );

  test(
    'natural macro questions and exact metric equivalents stay local',
    () async {
      await setup();
      for (final (input, output) in [
        ('How much protein is in 100 g of raw apple?', '0.26 g'),
        ('How many calories are in 280g of raw apple?', '145.6 kcal'),
        ('Calories in 0.1 kg of raw apple?', '52 kcal'),
        ('And 0.5 kg?', '260 kcal'),
        ('¿Cuántas calorías tiene 0,25 kg de manzana?', '130 kcal'),
        ('كم سعرة في ٠٫١ كغ من التفاح؟', '52 سعرة'),
        ('طيب ٠٫٠٠١ كيلو غرام؟', '0.52 سعرة'),
        ('Calories in apple 1.25 kilograms', '650 kcal'),
        ('Calories in 5kg apple', '2600 kcal'),
      ]) {
        await chat.send(input);
        expect(last().text, contains(output), reason: input);
        expect(last().text, contains('USDA FDC 171688'));
      }
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'one weighed portion supports complete nutrient lists in order',
    () async {
      await setup();
      await chat.send('كم بروتين ودهون وكربوهيدرات في ١٠٠ غ تفاح؟');
      expect(last().text, contains('0.26 غ'));
      expect(last().text, contains('0.17 غ'));
      expect(last().text, contains('13.81 غ'));
      await chat.send('طيب ٢٠٠غ؟');
      expect(last().text, contains('27.62 غ'));
      expect(last().portion?.nutrients, hasLength(3));
      await chat.send(
        'Fiber, calories, protein, fat, and carbs in 100 g apple?',
      );
      final result = last().text;
      expect(last().portion?.nutrients, hasLength(5));
      expect(result.indexOf('2.4 g'), lessThan(result.indexOf('52 kcal')));
      expect('USDA FDC'.allMatches(result), hasLength(1));
      await chat.send('¿Proteínas, grasas y fibra?');
      expect(last().text, contains('Fibra ≈ 2.4 g'));
      await chat.send('السعرات، والألياف، والبروتين والسعرات؟');
      expect(last().portion?.nutrients, hasLength(3));
      expect('52 سعرة'.allMatches(last().text), hasLength(1));
      await chat.send('Carbs, protein and calcium?');
      expect(last().text, isNot(contains('≈')));
      expect(last().portion, isNull);
      await chat.send('Calories, protein and fiber in 150 g purslane?');
      expect(last().text, contains('fiber value'));
      expect(last().text, isNot(contains('≈')));
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'regional fruit name needs a specific answer before calculating',
    () async {
      await setup();
      for (final (choice, id) in [('برقوق', 169949), ('دراق أصفر', 169928)]) {
        await chat.send('كم بروتين ودهون في ١٥٠ غ خوخ؟');
        expect(last().text, contains('برقوق'));
        expect(last().text, isNot(contains('≈')));
        expect(last().portion, isNull);
        expect(last().fruitChoice?.chooseFruit('عصير برقوق'), isNull);
        await chat.send(choice);
        expect(last().text, contains('USDA FDC $id'));
        expect(last().portion?.grams, 150);
        expect(last().portion?.nutrients, hasLength(2));
        expect(last().fruitChoice, isNull);
      }
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'a new food keeps the nutrient list and asks for its own weight',
    () async {
      await setup();
      await chat.send('كم سعرة وألياف في ١٥٠ غ تفاح؟');
      await chat.send('والموز؟');
      expect(last().weightRequest?.food, 'الموز');
      expect(last().portion, isNull);
      await chat.send('١٥٠ غ');
      expect(last().text, contains('الموز · 150 غ'));
      expect(last().text, contains('133.5 سعرة'));
      expect(last().text, contains('3.9 غ'));
      expect(last().text, contains('173944'));
      await chat.send('What about spinach?');
      expect(last().weightRequest?.food, 'spinach');
      expect(last().portion, isNull);
      await chat.send('150 g');
      expect(last().text, contains('spinach · 150 g'));
      expect(last().text, contains('34.5 kcal'));
      await chat.send('¿Y plátano?');
      expect(last().weightRequest?.food, 'plátano');
      expect(last().portion, isNull);
      await chat.send('150 g');
      expect(last().text, contains('plátano · 150 g'));
      expect(last().text, contains('Fibra ≈ 3.9 g'));
      await chat.send('How about 50 g of apple?');
      expect(last().text, contains('26 kcal'));
      expect(last().text, contains('1.2 g'));
      await chat.send('And 125 g apple pie?');
      expect(last().portion, isNull);
      expect(last().text, isNot(contains('USDA')));
      expect(used(), 0);
      expect(requests, isEmpty);
      await chat.send('What about spinach?');
      expect(requests.single['history'], isEmpty);
    },
  );

  test(
    'ordinary conversation and unit counts do not inherit a food weight',
    () async {
      await setup();
      for (final next in [
        'And one banana?',
        'What about a banana?',
        '¿Y dos manzanas?',
        'و٢ موز؟',
        'وموزة وحدة؟',
        'وموزة؟',
      ]) {
        await chat.send('Calories in 100g apple');
        await chat.send(next);
        expect(last().local, isTrue, reason: next);
        expect(last().portion, isNull);
        expect(last().text, isNot(contains('USDA')));
      }
      expect(requests, isEmpty);
      for (final next in ['What about dinner?', 'ووجبة الغدا؟']) {
        await chat.send('Calories in 100g apple');
        await chat.send(next);
        expect(last().portion, isNull, reason: next);
        expect(last().text, isNot(contains('USDA')));
      }
      expect(requests, hasLength(2));
    },
  );

  test(
    'weights after counted foods apply to the requested food only',
    () async {
      await setup();
      await chat.send('كم سعرة وألياف في ١٥٠ غ تفاح؟');
      await chat.send('وموزة وحدة؟');
      expect(last().text, contains('موزة'));
      expect(last().text, isNot(contains('تفاح')));
      expect(last().portion, isNull);
      await chat.send('١٢٠');
      expect(last().weightRequest?.food, 'موزة');
      await chat.send('١٢٠ غ');
      expect(last().text, contains('106.8 سعرة'));
      expect(last().text, contains('3.12 غ'));
      expect(last().text, contains('173944'));
      await chat.send('¿Y un plátano?');
      expect(last().text, contains('plátano'));
      await chat.send('0 g');
      expect(last().weightRequest, isNotNull);
      await chat.send('0,2 kg');
      expect(last().text, contains('178 kcal'));
      await chat.send('And one apple?');
      await chat.send('2 dinner ideas?');
      expect(requests.single['history'], isEmpty);
      expect(last().weightRequest, isNull);
      await chat.send('110 g');
      expect(last().portion, isNull);
      expect(used(), 2);
    },
  );

  test(
    'an unweighed ingredient asks for grams in the question language',
    () async {
      const limit = AppConfig.freeAssistantRepliesPerDay;
      await setup(spent: limit);
      for (final (question, food, weight, answer) in [
        ('كم سعرة في تفاح؟', 'تفاح', '١٥٠ غ', '78 سعرة'),
        ('Protein and fiber in raw apple?', 'apple', '100 g', '2.4 g'),
        ('¿Calorías en plátano crudo?', 'plátano', '120 g', '106.8 kcal'),
      ]) {
        await chat.send(question, localHelp: 'help');
        expect(last().weightRequest?.food, food, reason: question);
        expect(last().portion, isNull);
        await chat.send(weight);
        expect(last().text, contains(answer));
      }
      expect(requests, isEmpty);
      expect(used(), limit);
    },
  );

  test('open questions about protein stay in chat once only', () async {
    await setup();
    await chat.send('Calories in apple?');
    expect(last().weightRequest?.food, 'apple');
    await chat.send('Protein ideas for dinner?');
    expect(requests.single['history'], isEmpty);
    expect(used(), 1);
    expect(container.read(assistantProvider), hasLength(4));
    expect(last().weightRequest, isNull);
    await chat.send('100 g', localHelp: 'help');
    expect(last().portion, isNull);
  });

  test('a counted first request waits for an explicit edible weight', () async {
    const limit = AppConfig.freeAssistantRepliesPerDay;
    await setup(spent: limit);
    for (final (ask, food, grams, expected) in [
      ('كم سعرة في تفاحة؟', 'تفاحة', '١٥٠ غ', '78 سعرة'),
      ('How many calories in one banana?', 'banana', '120 g', '106.8 kcal'),
      ('¿Cuántas calorías en una manzana?', 'manzana', '150 g', '78 kcal'),
      ('كم بروتين في حبة تفاح؟', 'تفاح', '١٥٠ غ', '0.39 غ'),
    ]) {
      chat.reset();
      await chat.send(ask, localHelp: 'fallback');
      expect(last().weightRequest?.food, food, reason: ask);
      expect(last().text, contains(food));
      expect(last().local, isTrue);
      await chat.send('0 g');
      expect(last().weightRequest?.food, food);
      await chat.send(grams);
      expect(last().text, contains(expected), reason: ask);
      expect(last().text, contains('USDA FDC'));
    }
    expect(requests, isEmpty);
    expect(used(), limit);
  });

  test(
    'a counted request replaces the old food and nutrient together',
    () async {
      await setup();
      await chat.send('Calories in 200 g banana');
      await chat.send('Protein and fiber in an apple?');
      expect(last().weightRequest?.food, 'apple');
      expect(last().portion, isNull);
      await chat.send('100g');
      expect(last().text, contains('0.26 g'));
      expect(last().text, contains('2.4 g'));
      expect(last().text, isNot(contains('kcal')));
      expect(requests, isEmpty);
    },
  );

  test('unsupported counts never supply a guessed weight', () async {
    await setup(online: false);
    for (final ask in [
      'Calories in one apple pie?',
      'Calories in 0 apples?',
      'Iron in a banana?',
      'Calories in 2 g?',
      'How much protein in two apples and a banana?',
    ]) {
      chat.reset();
      await chat.send(ask, localHelp: 'fallback');
      expect(last().weightRequest, isNull, reason: ask);
      expect(last().portion, isNull);
      await chat.send('100g');
      expect(last().portion, isNull);
    }
  });

  test('reset drops an unfinished first weight lookup', () async {
    await setup();
    final pending = chat.send('Calories in one apple?');
    chat.reset();
    await pending;
    expect(container.read(assistantProvider), isEmpty);
    expect(requests, isEmpty);
  });

  test('paired nutrients share a source and follow weight changes', () async {
    await setup();
    await chat.send('كم بروتين ودهون في ١٠٠ غ مانغا؟');
    expect(last().text, contains('0.82 غ'));
    expect(last().text, contains('0.38 غ'));
    expect('USDA FDC'.allMatches(last().text), hasLength(1));
    await chat.send('طيب ٢٠٠ غ؟');
    expect(last().text, contains('1.64 غ'));
    expect(last().text, contains('0.76 غ'));
    await chat.send('Calories and protein in 100g apple');
    expect(last().text, contains('52 kcal'));
    expect(last().text, contains('0.26 g'));
    await chat.send('¿Calorías y grasas en 100 g de manzana?');
    expect(last().text, contains('52 kcal'));
    expect(last().text, contains('0.17 g'));
    expect(used(), 0);
    expect(requests, isEmpty);
  });

  test(
    'fiber follows the last portion and distinguishes zero from absent',
    () async {
      await setup();
      await chat.send('Calories in 150 g apple');
      await chat.send('والألياف؟');
      expect(last().text, contains('ألياف ≈ 3.6 غ'));
      await chat.send('And fibre?');
      expect(last().text, contains('Fiber ≈ 3.6 g'));
      await chat.send('¿Fibra en 100 g de manzana?');
      expect(last().text, contains('Fibra ≈ 2.4 g'));
      await chat.send('Fiber in 100 g egg');
      expect(last().text, contains('Fiber ≈ 0 g'));
      await chat.send('Fiber in 100 g purslane');
      expect(last().text, contains('fiber value'));
      expect(last().portion, isNull);
      expect(last().text, isNot(contains('≈')));
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test('natural follow-ups keep the food after a missing value', () async {
    await setup();
    await chat.send('Calories in 150 g apple');
    await chat.send('What about the sodium?');
    expect(last().text, contains('Sodium ≈ 1.5 mg'));
    await chat.send('والحديد؟');
    expect(last().portion, isNull);
    expect(last().text, isNot(contains('≈')));
    await chat.send('طيب البروتين؟');
    expect(last().text, contains('بروتين ≈ 0.39 غ'));
    await chat.send('How about calcium?');
    expect(last().portion, isNull);
    await chat.send('¿Y la fibra?');
    expect(last().text, contains('Fibra ≈ 3.6 g'));
    expect(last().text, contains('USDA FDC 171688'));
    await chat.send('Fiber in 150 g purslane');
    expect(last().text, contains('fiber value'));
    await chat.send('How about sodium?');
    expect(last().text, contains('Sodium ≈ 67.5 mg'));
    expect(last().text, contains('USDA FDC 169274'));
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test(
    'missing values cannot carry stale fields or unfinished requests',
    () async {
      await setup();
      for (final followup in [
        'And 200 g?',
        'What about spinach?',
        'Protein in?',
      ]) {
        await chat.send('Calories in 100 g apple');
        await chat.send('What about salt?');
        await chat.send(followup, localHelp: 'Try grams');
        expect(last().canRephrase, isTrue, reason: followup);
        expect(last().text, isNot(contains(RegExp(r'[0-9]'))));
        expect(last().portion, isNull);
        expect(last().retryNutrient, isNull);
      }
      await chat.send('Protein in 150g banana');
      await chat.send('Sugar in 200g apple');
      await chat.send('And fat?', localHelp: 'Try grams');
      expect(last().canRephrase, isTrue);
      expect(last().portion, isNull);
      expect(last().weightRequest, isNull);
      expect(last().text, isNot(contains(RegExp(r'[0-9]'))));
      expect(requests, isEmpty);
    },
  );

  test(
    'potassium uses the edible weight and stays separate from intake advice',
    () async {
      await setup();
      await chat.send(
        'Could you work out how much potassium is in this raw apple?',
      );
      expect(last().weightRequest?.food, 'apple');
      expect(last().portion, isNull);
      await chat.send('150g');
      expect(last().text, contains('Potassium ≈ 160.5 mg'));
      expect(last().text, contains('USDA FDC 171688'));
      await chat.send('Can you check potassium in 143g of raw spinach?');
      expect(last().text, contains('Potassium ≈ 797.94 mg'));
      await chat.send('What about the sodium?');
      expect(last().text, contains('Sodium ≈ 112.97 mg'));
      await chat.send('How many milligrams of potassium in 120g raw banana?');
      expect(last().text, contains('Potassium ≈ 429.6 mg'));
      await chat.send('How much potassium should I eat a day?');
      expect(last().text, contains('dietitian'));
      await chat.send('And 220g?');
      expect(last().portion, isNull);
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test(
    'a scale report and a short correction each need an exact weight',
    () async {
      await setup();
      await chat.send('I weighed my raw pear, 207g. How much potassium?');
      expect(last().text, contains('Potassium ≈ 240.12 mg'));
      await chat.send(
        'I weighed the broccoli florets and got 151 g. How much potassium?',
      );
      expect(last().text, contains('USDA FDC 169330'));
      expect(last().text, contains('Potassium ≈ 490.75 mg'));
      await chat.send('How much potassium is in my raw banana?');
      expect(last().weightRequest?.food, 'banana');
      await chat.send('I weighed it and got 135g.');
      expect(last().text, contains('Potassium ≈ 483.3 mg'));
      await chat.send('Sorry, 125g.');
      expect(last().text, contains('Potassium ≈ 447.5 mg'));
      for (final message in [
        'I weighed it and got 153g with the bowl.',
        'Sorry, 120 g or maybe 130 g.',
        'I weighed it and got about 121 grams.',
        'I weighed my pear and apple, 207g. How much potassium?',
        'I weighed my banana and got 149g with the peel. How much potassium?',
        'I weighed the cooked spinach, 120g. How much potassium?',
      ]) {
        await chat.send(message);
        expect(last().portion, isNull, reason: message);
        expect(last().text, isNot(contains('USDA FDC')), reason: message);
      }
      expect(requests, isEmpty);
      expect(used(), 0);
    },
  );

  test('sodium keeps milligrams across weight and language changes', () async {
    await setup();
    await chat.send('Sodium in 150 g spinach?');
    expect(last().text, contains('Sodium ≈ 118.5 mg'));
    await chat.send('And 200g?');
    expect(last().text, contains('Sodium ≈ 158 mg'));
    await chat.send('الصوديوم والبروتين في ١٠٠ غ تفاح؟');
    expect(last().text, contains('صوديوم ≈ 1 ملغ'));
    expect(last().text, contains('بروتين ≈ 0.26 غ'));
    await chat.send('¿Sodio en 150 g de manzana?');
    expect(last().text, contains('Sodio ≈ 1.5 mg'));
    await chat.send('والصوديوم؟');
    expect(last().text, contains('صوديوم ≈ 1.5 ملغ'));
    expect(requests, isEmpty);
    expect(used(), 0);
  });

  test(
    'missing nutrient data never returns a partial nutrition answer',
    () async {
      await setup();
      for (final question in [
        'Fiber and protein in 100 g of purslane',
        'How much protein and salt are in 100 g of apple?',
        'Sodium and fiber in 100 g purslane',
        'كم ملح في ١٠٠ غ تفاح؟',
        'كم حديد في ١٠٠ غ مانغا؟',
        '¿Sal en 150 g de manzana?',
        'And calcium?',
      ]) {
        await chat.send('Calories in 100g apple');
        await chat.send(question);
        expect(last().local, isTrue, reason: question);
        expect(last().portion, isNull);
        expect(last().text, isNot(contains('USDA')));
        expect(last().text, isNot(contains('5000')));
      }
      expect(requests, isEmpty);
      expect(used(), 0);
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
