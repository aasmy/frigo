import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/core/models/enums.dart';
import 'package:pantry_ai/core/services/ai/food_knowledge_base.dart';
import 'package:pantry_ai/core/services/ai/mock_ai_service.dart';
import 'package:pantry_ai/core/services/ai/receipt_parser.dart';
import 'package:pantry_ai/features/inventory/item_draft.dart';

void main() {
  test(
    'whole fruit gets the same refrigerated estimate after scanning or typing',
    () async {
      final service = MockAiService(latency: Duration.zero);
      final today = DateTime(2026, 12, 29);
      for (final (days, names) in [
        (3, ['apricot', 'apricots']),
        (2, ['blackberry', 'blackberries']),
        (7, ['cranberry', 'cranberries']),
        (2, ['raspberry', 'raspberries']),
        (2, ['cherry', 'cherries']),
        (14, ['grapefruit', 'grapefruits']),
        (6, ['kiwi', 'kiwis', 'kiwifruit']),
        (6, ['green kiwi', 'green kiwifruit']),
        (5, ['nectarine', 'nectarines']),
        (5, ['pear', 'pears']),
        (2, ['peach', 'peaches']),
        (2, ['yellow peach', 'yellow peaches']),
        (5, ['pineapple', 'pineapples']),
        (5, ['plum', 'plums']),
        (7, ['watermelon', 'watermelons']),
      ]) {
        for (final name in names) {
          final draft = ItemDraft(null)..rename(name);
          expect(draft.category, FoodCategory.produce, reason: name);
          expect(draft.storage, StorageLocation.fridge, reason: name);
          expect(
            draft.estimate(today),
            DateTime(2026, 12, 29 + days),
            reason: name,
          );
          final row = ReceiptParser()
              .parse('GROCERY\n${name.toUpperCase()} 1.25\nTOTAL 1.25')
              .items
              .single;
          expect(row.quantityKnown, isFalse, reason: name);
          expect(row.category, draft.category, reason: name);
          expect(row.effectiveStorage, draft.storage, reason: name);
          final estimate = await service.estimateShelfLife(
            productName: row.normalizedName,
            category: row.category,
            storage: row.effectiveStorage,
            purchaseDate: today,
          );
          expect(estimate.estimatedDays, days, reason: name);
        }
      }
    },
  );

  test('fruit sizes do not turn packaged products into fresh fruit', () {
    final item = ReceiptParser()
        .parse('MARKET\nORGANIC APRICOTS 250G 1.55\nTOTAL 1.55')
        .items
        .single;
    expect(item.category, FoodCategory.produce);
    expect(item.quantityLabel, '250 g');
    for (final label in [
      'dried apricots',
      'canned pineapple',
      'peach jam',
      'pear juice',
      'prickly pear',
      'cherry tomatoes',
      'frozen cherries',
    ]) {
      final entry = FoodKnowledgeBase.recognise(label.split(' '))?.entry;
      expect(
        entry?.name,
        isNot(isIn(['Apricots', 'Pineapple', 'Peaches', 'Pears', 'Cherries'])),
        reason: label,
      );
    }
  });
}
