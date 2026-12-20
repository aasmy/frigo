import '../../core/models/enums.dart';
import '../../core/models/inventory_item.dart';
import '../../core/services/recipes/ingredients.dart';

/// Read only saved lots. A missing entry never proves a food has run out.
class StockQuestion {
  const StockQuestion._(this.food, this.location);
  final String food;
  final StorageLocation? location;

  static final _place = RegExp(
    r' (?:in|on) (?:(?:the|our|my) )?(fridge|refrigerator|pantry|cupboard|freezer|counter|kitchen)$',
  );
  static final _asks = [
    RegExp(
      r"^(?:do (?:i|we) (?:still )?have|have (?:i|we) (?:still )?got|"
      r"(?:i've|we've) got|(?:is|are) there) (?:still )?(?:any |some )?(.+?)"
      r"(?: left| remaining| in stock)?$",
    ),
    RegExp(
      r'^how (?:much|many) (.+?) (?:do (?:i|we) (?:still )?have|(?:is|are) (?:still )?(?:there|left|remaining))(?: left)?$',
    ),
    RegExp(r'^(?:(?:is|are) (?:any )?|any )(.+?) (?:left|remaining|in stock)$'),
    RegExp(
      r'^(?:check|search|look in) (?:my |the |our )?(?:kitchen|inventory) for (.+)$',
    ),
  ];
  static final _otherIntent = RegExp(
    r'\b(?:and|or|but|with|without|for|to|that|which|what|enough|safe|unsafe|bad|'
    r'expired?|expires|edible|spoiled|moldy|smells?|allergic|out|since|overnight|'
    r'poisoning|diabetes|intolerance|symptoms?|blood|pressure|fever|infection|'
    r'sick|pain|nausea|reaction|risk|problem|substitute|replacement|way|difference|'
    r'days?|hours?|weeks?|left|calories?|protein|carbs?|sodium|fat|fiber|grams?|'
    r'nutrition|recipe|shopping|list|can|should|would|i|we|it|there|any|in|on|at)\b',
  );

  static StockQuestion? parse(String question) {
    if (question.length > 160) return null;
    var text = question
        .trim()
        .toLowerCase()
        .replaceAll('’', "'")
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceFirst(RegExp(r'[?.!]+$'), '')
        .replaceFirst(
          RegExp(
            r"^(?:please |(?:can|could) you (?:check|see) (?:if|whether) )",
          ),
          '',
        )
        .replaceFirst(RegExp(r'(?: at home| right now| please)$'), '');
    final place = _place.firstMatch(text);
    if (place != null) {
      text = text.substring(0, place.start);
      if (RegExp(r'^(?:is|are) (?!there )').hasMatch(text) &&
          !RegExp(r' (?:left|remaining|in stock)$').hasMatch(text)) {
        text = text.replaceFirst(RegExp(r'^(?:is|are) '), 'is there ');
      }
    }
    final location = switch (place?[1]) {
      'fridge' || 'refrigerator' => StorageLocation.fridge,
      'freezer' => StorageLocation.freezer,
      'pantry' || 'cupboard' => StorageLocation.pantry,
      'counter' => StorageLocation.counter,
      _ => null,
    };
    for (final pattern in _asks) {
      final food = pattern.firstMatch(text)?[1];
      if (food != null &&
          RegExp(r'^[a-z-]+(?: [a-z-]+){0,4}$').hasMatch(food) &&
          !_otherIntent.hasMatch(food)) {
        return StockQuestion._(food, location);
      }
    }
    return null;
  }

  static String _key(String name) => switch (shoppingKey(name)) {
    'scallion' || 'scallions' || 'green onions' => 'green onion',
    'ginger root' => 'ginger',
    final key => key,
  };

  String answer(List<InventoryItem> items) {
    final key = _key(food);
    final lots = items.where(
      (item) =>
          (location == null || item.storageLocation == location) &&
          _key(item.displayName) == key &&
          item.quantity.isFinite &&
          item.quantity > 0,
    );
    if (lots.isEmpty) {
      final where = location == null
          ? ''
          : ' in the ${location!.label.toLowerCase()}';
      return 'I couldn’t find a saved quantity for that item$where. Check Kitchen for a different name or location.';
    }
    final lines = <String>['Saved in Kitchen'];
    for (final lot in lots.take(6)) {
      final past = lot.status == FreshnessStatus.expired ? ' · past date' : '';
      lines.add(
        '${lot.displayName} · ${lot.quantityLabel} · ${lot.storageLocation.label}$past',
      );
    }
    if (lots.length > 6) lines.add('See Kitchen for the remaining entries.');
    return lines.join('\n');
  }
}
