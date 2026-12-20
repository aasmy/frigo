import '../../core/models/enums.dart';
import '../../core/models/inventory_item.dart';
import '../../core/models/shopping_list_item.dart';
import '../../core/services/recipes/ingredients.dart';
import '../../core/utils/formatting.dart';

/// Read only saved lots. A missing entry never proves a food has run out.
class StockQuestion {
  const StockQuestion._(this.food, this.location);
  final String? food;
  final StorageLocation? location;

  static final _place = RegExp(
    r' (?:in|on) (?:(?:the|our|my) )?(fridge|refrigerator|pantry|cupboard|freezer|counter|kitchen)$',
  );
  static final _asks = [
    RegExp(
      r'^(?:(?:are we|am i) (?:all )?|(?:did|have) (?:i|we) run )out of (.+)$',
    ),
    RegExp(
      r'^where (?:(?:did )?(?:i|we) (?:put|store|keep)|is|are) (?:the |my |our )?(.+?)(?: stored)?$',
    ),
    RegExp(
      r'^do (?:we|i) need (?:more )?(.+?) or do (?:we|i) (?:still )?have (?:any|some)(?: left)?$',
    ),
    RegExp(
      r"^(?:do (?:i|we) (?:still )?have|have (?:i|we) (?:still )?got|"
      r"(?:i've|we've) got|(?:is|are) there) (?:still )?(?:any |some )?(.+?)"
      r"(?: left| remaining| in stock)?$",
    ),
    RegExp(
      r'^how (?:much|many) (.+?) (?:do (?:i|we) (?:still )?have|have (?:i|we) got|(?:is|are) (?:still )?(?:there|left|remaining))(?: left)?$',
    ),
    RegExp(r'^(?:(?:is|are) (?:any )?|any )(.+?) (?:left|remaining|in stock)$'),
    RegExp(
      r'^(?:check|search|look in) (?:my |the |our )?(?:kitchen|inventory) for (.+)$',
    ),
  ];
  static final _contents = RegExp(
    r"^(?:what(?:'s| is)(?: still)?(?: left)?|what do (?:we|i) (?:still )?have(?: left)?|what have (?:we|i) got|show (?:me )?what(?:'s| is)|(?:is there )?anything(?: left)?)$",
  );
  static final _otherIntent = RegExp(
    r'\b(?:and|or|but|with|without|for|to|that|which|what|enough|safe|unsafe|bad|'
    r'expired?|expires|edible|spoiled|moldy|smells?|allergic|out|since|overnight|'
    r'poisoning|diabetes|intolerance|symptoms?|blood|pressure|fever|infection|'
    r'sick|pain|nausea|reaction|risk|problem|substitute|replacement|way|difference|'
    r'days?|hours?|weeks?|left|calories?|protein|carbs?|sodium|fat|fiber|grams?|'
    r'nutrition|recipe|shopping|list|can|should|would|i|we|it|there|any|in|on|at|'
    r'from|buy|more|need|stored|expiration|expiry|date|eat|cook|medicine|medication)\b',
  );

  static bool _validFood(String food) =>
      RegExp(r'^[a-z-]+(?: [a-z-]+){0,4}$').hasMatch(food) &&
      !_otherIntent.hasMatch(food);

  static StockQuestion? parse(String question) {
    if (question.length > 160) return null;
    var text = _clean(question)
        .replaceFirst(RegExp(r'^please '), '')
        .replaceFirstMapped(
          RegExp(
            r'^(?:can|could|would) you (?:check|see) (?:if|whether) (i|we) (?:still )?have ',
          ),
          (m) => 'do ${m[1]} have ',
        )
        .replaceFirst(
          RegExp(r"^(?:can|could|would) you (?:check|see) (?:if|whether) "),
          '',
        )
        .replaceFirst(RegExp(r' (?:right now|now|today)$'), '')
        .replaceFirst(RegExp(r' (?:at home|at all|on hand)$'), '');
    final place = _place.firstMatch(text);
    final location = switch (place?[1]) {
      'fridge' || 'refrigerator' => StorageLocation.fridge,
      'freezer' => StorageLocation.freezer,
      'pantry' || 'cupboard' => StorageLocation.pantry,
      'counter' => StorageLocation.counter,
      _ => null,
    };
    if (place != null) {
      text = text.substring(0, place.start);
      if (_contents.hasMatch(text)) return StockQuestion._(null, location);
      if (RegExp(r'^how (?:much|many) .+ (?:is|are)$').hasMatch(text)) {
        text = '$text there';
      }
      text = text.replaceFirst(RegExp(r'^any (?:more )?'), 'is there any ');
      if (RegExp(r'^(?:is|are) (?!there )').hasMatch(text) &&
          !RegExp(r' (?:left|remaining|in stock)$').hasMatch(text)) {
        text = text.replaceFirst(RegExp(r'^(?:is|are) '), 'is there ');
      }
    }
    for (final pattern in _asks) {
      final food = pattern.firstMatch(text)?[1];
      if (food != null && _validFood(food)) {
        return StockQuestion._(food, location);
      }
    }
    return null;
  }

  static String _key(String name) => switch (shoppingKey(name)) {
    'scallion' || 'scallions' || 'green onions' => 'green onion',
    'ginger root' || 'fresh ginger' => 'ginger',
    final key => key,
  };

  // A named variety can answer a general question. Keep the reverse strict
  // and always display the original name, unit and source of the record.
  static bool _matches(String saved, String requested) =>
      _key(saved) == requested ||
      suppliedIngredients(saved).contains(requested);

  String answer(List<InventoryItem> items) {
    final key = food == null ? null : _key(food!);
    final lots = items.where(
      (item) =>
          (location == null || item.storageLocation == location) &&
          (key == null || _matches(item.displayName, key)) &&
          item.quantity.isFinite &&
          item.quantity > 0,
    );
    if (lots.isEmpty) {
      final where = location == null
          ? ''
          : ' in the ${location!.label.toLowerCase()}';
      if (key == null) return 'I couldn’t find any saved groceries$where.';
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

String _clean(String question) => question
    .trim()
    .toLowerCase()
    .replaceAll('’', "'")
    .replaceAll(RegExp(r'\s+'), ' ')
    .replaceFirst(RegExp(r'[?.!]+$'), '')
    .replaceFirst(RegExp(r',? please$'), '')
    .replaceFirst(
      RegExp(
        r'^(?:can|could|would) you (?:please )?(?:tell me (?=where |what |when )|(?=show |read |search |look |check (?:the|my|our) ))',
      ),
      '',
    );

final _dates = [
  RegExp(r'^when (?:does|do|will) (?:my |our |the )?(.+?) expire$'),
  RegExp(r'^when (?:is|are) (?:my |our |the )?(.+?) (?:due|going) to expire$'),
  RegExp(
    r"^(?:what is|what's|when is|when's) (?:the )?(?:saved )?(?:(?:expiry|expiration|use[- ]by|best before) )?date (?:on|for|of) (?:my |our |the )?(.+)$",
  ),
  RegExp(
    r'^(?:what|which) (?:expiry |expiration )?date did i (?:save|enter|log) for (?:my |the )?(.+)$',
  ),
];

/// Dates describe the saved source only. They never establish safety.
String? savedDateAnswer(String question, List<InventoryItem> Function() items) {
  if (question.length > 160) return null;
  final text = _clean(question);
  for (final pattern in _dates) {
    final food = pattern.firstMatch(text)?[1];
    if (food == null || !StockQuestion._validFood(food)) continue;
    final key = StockQuestion._key(food);
    final matches = items().where(
      (lot) =>
          StockQuestion._matches(lot.displayName, key) &&
          lot.quantity.isFinite &&
          lot.quantity > 0,
    );
    if (matches.isEmpty) {
      return 'I couldn’t find a saved date for that item. Check the name in Kitchen.';
    }
    final lines = <String>[];
    for (final lot in matches.take(6)) {
      final date = lot.trackedDate;
      final source = lot.packageDate != null
          ? 'Package date'
          : 'Estimated date';
      final details = date == null
          ? 'No saved date'
          : '$source · ${Fmt.date(date)}';
      lines.add('${lot.displayName} · ${lot.storageLocation.label}\n$details');
    }
    if (matches.length > 6) {
      lines.add('Open Kitchen for the remaining entries.');
    }
    lines.add('A date alone can’t tell you whether food is safe to eat.');
    return lines.join('\n\n');
  }
  return null;
}

final _showShopping = RegExp(
  r"^(?:(?:what(?:'s| is) (?:still |left )?on|anything (?:left )?on|(?:show|read)(?: me)?) (?:my |the |our )?(?:(?:grocery|shopping) )?list|"
  r"(?:what(?: else)?|(?:which|what) groceries) do (?:i|we) (?:still )?need"
  r"(?: to (?:buy|get|pick up)| from (?:the )?(?:store|shop|supermarket))|"
  r"what(?:'s| is) (?:there |still )?left to (?:buy|get|pick up))$",
);
final _checkShopping = RegExp(
  r'^(?:(?:is|are) (?:there )?(?:any )?|do (?:i|we) (?:already )?have )'
  r'(.+?) (?:still |already )?on (?:my |the |our )?(?:(?:grocery|shopping) )?list(?: already)?$',
);
final _needToBuy = RegExp(
  r'^do (?:we|i) (?:still )?need to (?:buy|pick up|get) (?:any |more )?(.+)$',
);

String? shoppingAnswer(
  String question,
  List<ShoppingListItem> Function() readOpen,
) {
  if (question.length > 160) return null;
  final text = _clean(
    question,
  ).replaceFirst(RegExp(r' (?:for today|today|right now)$'), '');
  final food =
      _checkShopping.firstMatch(text)?[1] ?? _needToBuy.firstMatch(text)?[1];
  if (food == null && !_showShopping.hasMatch(text)) return null;
  if (food != null && !StockQuestion._validFood(food)) return null;
  final open = readOpen();
  final matches = food == null
      ? open
      : open.where(
          (it) => StockQuestion._matches(it.name, StockQuestion._key(food)),
        );
  if (matches.isEmpty) {
    return food == null
        ? 'There’s nothing left to check off on your shopping list.'
        : 'I don’t see that item on your open shopping list.';
  }
  return [
    'Still on your shopping list',
    for (final row in matches.take(10))
      row.quantityLabel == null
          ? row.name
          : '${row.name} · ${row.quantityLabel}',
    if (matches.length > 10) 'See Shopping for the remaining items.',
  ].join('\n');
}
