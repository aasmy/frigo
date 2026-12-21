import '../../core/models/enums.dart';
import '../../core/models/inventory_item.dart';
import '../../core/models/shopping_list_item.dart';
import '../../core/services/recipes/ingredients.dart';
import '../../core/utils/formatting.dart';
import 'english_request.dart';
import 'english_stock.dart';
import 'shopping_question.dart';
import 'stock_group.dart';

enum _AmountCheck { grams, enough }

/// Read only saved lots. A missing entry never proves a food has run out.
class StockQuestion {
  const StockQuestion._(
    this.food,
    this.location, {
    this._pair = const [],
    this._alongside,
    this._amount,
    this._group,
  });

  static String? example(List<InventoryItem> items) {
    String? first;
    for (final item in items) {
      if (!item.quantity.isFinite ||
          item.quantity <= 0 ||
          item.status == FreshnessStatus.expired) {
        continue;
      }
      if (first != null && item.status != FreshnessStatus.useSoon) continue;
      final food = catalogShoppingName(item.displayName);
      if (food == null || food.length > 26) continue;
      final question = 'Where did I put the $food?';
      final parsed = parse(question);
      if (parsed == null ||
          parsed.food == null ||
          !parsed._lots([item]).contains(item)) {
        continue;
      }
      if (item.status == FreshnessStatus.useSoon) return question;
      first ??= question;
    }
    return first;
  }

  final String? food;
  final StorageLocation? location;
  final List<String> _pair;
  final String? _alongside;
  final _AmountCheck? _amount;
  final StockGroup? _group;

  static final _enough = RegExp(
    r'^(?:do (?:i|we) have|have (?:i|we) got|is there|are there) enough (.+?)(?: left)?$',
  );
  static final _runOut = RegExp(
    r',? or (?:(?:did|have) (?:we|i) run out|(?:are we|am i) out|did (?:we|i) use (?:it|them) up)$',
  );

  // A pair has no single subject for a later date, recipe or list question.
  StockQuestion? get followUp => _pair.isEmpty ? this : null;

  static const _placeName =
      r' (?:(?:the|our|my|that|this) )?(fridge|refrigerator|pantry|cupboard|freezer|counter|kitchen)';
  static const _shelf = _placeName + r'$';
  static final _place = RegExp(' (?:in|on)$_shelf');
  static final _searchPlace = RegExp(
    r'^(?:(?:(?:can|could|would) you|(?:can|could|may) (?:i|we)) (?:please )?)?(?:check|search|look in)'
    '$_placeName'
    r' for (?:some |any )?(.+)$',
  );
  static StorageLocation? _location(String? shelf) => switch (shelf) {
    'fridge' || 'refrigerator' => StorageLocation.fridge,
    'freezer' => StorageLocation.freezer,
    'pantry' || 'cupboard' => StorageLocation.pantry,
    'counter' => StorageLocation.counter,
    _ => null,
  };
  static final _sameFood = RegExp(
    r'^how (?:much|many) (?:of )?(?:it|them|that|those) (?:(?:do )?(?:i|we) (?:still )?have|(?:is|are)(?: left)?)$|'
    r'^(?:(?:is|are) (?:there )?|(?:do (?:we|i) have|(?:did|have) (?:we|i) (?:put|stored?|got|kept)) )'
    r'(?:(?:any|some)(?: more)?(?: of (?:it|them|that|those))?|it|them|that|those)(?: left)?$',
  );
  static final _whereSaved = RegExp(
    r'^(?:(?:which|what) (?:shelf|location) did (?:i|we) (?:save|put|store) (?:it|them|those) (?:in|on)|'
    r'where (?:in (?:my|our|the) kitchen )?(?:did|have) (?:i|we) (?:saved?|put|stored?|keep|kept) (?:it|them|those))$',
  );
  static final _tryingToFind = RegExp(
    r"^(?:i|we)(?: can['’]?t find| cannot find|['’]m trying to find|['’]re trying to find|['’]m looking for|['’]re looking for) "
    r"(.+?)[.,] (?:is it|are they) (?:in|on)"
    '$_shelf',
  );
  static final _findItem = RegExp(
    r'^(?:i|we) (?:need|want) (?:some )?(.+?)[.,] where (?:did|do) (?:i|we) (?:put|store|keep) (?:it|them)$',
  );
  static final _stored = RegExp(
    r'^(?:did (?:i|we) (?:store|put|keep)|have (?:i|we) (?:stored|put|kept)) '
    r'(?:(?:any|some) of |any |some )?(?:that |this |those |these )?(.+)$',
  );
  static final _withinShelf = RegExp(
    r'^(?:does (?:that|it)|do (?:any of )?(?:those|these|them)) (?:include|contain) (?:any )?(.+)$',
  );
  static final _shelfIntro = RegExp(
    r"^(?:i'm|we're|i am|we are) (?:checking|looking in)"
    '$_placeName'
    r'[,.] ((?:is|are) there .+|(?:do|have) (?:i|we) .+|how (?:much|many) .+)$',
  );
  static final _shelfContents = RegExp(
    r'^(?:(?:show|list|read)(?: me)?|(?:can|could|may) (?:i|we) see)(?: the contents of)?'
    '$_placeName'
    r'(?: contents)?$',
  );
  static final _asks = [
    RegExp(
      r'^(?:which|what) (?:shelf|location) did (?:i|we) (?:save|put|store) (.+?) (?:in|on)$',
    ),
    RegExp(
      r'^(?:(?:are we|am i) (?:all )?|(?:did|have) (?:i|we) run )out of (.+)$',
    ),
    RegExp(
      r'^where (?:(?:did |do |have )?(?:i|we) (?:currently )?(?:put|store|keep|stored|kept)|is|are) (?:the |my |our )?(.+?)(?: stored| kept)?$',
    ),
    RegExp(
      r'^do (?:we|i) need (?:to (?:buy|get|pick up) )?(?:more )?(.+?) or '
      r'(?:do (?:we|i) (?:still )?have|have (?:we|i) (?:still )?got) (?:any|some)(?: left)?$',
    ),
    RegExp(
      r"^(?:do (?:i|we) (?:(?:actually|still|already|also) )?have|have (?:i|we) (?:(?:also|still|already) )?got|"
      r"(?:i've|we've) got|(?:is|are) there) (?:still )?(?:any |some )?(.+?)"
      r"(?: left| remaining| in stock)?$",
    ),
    RegExp(
      r"^how (?:much|many) (.+?) (?:(?:do )?(?:i|we) (?:(?:already|still|actually) )?have|have (?:i|we) (?:(?:still|actually) )?got|(?:i|we)'ve got|can you (?:see|find)|(?:is|are) (?:still )?(?:there|left|remaining))(?: left)?$",
    ),
    RegExp(
      r'^(?:(?:what|how) about )?(?:(?:those|these|the) )?([a-z -]+), (?:have (?:i|we) got|do (?:i|we) have) (?:any|some)(?: left)?$',
    ),
    RegExp(
      r'^(?:(?:and|what about|how about) )?(?:the |my |our )?([a-z -]+), how (?:much|many) (?:do (?:i|we) have|(?:is|are) left)$',
    ),
    RegExp(r'^(?:(?:is|are) (?:any )?|any )(.+?) (?:left|remaining|in stock)$'),
    RegExp(
      r'^(?:check|search|look in) (?:my |the |our )?(?:kitchen|inventory) for (.+)$',
    ),
  ];
  static final _contents = RegExp(
    r"^(?:what(?:'s| is)(?: still)?(?: left)?|what else is|what do (?:we|i) (?:still )?have(?: left)?|what have (?:we|i) (?:still )?got|show (?:me )?what(?:'s| is)|"
    r"(?:(?:can|could|may) (?:i|we) see|show(?: me)?|list) (?:a list of )?everything|(?:is there )?anything(?: left)?)$",
  );
  static final _otherIntent = RegExp(
    r'\b(?:and|or|but|with|without|for|to|that|which|what|enough|safe|unsafe|bad|'
    r'expired?|expires|edible|spoiled|moldy|smells?|allergic|out|since|overnight|'
    r'poisoning|diabetes|intolerance|symptoms?|blood|pressure|fever|infection|'
    r'sick|pain|nausea|reaction|risk|problem|substitute|replacement|way|difference|'
    r'days?|hours?|weeks?|left|calories?|protein|carbs?|sodium|potassium|fat|fiber|grams?|'
    r'nutrition|recipe|shopping|list|can|should|would|i|we|it|there|any|in|on|at|'
    r'from|buy|more|need|stored|expiration|expiry|expiring|due|eat|cook|involved|required|medicine|medication)\b',
  );

  static bool _validFood(String food) =>
      RegExp(r'^[a-z-]+(?: [a-z-]+){0,4}$').hasMatch(food) &&
      !_otherIntent.hasMatch(food);

  // Remove the determiner from a question only. Saved labels and food
  // qualifiers such as "oat" in "the oat milk" remain untouched.
  static final _determiner = RegExp(r'^(?:of )?(?:the|our|my|these|those) ');
  static String? _subject(String? name) => name?.replaceFirst(_determiner, '');

  static StockQuestion? _search(String name, StorageLocation? location) {
    final food = _subject(name)!;
    if (_validFood(food)) return StockQuestion._(food, location);
    final whole = food.replaceFirst(RegExp(r'^both '), '');
    final parts = whole.split(' and ');
    if (parts.length != 2 || !parts.every(_validFood)) return null;
    return StockQuestion._(whole, location, pair: parts);
  }

  static final _otherShelf = RegExp(
    '^(?:and|(?:and )?(?:how|what) about)(?: (?:in|on))?$_shelf',
  );

  static StockQuestion? parse(String question, {StockQuestion? previous}) {
    if (question.length > 160) return null;
    if (_expiredOverview.hasMatch(_clean(question))) return null;
    previous = previous?.followUp;
    var text = savedStockRequest(_clean(question))
        .replaceFirst(_runOut, '')
        .replaceFirst(RegExp(r'^(?:i|we) just got home[.,] '), '')
        .replaceFirstMapped(
          RegExp(
            r'^(?:is|are) (?:the |my |our )?(?:(?:carton|box|bag|pack) of )?(.+?) (?:still )?listed in (?:my |our |the )?(?:kitchen )?inventory$',
          ),
          (m) => 'do we have ${m[1]}',
        )
        .replaceFirst(RegExp(r'^wait, '), '')
        .replaceFirst(RegExp(r' (?:again|for me|anyway|this time)$'), '')
        .replaceFirst(
          RegExp(r'^what else do (?:i|we) have (?=in |on )'),
          'what else is ',
        )
        .replaceFirstMapped(
          RegExp(r'^where do (?:i|we) have (.+?) (?:stored|kept)$'),
          (m) => 'where is ${m[1]}',
        )
        .replaceFirst(
          RegExp(r'^(?:can|could|would|will) you see (?=where )'),
          '',
        )
        .replaceFirst(
          RegExp(r'^what else is (?:there|stored|kept) (?=in |on )'),
          'what else is ',
        )
        .replaceFirst(
          RegExp(r'^(?:can|could|would) you check for '),
          'do i have ',
        )
        .replaceFirst(RegExp(r'^what (?:amount|quantity) of '), 'how much ')
        .replaceFirst(
          RegExp(
            r'^and (?=(?:are we|am i|do we|do i|is there|are there|how much|how many) )',
          ),
          '',
        )
        .replaceFirstMapped(
          RegExp(
            r"^(?:(?:can|could|would) you (?:please )?)?(?:check|see|tell me) (?:if|whether) (i|we)(?: (?:still )?have|'ve got) ",
          ),
          (m) => 'do ${m[1]} have ',
        )
        .replaceFirstMapped(
          RegExp(
            r"^(?:can|could|would) you (?:check|see) (?:if|whether) (there's (?=any |some ))?",
          ),
          (m) => m[1] == null ? '' : 'is there ',
        )
        .replaceFirstMapped(
          RegExp(
            r' (fridge|refrigerator|freezer|pantry|cupboard|kitchen) (?:to use )?(?:tonight|today)$',
          ),
          (m) => ' ${m[1]}',
        )
        .replaceFirst(
          RegExp(r' (?:right now|now|as of today|today|at the moment)$'),
          '',
        )
        .replaceFirst(RegExp(r' at home (?:yet|then)$'), ' at home')
        .replaceFirstMapped(
          RegExp(r'^how (much|many) (.+?) (?:is|are) at home$'),
          (m) => 'how ${m[1]} ${m[2]} do we have',
        )
        .replaceFirstMapped(
          RegExp(' (in|on)$_placeName (?:already|yet|then)\$'),
          (m) => ' ${m[1]} the ${m[2]}',
        )
        .replaceFirst(
          RegExp(r' (?:(?:here )?at home|at (?:my|our) place|at all|on hand)$'),
          '',
        );
    if (_enough.hasMatch(text)) {
      // A time alone gives no serving requirement. Retain any named shelf.
      text = text.replaceFirst(
        RegExp(
          r' for (?:today|tonight|tomorrow|this (?:evening|morning|afternoon))$',
        ),
        '',
      );
    }
    final find = _findItem.firstMatch(text);
    if (find != null) return _search(find[1]!, null);
    if (_whereSaved.hasMatch(text)) {
      return previous?.food == null
          ? null
          : StockQuestion._(previous!.food, null);
    }
    final looking = _tryingToFind.firstMatch(text);
    if (looking != null) {
      final food = _subject(looking[1])!;
      return _validFood(food)
          ? StockQuestion._(food, _location(looking[2]))
          : null;
    }
    final intro = _shelfIntro.firstMatch(text);
    if (intro != null) {
      if (_place.hasMatch(intro[2]!)) return null;
      text = '${intro[2]} in the ${intro[1]}';
    }
    final contents = _shelfContents.firstMatch(text);
    if (contents != null) return StockQuestion._(null, _location(contents[1]));
    final search = _searchPlace.firstMatch(text);
    if (search != null) {
      return _search(
        search[2]!.replaceFirst(RegExp(r' instead$'), ''),
        _location(search[1]),
      );
    }
    if (previous != null &&
        previous.food == null &&
        previous.location != null) {
      final name = _subject(_withinShelf.firstMatch(text)?[1]);
      if (name != null && _validFood(name)) {
        return StockQuestion._(name, previous.location);
      }
    }
    final other = previous == null
        ? null
        : _otherShelf.firstMatch(
            text.replaceFirst(RegExp(r' (?:instead|then)$'), ''),
          );
    final there =
        text.endsWith(' in there') ||
        RegExp(r'\b(?:have|got|stored|kept|left) there$').hasMatch(text);
    if (there && previous?.location == null) return null;
    if (there) text = text.replaceFirst(RegExp(r' (?:in )?there$'), '');
    if (text.endsWith(' instead')) {
      final shelfRequest = text.substring(0, text.length - ' instead'.length);
      if (_place.hasMatch(shelfRequest)) text = shelfRequest;
    }
    if (previous?.food != null && text.startsWith('what else is ')) {
      text = text.replaceFirst(RegExp(r' with (?:it|them)$'), '');
    }
    final place = _place.firstMatch(text);
    if (there && place != null) return null;
    final shelf = other?[1] ?? place?[1];
    final location = there ? previous!.location : _location(shelf);
    if (other != null) {
      return StockQuestion._(previous!.food, location, group: previous._group);
    }
    if (place != null) {
      text = text
          .substring(0, place.start)
          .replaceFirst(RegExp(r' already$'), '');
    }
    final group = StockGroup.parse(text);
    if (group != null) return StockQuestion._(null, location, group: group);
    if (place != null || there) {
      // Only read a saved location. "Where should I keep it?" is asking
      // for advice and has no explicit shelf to look up.
      if (RegExp(
        r'^(?:is|are|do (?:i|we) have|have (?:i|we) got|how (?:much|many) .+ (?:is|are)) ',
      ).hasMatch(text)) {
        text = text.replaceFirst(RegExp(r' (?:stored|kept|saved)$'), '');
      }
      if (text == 'are they' || _sameFood.hasMatch(text)) {
        return previous?.food == null
            ? null
            : StockQuestion._(previous!.food, location);
      }
      if (text == 'what else is' && previous?.food != null) {
        return StockQuestion._(null, location, alongside: previous!.food);
      }
      if (_contents.hasMatch(text)) return StockQuestion._(null, location);
      if (previous != null && place != null) {
        final item = RegExp(
          r'^(?:and )?(?:what|how) about (.+)$',
        ).firstMatch(text);
        if (item != null) return _search(item[1]!, location);
      }
      final stored = _stored.firstMatch(text);
      if (stored != null) return _search(stored[1]!, location);
      if (RegExp(r'^how (?:much|many) .+ (?:is|are)$').hasMatch(text)) {
        text = '$text there';
      }
      text = text.replaceFirst(RegExp(r'^any (?:more )?'), 'is there any ');
      if (RegExp(r'^(?:is|are) (?!(?:there|we) )').hasMatch(text) &&
          !RegExp(r' (?:left|remaining|in stock)$').hasMatch(text)) {
        text = text.replaceFirst(RegExp(r'^(?:is|are) '), 'is there ');
      }
    }
    final enough = _subject(_enough.firstMatch(text)?[1]);
    if (enough != null && _validFood(enough)) {
      return StockQuestion._(enough, location, amount: _AmountCheck.enough);
    }
    for (final pattern in _asks) {
      final food = pattern.firstMatch(text)?[1];
      if (food != null) {
        if (text.startsWith('how many grams of ') &&
            food.startsWith('grams of ')) {
          final item = _subject(food.substring('grams of '.length))!;
          return _validFood(item)
              ? StockQuestion._(item, location, amount: _AmountCheck.grams)
              : null;
        }
        final result = _search(food, location);
        if (result != null) return result;
      }
    }
    return null;
  }

  static String _key(String name) => switch (shoppingKey(name)) {
    'scallion' ||
    'scallions' ||
    'green onions' ||
    'spring onion' ||
    'spring onions' => 'green onion',
    'ginger root' || 'fresh ginger' => 'ginger',
    final key => key,
  };

  // A named variety can answer a general question. Keep the reverse strict
  // and always display the original name, unit and source of the record.
  static bool _matches(String saved, String requested) =>
      _key(saved) == requested ||
      suppliedIngredients(saved).contains(requested);

  Iterable<InventoryItem> _lots(List<InventoryItem> items) {
    final key = food == null ? null : _key(food!);
    return items.where(
      (item) =>
          (location == null || item.storageLocation == location) &&
          (_group?.includes(item) ?? true) &&
          (key == null || _matches(item.displayName, key)) &&
          item.quantity.isFinite &&
          item.quantity > 0,
    );
  }

  // A pronoun can refer to one named food, never a whole shelf. Check
  // again after any edits and keep separate varieties unambiguous.
  String? recipeSubject(List<InventoryItem> items) {
    if (food == null) return null;
    final names = <String>{};
    for (final lot in _lots(items)) {
      if (lot.status == FreshnessStatus.expired) return null;
      names.add(_key(lot.displayName));
      if (names.length > 1) return null;
    }
    return names.isEmpty ? null : _key(food!);
  }

  String answer(List<InventoryItem> items) {
    final excluded = _alongside;
    if (excluded != null) {
      final key = _key(excluded);
      final others = items
          .where((item) => !_matches(item.displayName, key))
          .toList();
      if (_lots(others).isEmpty) {
        return 'I couldn’t find any other saved groceries there.';
      }
      return _describe(others);
    }
    // A package count cannot establish a mass. Keep each saved unit and
    // direct the user to the scale if a weight is missing.
    if (_amount == _AmountCheck.enough && _lots(items).isNotEmpty) {
      return '${_describe(items)}\n\nI can’t confirm that’s enough. Compare the saved amount with what you need.';
    }
    if (_amount == _AmountCheck.grams &&
        _lots(items).any((lot) => lot.unit != 'g')) {
      return 'I don’t have a gram weight for every entry. Weigh the food to check.\n\n${_describe(items)}';
    }
    if (_pair.isNotEmpty) {
      // A saved product such as "mac and cheese" takes precedence, even
      // when its only lot is outside the shelf being checked.
      if (items.any((item) => _key(item.displayName) == _key(food!))) {
        return _describe(items);
      }
      return _pair
          .map((part) {
            final subject = _subject(part)!;
            final item = StockQuestion._(subject, location);
            return item._describe(items, inPair: true);
          })
          .join('\n\n');
    }
    return _describe(items);
  }

  String _describe(List<InventoryItem> items, {bool inPair = false}) {
    final lots = _lots(items).take(7).toList();
    if (lots.isEmpty) {
      final where = switch (location) {
        null => '',
        StorageLocation.counter => ' on the counter',
        final place => ' in the ${place.label.toLowerCase()}',
      };
      if (_group != null) return '${_group.empty}$where.';
      if (food == null) return 'I couldn’t find any saved groceries$where.';
      if (inPair) return 'I couldn’t find a saved quantity for $food$where.';
      return 'I couldn’t find a saved quantity for that item$where. Check Kitchen for a different name or location.';
    }
    if (food != null && lots.length > 1) {
      final details = _dateDetails(lots, showAmounts: true);
      return inPair ? details : 'Saved in Kitchen\n$details';
    }
    final lines = <String>[if (!inPair) _group?.heading ?? 'Saved in Kitchen'];
    for (final lot in lots.take(6)) {
      final past = lot.status == FreshnessStatus.expired ? ' · past date' : '';
      lines.add(
        '${lot.displayName} · ${lot.quantityLabel} · ${lot.storageLocation.label}$past',
      );
    }
    if (lots.length > 6) lines.add('See Kitchen for the remaining entries.');
    return lines.join('\n');
  }

  // A named food and optional shelf are the whole context. Always fetch
  // quantities and dates again in case the user edited or removed a lot.
  static StockQuestion? forDate(String question, {StockQuestion? previous}) {
    if (question.length > 160) return null;
    previous = previous?.followUp;
    final text = _clean(question)
        .replaceFirst(_dateIntro, '')
        .replaceFirstMapped(
          RegExp(
            r"^(?:what(?:'s| is) the date on the (?:package|carton|label)|what date does the (?:package|carton|label) say) for (?:the |those |these )?(.+)$",
          ),
          (m) => 'when do ${m[1]} expire',
        )
        .replaceFirst(
          RegExp(r'^(?:i want to check |(?:can|could|would) you check if )'),
          '',
        )
        .replaceFirst(RegExp(r' in the app$'), '')
        .replaceFirst(RegExp(r'^and '), '')
        .replaceFirst(
          RegExp(
            r' according to (?:the date on )?(?:the |my |our )?(?:label|package|carton|pack|bag|box)$',
          ),
          '',
        )
        .replaceFirstMapped(
          RegExp(
            r"^(?:(?:can|could|would) you )?(?:check|see) (?:if|whether) (we|i)(?:'ve| have) ",
          ),
          (m) => 'have ${m[1]} ',
        )
        .replaceFirst(RegExp(r' (?:again|yet|anywhere)$'), '')
        .replaceFirst(
          RegExp(
            r'^(?:(?:(?:can|could|would) you )?(?:check|tell me)|do (?:we|you) know) (?=when )',
          ),
          '',
        );
    final linked = _dateLocation.firstMatch(text);
    if (linked != null) {
      return _validFood(linked[1]!)
          ? StockQuestion._(linked[1], _location(linked[2]))
          : null;
    }
    if (_dateSource.hasMatch(text)) {
      return previous?.food == null ? null : previous;
    }
    for (final pattern in _dates) {
      var name = pattern
          .firstMatch(text)?[1]
          ?.replaceFirst(
            RegExp(r'^(?:carton|pack|bottle|bag|box|jar) of '),
            '',
          );
      if (name == null) continue;
      final refersBack = RegExp(r'^(?:this|that|those|these) ').hasMatch(name);
      final place = _place.firstMatch(name);
      if (place != null) name = name.substring(0, place.start);
      name = _subject(name)!
          .replaceFirst(RegExp(r'^(?:this|that) '), '')
          .replaceFirst(
            RegExp(r' (?:carton|pack|package|bottle|bag|box|jar)$'),
            '',
          );
      if (const {
        'it',
        'they',
        'them',
        'that',
        'those',
        'carton',
        'box',
        'package',
        'pack',
        'bottle',
        'bag',
        'jar',
      }.contains(name)) {
        if (previous?.food == null) return null;
        return place == null
            ? previous
            : StockQuestion._(previous!.food, _location(place[1]));
      }
      final prefix = RegExp(
        r'^(fridge|refrigerator|pantry|cupboard|freezer|counter) ',
      ).firstMatch(name);
      if (prefix != null) {
        if (place != null && _location(prefix[1]) != _location(place[1])) {
          return null;
        }
        name = name.substring(prefix.end);
      }
      if (_validFood(name)) {
        // "These eggs" keeps the shelf of the eggs just checked. A new
        // food or an explicitly named shelf starts a new lookup.
        if (refersBack &&
            prefix == null &&
            place == null &&
            previous?.food != null &&
            _key(name) == _key(previous!.food!)) {
          return previous;
        }
        return StockQuestion._(name, _location(prefix?[1] ?? place?[1]));
      }
    }
    return null;
  }

  String dates(List<InventoryItem> items, {bool earliest = false}) {
    final matches = _lots(items).toList();
    if (matches.isEmpty) {
      return 'I couldn’t find a saved date for that item. Check the name in Kitchen.';
    }
    if (earliest) {
      final dated = matches.where((lot) => lot.trackedDate != null).toList()
        ..sort(_byDate);
      if (dated.isNotEmpty) {
        return _dateDetails([dated.first], showAmounts: matches.length > 1);
      }
    }
    return _dateDetails(matches, showAmounts: matches.length > 1);
  }
}

String _clean(String question) => englishRequest(question)
    .replaceFirst(
      RegExp(r',? (?:too|as well|though|according to (?:my|our) kitchen)$'),
      '',
    )
    .replaceFirst(
      RegExp(
        r"^(?:(?:before (?:i|we) (?:go shopping|(?:head|go|run) to)|heading to|on (?:my|our) way to|(?:(?:i'm|we're|i am|we are) )?at)"
        r"(?: (?:the )?(?:grocery store|shop|store|market|supermarket))?(?: now)?), ",
      ),
      '',
    )
    .replaceFirst(
      RegExp(
        r"^(?:(?:will|can|could|would) you (?:please )?)?(?:remind me|tell me|check|look up) (?=how (?:much|many)|do |have |(?:where|when|what)(?:'s)? |which )",
      ),
      '',
    )
    .replaceFirst(
      RegExp(
        r'^(?:can|could|would) you (?:please )?(?:tell me (?=where |what |when )|(?=show |list |pull up |read |search |look |check (?:the|my|our) ))',
      ),
      '',
    );

const _dateType =
    r'(?:expiry|expiration|use[- ]by|best[- ](?:before|by)|sell[- ]by|package|printed)';
final _dateSource = RegExp(
  r'^(?:is|was) (?:that|this|it) (?:the |a )?printed date or (?:is it )?an estimate$|'
  r'^(?:is|was) (?:that|this|it) the date (?:printed )?on (?:the |a )?(?:pack|carton|label|package|box|bag)$|'
  r'^(?:has (?:that|this|it)(?: date)? been|was (?:that|this|it)(?: date)?) (?:copied|read|taken) '
  r'(?:off|from) (?:the |a )?(?:package|pack|carton|box|label|bag)$|'
  "^(?:what's|what is|when is|when's) (?:its|their) (?:printed |saved )?(?:$_dateType )?date\$|"
  r'^(?:is|was) (?:it|that|this)(?: date)? based on (?:a |the )?(?:label|package|pack|carton)(?: or (?:is it )?an estimate)?$|'
  r'^(?:is|was) (?:that|it|this)(?: date)? (?:a |the )?package date or (?:your |an |the )?estimate$|'
  r'^(?:(?:does|did) (?:it|that|this)(?: date)? come|is (?:that|this) a date) (?:from|off) (?:a |the )?'
  r'(?:label|package|pack|box|carton)(?: or is it an estimate)?$|'
  r'^(?:(?:is|was) (?:it|that|this)(?: date)? (?:(?:estimated|an estimate)(?: or (?:a date )?from (?:the )?(?:label|package|pack|packet|carton))?|'
  r'from (?:the )?(?:label|package|pack|packet|carton)(?: or an estimate)?)|'
  r'did (?:i|we|you) (?:get|read|copy) (?:it|that|this)(?: date)? (?:off|from) (?:the )?'
  r'(?:label|package|pack|packet|carton)(?: or (?:is it (?:a guess|an estimate)|did you estimate it))?)$',
);
final _dateIntro = RegExp(
  r"^(?:i don['’]t need safety advice|the recipe is fine|before you suggest a meal|"
  r"i can see the calories clearly|i checked the (?:pantry|freezer|fridge))[.,] ",
);
final _dateLocation = RegExp(
  r'^i know (?:my |our |the )?(.+?) (?:is|are) in (?:my |our |the )?'
  r'(fridge|refrigerator|pantry|freezer|cupboard) (?:but |and )?'
  r'what date did (?:i|we) (?:save|record|enter) for (?:it|them)$',
);
final _dateAuthor = RegExp(
  r'^did (?:i|we) (?:type in|enter|record) the date (?:on|for) (?:my |our |the )?(.+?)(?: myself| ourselves)?$',
);
final _earliestBatch = RegExp(
  "^(?:what's|(?:what|which) (?:was|is)) the earliest (?:$_dateType(?: date)?|date) (?:among|for|on) (?:the |my |our )?(?:(?:cartons|boxes|packs|bags|jars) of )?(.+)\$",
);
final _dates = [
  _dateAuthor,
  _earliestBatch,
  RegExp(r'^when (?:my |our |the )?(.+?) (?:is|are) due$'),
  RegExp(
    r'^no need to (?:look for|buy|get) (?:more )?(.+?)[.,] (?:just )?read (?:back|out) the date on (?:the |my )?(?:pack|box|carton|bottle|jar)$',
  ),
  RegExp(
    r"^(?:i|we) bought (?:some )?(.+?)(?: for (?:breakfast|lunch|dinner|supper))? but (?:i|we) (?:can't|cannot) (?:remember|recall) (?:if|whether) (?:i|we) (?:added|saved|entered) (?:an? )?"
    '$_dateType(?: date)?\$',
  ),
  RegExp(
    r'^(?:i|we) have (.+?) on (?:the|my|our) (?:shopping|grocery) list[.,] when does (?:my|our|the) (?:old )?(?:pack|box|carton|bottle|jar) expire$',
  ),
  RegExp(
    r'^what (?:day|date) does (?:the app|it) show for (?:my |our |the )?(.+?) to expire$',
  ),
  RegExp(
    '^(?:(?:can|could|would) you )?read (?:out|back|me|us) the (?:$_dateType|date)(?: date)? (?:i |we )?(?:saved |recorded )?(?:against|on|for) (?:this |my |our |the )?(.+)\$',
  ),
  RegExp(
    r'^is the date (?:for|next to|on) (?:my |our |the )?(.+?) from (?:a |the )?(?:label|package)(?: or an estimate)?$',
  ),
  RegExp(
    r'^do (?:i|we) have a deadline (?:marked|saved) for (?:my |our |the )?(.+)$',
  ),
  RegExp('^is the $_dateType for (?:my |our |the )?(.+?) in there\$'),
  RegExp(
    '^did the $_dateType (?:i|we) (?:entered|saved|recorded) for (?:my |our |the )?(.+?) (?:already )?pass\$',
  ),
  RegExp(
    r'^was the (?:printed |saved )?date (?:on|for) (?:my |our |the )?(.+?) (?:entered|saved|recorded)$',
  ),
  RegExp('^(?:my |our |the )?(.+?) has (?:an? )?$_dateType(?: date)? saved\$'),
  RegExp(r'^(?:does|do) (?:the |my |our )?(.+?) have an estimated date$'),
  RegExp(r"^when(?:'s| is| are) (?:my |our |the )?(.+?) due$"),
  RegExp(
    r'^(?:what|which) date is (?:saved|recorded|entered) (?:on|for) (?:the |my |our )?(.+)$',
  ),
  RegExp(
    r'^(?:(?:how|what) about|(?:can|could|may) (?:i|we) see|show me) the date (?:you|we|i) (?:have )?(?:saved|recorded|entered) for (.+)$',
  ),
  RegExp(r'^when do (?:i|we) (?:need|have) to use (.+?) by$'),
  RegExp(
    '^(?:has|have) (?:my |our |the )?(.+?) got (?:an? |the )?(?:$_dateType )?date(?: on (?:it|them))?\$',
  ),
  RegExp(
    r'^when (?:my |our |the )?(.+?) (?:are|is) (?:due|going|set) to expire$',
  ),
  RegExp(
    r'^(?:was|were) (?:my |our |the )?(.+?) given (?:a |the )?date from (?:the |a )?(?:label|carton|package)(?: or an estimate)?$',
  ),
  RegExp(
    r'^what date (?:have (?:we|i) got|do (?:we|i) have) (?:on|for) (?:my |the |our )?(.+)$',
  ),
  RegExp(
    '^is the (?:$_dateType )?date (?:for|on) (?:my |our |the )?(.+?) (?:saved|entered|logged)\$',
  ),
  RegExp(
    r'^what (?:is|was) printed on (?:my |our |the )?(?:carton|bottle|bag|box|pack|jar) of (.+)$',
  ),
  RegExp(
    '^do (?:i|we) have (?:any |some )?(.+?) with (?:an? |the )?(?:saved )?(?:$_dateType )?date\$',
  ),
  RegExp(
    r'^when (?:(?:does|do|will|is|are) )?(?:the |my |our )?(.+?) (?:go|goes|going) out of date$',
  ),
  RegExp(
    r'^what (?:is|was) printed on (?:the |that |my |our )?(carton|pack|package|bottle|box|bag|jar)$',
  ),
  RegExp(
    '^have (?:i|we) (?:ever |already )?(?:saved|entered|logged|recorded) (?:an? |the |any )?(?:$_dateType )?dates? (?:for|on) (?:my |our |the )?(.+)\$',
  ),
  RegExp(r'^did (?:we|i) put (?:a|the) date on (?:the |my |our )?(.+)$'),
  RegExp(
    r'^when (?:are|is|will) (?:the |my |our )?(.+?) (?:be )?past (?:its|their) best$',
  ),
  RegExp(
    r'^(?:what|which) date is (?:printed )?on (?:the |that |my |our )?(.+)$',
  ),
  RegExp(r'^how long (?:does|do|will) (?:the |my |our )?(.+?) (?:keep|last)$'),
  RegExp(
    '^(?:(?:can|could|would|will) you )?(?:check|look up|tell me|show(?: me)?|read(?: me)?) (?:the )?(?:saved )?(?:$_dateType )?date (?:for|on) (?:the |my |our )?(.+)\$',
  ),
  RegExp(
    r'^how long (?:(?:do (?:i|we) have|is it) )?(?:before|until|till) (?:my |our |the )?(.+?) expires?$',
  ),
  RegExp(
    '^(?:does|do) (?:my |our |the )?(.+?) have (?:an? |the )?(?:$_dateType )?date'
    r'(?: on (?:it|them|the (?:package|label|carton)))?(?: saved| recorded| entered)?$',
  ),
  RegExp(
    '^did (?:i|we|you) (?:ever |already )?(?:save|enter|log|record) (?:an? |the )?(?:$_dateType )?date for (?:my |our |the )?(.+)\$',
  ),
  RegExp(
    r'^when (?:(?:does|do|will) )?(?:my |our |the )?(.+?) (?:expires?|go(?:es)? (?:off|bad))$',
  ),
  RegExp(
    '^(?:do (?:i|we) have|is there) (?:an? )?(?:saved |printed |recorded )?(?:$_dateType )?date (?:(?:saved|marked|printed|recorded) )?(?:on|for) (?:my |our |the )?(.+)\$',
  ),
  RegExp(r'^when (?:is|are) (?:my |our |the )?(.+?) (?:due|going) to expire$'),
  RegExp(
    "^(?:what is|what's|when is|when's|what|which) (?:the )?(?:saved |recorded |estimated )?(?:$_dateType )?date "
    r'(?:(?:(?:i|we|was|is) )?(?:saved|entered|recorded|logged) )?(?:on|for|of) (?:my |our |the )?(.+)$',
  ),
  RegExp(
    '^(?:what|which) (?:$_dateType )?date did (?:i|we) (?:save|enter|log|record) (?:for|on) (?:my |the |our )?(.+)\$',
  ),
];
// An overview has no product, shelf or other task. Do not let a stock
// lookup interpret "items past the date" as a grocery name.
const _items = r'(?:foods?|items|products|ingredients|groceries)';
const _kitchen = r'(?: in (?:my |our |the )?kitchen)?';
const _past =
    r'(?:already )?(?:expired|past (?:their |the |its )?(?:saved )?date)';
final _expiredOverview = RegExp(
  '^(?:(?:what|which) $_items$_kitchen (?:are|have|do (?:i|we) have) $_past|'
  '(?:has anything|have any (?:of (?:my|our) )?$_items)$_kitchen $_past|'
  '(?:are there|do (?:i|we) have) (?:any )?$_items $_past|'
  '(?:are there|do (?:i|we) have|show(?: me)?|list) (?:any |my |our |the |all )?expired $_items|'
  "(?:show(?: me)?|list) everything (?:that's|that is|that has) $_past)"
  '$_kitchen(?: yet)?\$',
);
final _dateOverview = RegExp(
  r"^(?:(?:what|which)(?:'s| is| food is| items are| foods are| groceries are)|"
  r"is (?:anything|there anything)|anything) (?:expiring soon|due soon|past (?:its |the )?date|expired)$",
);
final _nearest = RegExp(
  r'^(?:what|which) (?:item|food|product) has the (?:next|nearest|closest) (?:recorded |saved )?(?:expiry|expiration|date)(?: date)?$',
);
int _byDate(InventoryItem a, InventoryItem b) =>
    a.trackedDate!.compareTo(b.trackedDate!);

String _dateDetails(
  Iterable<InventoryItem> matches, {
  bool showAmounts = false,
}) {
  final lines = <String>[];
  for (final lot in matches.take(6)) {
    final date = lot.trackedDate;
    final source = lot.packageDate != null ? 'Package date' : 'Estimated date';
    final details = date == null
        ? 'No saved date'
        : '$source · ${Fmt.date(date)}';
    final past = lot.status == FreshnessStatus.expired ? ' · past date' : '';
    final amount = showAmounts ? ' · ${lot.quantityLabel}' : '';
    lines.add(
      '${lot.displayName}$amount · ${lot.storageLocation.label}$past\n$details',
    );
  }
  if (matches.length > 6) lines.add('Open Kitchen for the remaining entries.');
  lines.add('A date alone can’t tell you whether food is safe to eat.');
  return lines.join('\n\n');
}

/// Dates describe the saved source only. They never establish safety.
({String text, StockQuestion? subject})? savedDateAnswer(
  String question,
  List<InventoryItem> Function() items, {
  StockQuestion? previous,
}) {
  if (question.length > 160) return null;
  final text = _clean(question)
      .replaceFirst(_dateIntro, '')
      .replaceFirst(
        RegExp(
          r'^(?:what|which) (?:recorded |saved )?dates are coming up (?:over|in) the next few days$',
        ),
        'what is expiring soon',
      )
      .replaceFirst(
        RegExp(r'^what (?:still )?has a past date(?: in kitchen)?$'),
        'what is past its date',
      );
  final nearest = _nearest.hasMatch(text);
  final allDates = RegExp(
    r'^(?:which|what) (?:of (?:my|our|the) )?(?:saved )?(?:items|foods|groceries) have (?:saved )?dates(?: on them)?$',
  ).hasMatch(text);
  if (!allDates &&
      !_dateOverview.hasMatch(text) &&
      !_expiredOverview.hasMatch(text) &&
      !nearest) {
    final subject = StockQuestion.forDate(question, previous: previous);
    if (subject == null) return null;
    final details = subject.dates(
      items(),
      earliest: _earliestBatch.hasMatch(text),
    );
    final source = _dateAuthor.hasMatch(text)
        ? 'I can’t tell who entered the date.\n\n'
        : '';
    return (text: '$source$details', subject: subject);
  }
  final soon = text.endsWith('soon');
  final status = soon ? FreshnessStatus.useSoon : FreshnessStatus.expired;
  final now = DateTime.now();
  final matches =
      items()
          .where(
            (lot) =>
                lot.quantity.isFinite &&
                lot.quantity > 0 &&
                lot.trackedDate != null &&
                (allDates ||
                    (nearest
                        ? lot.daysRemainingOn(now)! >= 0
                        : lot.statusOn(now) == status)),
          )
          .toList()
        ..sort(_byDate);
  if (allDates) {
    return (
      text: matches.isEmpty
          ? 'I couldn’t find any saved dates.'
          : _dateDetails(matches),
      subject: null,
    );
  }
  if (nearest) {
    if (matches.isEmpty) {
      return (text: 'I couldn’t find any upcoming saved dates.', subject: null);
    }
    final first = matches.first.daysRemainingOn(now);
    return (
      text: _dateDetails(
        matches.where((lot) => lot.daysRemainingOn(now) == first),
      ),
      subject: null,
    );
  }
  if (matches.isEmpty) {
    return (
      text: soon
          ? 'No saved dates are coming up soon. Check labels for items without dates.'
          : 'I don’t see any items past their saved date. Check labels for items without dates.',
      subject: null,
    );
  }
  return (text: _dateDetails(matches), subject: null);
}

const _store =
    r'(?: (?:from|at) (?:the )?(?:grocery store|store|shop|supermarket|market))?';
final _showShopping = RegExp(
  r'^(?:(?:then )?(?:read (?:out|me|us)|tell (?:me|us)) )?what (?:we|i) (?:still )?need to (?:get|buy|pick up)'
  '$_store\$|'
  r'^what (?:am i|are we) (?:buying|picking up|getting(?= (?:at|from) ))'
  '$_store\$|'
  r'^(?:read out|what have (?:we|i) got (?:written )?down on) (?:my|the|our) (?:grocery |shopping )?list$|'
  r'^(?:what have (?:i|we) (?:actually |still )?got left to (?:buy|get|pick up)|'
  r'pull up (?:my |the |our )?(?:open )?(?:shopping |grocery )?list)$|'
  r'^(?:(?:can|may|could) (?:i|we) (?:see|view|check) (?:my |the |our )?(?:open )?(?:grocery |shopping )?list|'
  r'(?:what|which) (?:items|things|groceries) are (?:still |left )?on (?:my |the |our )?(?:grocery |shopping )?list|'
  r'(?:(?:what|which) (?:items|groceries|things) are (?:still )?left|what do (?:i|we) (?:still )?have left) to (?:buy|get|pick up)'
  '$_store)\$|'
  r"^(?:what(?:'s| is) on (?:my |the |our )?(?:(?:grocery|shopping) )?list|"
  r"(?:what|which) (?:groceries|items) do (?:i|we) (?:still )?(?:have|need)) "
  r"to (?:buy|get|pick up)"
  '$_store\$|'
  r"^(?:(?:what(?:'s| is) (?:still |left )?on|(?:what|which) (?:items|groceries) are (?:still )?on|anything (?:left )?on|(?:show|read)(?: me| us)?) (?:my |the |our )?(?:open )?(?:(?:grocery|shopping) )?list(?: (?:right )?now)?|"
  r"(?:what(?: else)?|(?:which|what) groceries) do (?:i|we) (?:still )?need"
  r"(?: to (?:buy|get|pick up)"
  '$_store'
  r"| from (?:the )?(?:store|shop|supermarket))|"
  r"(?:what(?:'s| is) (?:there |still )?left (?:for (?:me|us) )?|what do (?:i|we) (?:still )?have )"
  r"to (?:buy|get|pick up)"
  '$_store|'
  r"(?:show|read|list)(?: me)? (?:the )?(?:items|groceries) (?:still )?left to (?:buy|get|pick up)|"
  r"what(?: else)? (?:am i|are we) supposed to (?:get|buy|pick up))$",
);
final _checkShopping = RegExp(
  r'^(?:(?:is|are) (?:there )?(?:any )?|do (?:i|we) (?:already |also |still )?have |have (?:i|we) (?:already )?got |'
  r'(?:did|have) (?:i|we) (?:already )?put (?:any |some )?)'
  r'(.+?) (?:still |already |left )?(?:listed )?on (?:my |the |our |that )?(?:(?:grocery|shopping) )?list(?: already| yet)?$',
);
// Past actions ask about current open entries. Never edit the list here.
final _addedToList = RegExp(
  r'^(?:did (?:i|we) (?:remember to )?add|have (?:i|we) (?:already )?added) (?:some |any )?(.+?) '
  r'to (?:my|the|our|that) (?:grocery |shopping )?list(?: already| yet)?$',
);
final _needToBuy = RegExp(
  r'^(?:(?:do (?:we|i) (?:still )?need|have (?:we|i) decided|(?:am i|are we) planning) to (?:buy|pick up|get)|'
  r'will (?:we|i) be (?:buying|picking up)) (?:(?:any|some) )?(?:more )?(.+)$',
);
final _searchShopping = RegExp(
  r'^(?:(?:(?:can|could|would) you|(?:can|could|may) (?:i|we)) )?(?:(?:double[- ])?check|search|look (?:on|in)) '
  r'(?:my |our |the |that )?(?:shopping |grocery )?list for (?:any |some )?(.+)$',
);
final _listed = RegExp(
  r'^does (?:my |our |the |that )?(?:grocery |shopping )?list (?:include|have|contain) (?:any )?(.+?)(?: on it)?$',
);

final _written = RegExp(
  r'^(?:(?:is|are|was|were) (?:any )?(.+?) written down|'
  r'(?:did (?:i|we) write|have (?:i|we) written) (?:down (?:any )?(.+?)|(?:any )?(.+?) down))(?: already| yet)?$',
);

String? _writtenItem(String text) {
  final match = _written.firstMatch(text);
  return match?[1] ?? match?[2] ?? match?[3];
}

String _shoppingLine(ShoppingListItem item) => item.quantityLabel == null
    ? item.name
    : '${item.name} · ${item.quantityLabel}';

String? _shoppingPair(String food, List<ShoppingListItem> Function() readOpen) {
  final names = food
      .replaceFirst(RegExp(r'^(?:both|either) '), '')
      .split(RegExp(r' (?:and|or) '));
  if (names.length != 2 || !names.every(StockQuestion._validFood)) return null;
  final open = readOpen();
  // A single saved product can contain a conjunction, such as mac and cheese.
  for (final row in open) {
    if (StockQuestion._key(row.name) == StockQuestion._key(food)) {
      return 'Still on your shopping list\n${_shoppingLine(row)}';
    }
  }
  final answers = <String>[];
  for (final name in names) {
    final key = StockQuestion._key(name);
    final matched = open
        .where((row) => StockQuestion._matches(row.name, key))
        .take(6)
        .toList();
    answers.add(
      matched.isEmpty
          ? 'I don’t see $name on your open shopping list.'
          : 'Still on your shopping list · ${matched.take(5).map(_shoppingLine).join(', ')}',
    );
    if (matched.length > 5) {
      answers.add('See Shopping for the remaining items.');
    }
  }
  return answers.join('\n');
}

String? shoppingAnswer(
  String question,
  List<ShoppingListItem> Function() readOpen, {
  List<ShoppingListItem> Function()? readAll,
  bool continuing = false,
  StockQuestion? previous,
}) {
  if (question.length > 160) return null;
  final normalized = _clean(question)
      .replaceFirst(RegExp(r' (?:or not|at least)$'), '')
      .replaceFirst(
        RegExp(r"^show (?:me |us )?(?=what(?:'s| is) (?:still |left )?on )"),
        '',
      )
      .replaceFirst(
        RegExp(r'^(?:(?:could|can|would) you )?check to see if '),
        'check if ',
      )
      .replaceFirstMapped(
        RegExp(
          r'^(?:what|how) about (?:any )?([a-z]+(?: [a-z]+){0,4}), (?:is (?:it|that)|are (?:they|those)) '
          r'(?:already )?on ((?:(?:the|my|our) )?(?:grocery |shopping )?list|there|it)(?: already| yet)?$',
        ),
        (m) => 'are ${m[1]} on ${m[2]}',
      )
      .replaceFirst(
        RegExp(r'^(?:(?:can|could|would) you )?double[- ]check (?=what)'),
        '',
      )
      .replaceFirst(
        RegExp(
          r"^(?:i['’]m|we['’]re|i am|we are) (?:heading out|about to go shopping|going shopping)[.,] ",
        ),
        '',
      )
      .replaceFirst(RegExp(r'^(?:and |so,? )'), '')
      .replaceFirstMapped(
        RegExp(
          r'^(?:what|how) about (.+?) on (?:that |my |our |the (?:same )?)?(?:grocery |shopping )?list$',
        ),
        (m) => 'are ${m[1]} on the list',
      )
      .replaceFirstMapped(
        RegExp(
          r'^(?:(?:can|could|would) you )?(?:check|see|tell me) (?:if|whether) (i|we) (?:already )?have ',
        ),
        (m) => 'do ${m[1]} have ',
      )
      .replaceFirstMapped(
        RegExp(
          r'^(?:(?:can|could|would) you )?(?:check|see|tell me) (?:if|whether) (.+?) (?:is|are) (?:still )?on ((?:(?:the|my|our) )?(?:shopping |grocery )?list)$',
        ),
        (m) => 'are ${m[1]} on ${m[2]}',
      )
      .replaceFirst(
        RegExp(
          r" (?:for today(?:'s (?:trip|shop))?|today|right now|at the moment)$",
        ),
        '',
      );
  // Checked and listed items are not evidence of a purchase.
  if (RegExp(
    r'^(?:what|which (?:items|groceries|ingredients)) (?:did (?:i|we) (?:already )?(?:buy|purchase)|'
    r'have (?:i|we) (?:already )?(?:bought|purchased)) (?:from|on) '
    r'(?:my|our|the) (?:grocery |shopping )?list(?: for (?:it|(?:this|that) (?:meal|recipe|dish)))?$',
  ).hasMatch(normalized)) {
    return 'I can’t confirm purchases from a shopping list. Check your receipts for what you bought.';
  }
  final query = readShoppingQuery(normalized);
  final text = query.text;
  final checked = StockQuestion._subject(query.checkedFood);
  if (checked != null) {
    if (readAll == null || !StockQuestion._validFood(checked)) return null;
    final key = StockQuestion._key(checked);
    final rows = readAll().where(
      (item) =>
          item.section == ShoppingSection.need &&
          StockQuestion._matches(item.name, key),
    );
    if (rows.isEmpty) {
      return 'I couldn’t find that item on your current list. I can’t tell if it was checked off earlier.';
    }
    return [
      for (final row in rows.take(10))
        '${row.completed ? "Checked off" : "Still on your shopping list"} · ${_shoppingLine(row)}',
    ].join('\n');
  }
  if (query.group != null) {
    final group = StockGroup.parse('list ${query.group}')!;
    final rows = readOpen().where((row) => group.recognizes(row.name));
    if (rows.isEmpty) {
      return 'I couldn’t identify any ${group.label} on your open shopping list.';
    }
    return [
      'Open shopping list · ${group.label} I recognize',
      for (final row in rows.take(10)) _shoppingLine(row),
      if (rows.length > 10) 'See Shopping for the remaining items.',
    ].join('\n');
  }
  final onThere = continuing
      ? RegExp(
          r"^(?:(?:is|are|was|were)(?:n't)?(?: there)?|i thought i had|"
          r"have (?:we|i) (?:(?:already|also) )?got|(?:did|have) (?:i|we) (?:already )?put) "
          r"(?:any |some )?(.+?) (?:also |still )?on (?:there|it)(?: already| yet)?$",
        ).firstMatch(text)?.group(1)
      : null;
  final named = continuing
      ? RegExp(
          r'^(?:what|how) about (.+?), (?:is it|are they) on (?:there|it)(?: too| as well)?$',
        ).firstMatch(text)?.group(1)
      : null;
  var food = StockQuestion._subject(
    named ??
        onThere ??
        (continuing ? _writtenItem(text) : null) ??
        _addedToList.firstMatch(
          continuing
              ? text.replaceFirst(RegExp(r' to it$'), ' to the list')
              : text,
        )?[1] ??
        _checkShopping.firstMatch(text)?[1] ??
        _searchShopping.firstMatch(text)?[1] ??
        _needToBuy.firstMatch(text)?[1] ??
        _listed.firstMatch(text)?[1],
  );
  if (const {'it', 'that', 'those', 'they', 'them', 'these'}.contains(food)) {
    food = previous?.food;
    if (food == null) return null;
  }
  if (food == 'ingredients') {
    return 'Which ingredients do you mean? Ask about a recipe or name an item on your list.';
  }
  // These subjects refer to the list itself. Never look them up as products.
  final wholeList = const {
    'anything',
    'items',
    'groceries',
    'any items',
    'any groceries',
  }.contains(food);
  if (wholeList) food = null;
  if (food == null &&
      !wholeList &&
      !_showShopping.hasMatch(text.replaceFirst(' to purchase', ' to buy'))) {
    return null;
  }
  if (food != null && !StockQuestion._validFood(food)) {
    return _shoppingPair(food, readOpen);
  }
  final open = readOpen();
  Iterable<ShoppingListItem> matches = open;
  if (food != null) {
    final key = StockQuestion._key(food);
    matches = open.where((it) => StockQuestion._matches(it.name, key));
    // A name on the list need not specify the package. Show the actual
    // saved unit and never infer that a listed amount equals a pack.
    if (matches.isEmpty) {
      final unpacked = food.replaceFirst(
        RegExp(r'^(?:a |one )?(?:bag|pack|box|carton|bunch|bottle|jar) of '),
        '',
      );
      if (unpacked != food && StockQuestion._validFood(unpacked)) {
        final name = StockQuestion._key(unpacked);
        matches = open.where((it) => StockQuestion._matches(it.name, name));
      }
    }
  }
  if (matches.isEmpty) {
    return food == null
        ? 'There’s nothing left to check off on your shopping list.'
        : 'I don’t see that item on your open shopping list.';
  }
  return [
    'Still on your shopping list',
    for (final row in matches.take(10)) _shoppingLine(row),
    if (matches.length > 10) 'See Shopping for the remaining items.',
  ].join('\n');
}
