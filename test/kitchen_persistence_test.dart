import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/core/models/enums.dart';
import 'package:pantry_ai/core/models/receipt.dart';
import 'package:pantry_ai/core/models/receipt_item.dart';
import 'package:pantry_ai/core/models/user_preferences.dart';
import 'package:pantry_ai/core/providers/service_providers.dart';
import 'package:pantry_ai/core/repositories/inventory_repository.dart';
import 'package:pantry_ai/core/repositories/preferences_repository.dart';
import 'package:pantry_ai/core/repositories/recipe_repository.dart';
import 'package:pantry_ai/core/services/local_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
    'reopening the kitchen preserves receipt amounts and food preferences',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      ProviderContainer open() => ProviderContainer(
        overrides: [localStoreProvider.overrideWithValue(LocalStore(prefs))],
      );
      final original = open();
      final now = DateTime.now();
      const row = ReceiptItem(
        id: 'produce',
        rawName: 'BANANAS',
        normalizedName: 'Bananas',
        category: FoodCategory.produce,
        quantity: 1,
        quantityKnown: false,
        unit: 'bunch',
        isFood: true,
        confidence: 1,
      );
      final inventory = original.read(inventoryProvider.notifier);
      await inventory.addFromReceipt(
        Receipt(
          id: 'first',
          merchant: 'Market',
          purchaseDate: now,
          createdAt: now,
          items: [row, row.copyWith(quantity: 1), row.copyWith(quantity: 2)],
        ),
      );
      final saved = original.read(inventoryProvider);
      expect(saved, hasLength(3));
      inventory.removeItem(saved.singleWhere((item) => item.quantity == 2).id);
      original
          .read(preferencesProvider.notifier)
          .update(
            (p) => p.copyWith(
              diet: DietPreference.vegan,
              maxCookingTime: MaxCookingTime.under15,
            ),
          );
      original.dispose();
      await prefs.reload();

      final next = open();
      addTearDown(next.dispose);
      final lots = next.read(inventoryProvider);
      expect(lots, hasLength(2));
      expect(lots.every((item) => item.receiptId == 'first'), isTrue);
      expect(lots.where((item) => !item.quantityKnown), hasLength(1));
      expect(lots.singleWhere((item) => item.quantityKnown).quantity, 1);
      final choices = next.read(preferencesProvider);
      expect(choices.diet, DietPreference.vegan);
      expect(choices.maxCookingTime, MaxCookingTime.under15);
      expect(choices.expiryNotifications, isFalse);
      expect(choices.dailyCookIdea, isFalse);
      expect(
        next
            .read(kitchenChatMealsProvider(true))
            .where((r) => r.id == 'local-greek-yogurt-breakfast-bowl'),
        isEmpty,
      );
    },
  );
}
