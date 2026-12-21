// Restate a question about saved food without inferring how many packs
// were bought or whether a missing item has run out. Only a complete
// sentence can supply a subject for "any" or "how many" in the next one.
const _food = r'([a-z-]+(?: [a-z-]+){0,4}?)';
const _shelf =
    r'((?:in|on) (?:(?:the|my|our) )?(?:fridge|refrigerator|freezer|counter|cupboard|pantry|kitchen))';
const _pack =
    r'(?:(?:a|the|my|our|this|that) )?(?:last )?(?:bag|box|carton|pack|tub|bottle) of ';

final _avoidingDuplicates = RegExp(
  r"^(?:i|we) (?:don't|do not) want to buy "
  '$_food twice[.,] how (?:much|many) (?:is|are) (?:actually |still )?$_shelf'
  r'$',
);
final _recipeCallsFor = RegExp(
  '^(?:the|my|our) recipe (?:says to use|calls for|needs) $_food[.,] '
  '(?:is|are) there any $_shelf'
  r'(?: right now)?$',
);
final _onList = RegExp(
  '^(?:i|we) know $_food (?:is|are) on (?:the|our|my) (?:shopping )?list[.,] '
  r'how (?:much|many) (?:have (?:i|we) (?:still )?got|do (?:i|we) (?:still )?have) (?:here|at home)$',
);
final _noted = RegExp(
  '^(?:i|we) wrote down $_food at (?:the )?(?:store|market|shop)[.,] '
  '(?:is|are) $_food (?:also )?saved $_shelf'
  r'$',
);
final _placeInventory = RegExp(
  r'^(?:check|see|tell me) (?:if|whether) (?:my|our|the) '
  r'(fridge|refrigerator|freezer|pantry|cupboard|kitchen) (?:inventory )?has (.+)$',
);
final _group = RegExp(
  r"^(?:can|could|may) (?:i|we) (?:see|go over) (?:the )?([a-z]+) "
  "(?:i|we)(?:'ve| have) (?:saved|recorded) $_shelf"
  r'$',
);
final _kind = RegExp(
  '^what (?:have (?:we|i) got|do (?:we|i) have) $_shelf in the way of ([a-z]+)'
  r'$',
);
final _home = RegExp(
  r'^(?:(?:can|could|may) (?:i|we) (?:look at|see) what (?:i|we) (?:already )?(?:have|own)|'
  r'(?:which|what) (?:groceries|ingredients|foods) do (?:we|i) (?:already )?have at home'
  r'(?: before (?:i|we) (?:head out to shop|go shopping))?)$',
);
final _atHome = RegExp(
  r'^(?:tell me|check|see) (?:if|whether) (?:any )?(.+?) (?:is|are) (?:still )?(?:at home|in the house)$',
);
final _runOut = RegExp(r'^(?:has|have) (.+?) (?:already )?run out$');
final _package = RegExp('^(?:$_pack)');
final _where = RegExp(
  r"^(?:(?:i'm|i am|we're|we are) tracking calories,? but first )?"
  r"(?:where(?: exactly)? (?:did (?:we|i) (?:save|store|put)|have (?:we|i) got)|"
  r"where(?:'s| is| are) the rest of|(?:which|what) shelf should (?:i|we) look on for) "
  r"(?:the remaining )?(.+?)(?: stored)?$",
);
final _count = RegExp(
  r'^(?:(?:can|could|would) you see )?how (?:much|many) (.+?) '
  '(?:(?:is|are) (?:recorded|saved|listed)|did (?:i|we) (?:put|save|store)) $_shelf'
  r'$',
);

String savedStockRequest(String text) {
  text = text.replaceFirstMapped(
    RegExp(
      r'^where did (?:i|we) put (?:the )?([a-z-]+(?: [a-z-]+){0,3}) (?:i|we) have at home$',
    ),
    (m) => 'where is ${m[1]}',
  );
  final amount = RegExp(
    r'^(?:can|could|may) (?:i|we) (?:check|see) how (?:many|much) (.+?) (?:i|we) have(?: at home)?(?: right now)?$',
  ).firstMatch(text);
  if (amount != null) return 'do we have ${amount[1]}';
  final locationCheck = RegExp(
    r'^(?:can|could|may) (?:i|we) check (?:if|whether) (?:the )?([a-z-]+(?: [a-z-]+){0,4}) (?:is|are) in (?:the |my |our )?(fridge|refrigerator|freezer|pantry)(?: instead)?$',
  ).firstMatch(text);
  if (locationCheck != null) {
    return 'do we have ${locationCheck[1]} in the ${locationCheck[2]}';
  }
  final contents = RegExp(
    r'^(?:can|could|may) (?:i|we) (?:get|see|have) a list of (?:my |our |the )?(pantry|fridge|freezer|refrigerator) (?:items|groceries)$',
  ).firstMatch(text);
  if (contents != null) return 'show the ${contents[1]}';
  final linked =
      _avoidingDuplicates.firstMatch(text) ?? _recipeCallsFor.firstMatch(text);
  if (linked != null) return 'do we have ${linked[1]} ${linked[2]}';
  final listed = _onList.firstMatch(text);
  if (listed != null) return 'do we have ${listed[1]}';
  final written = _noted.firstMatch(text);
  if (written != null) return 'do we have ${written[2]} ${written[3]}';
  if (_home.hasMatch(text)) return 'show the kitchen';
  final group = _group.firstMatch(text);
  if (group != null) return 'show the ${group[1]} ${group[2]}';
  final kind = _kind.firstMatch(text);
  if (kind != null) return 'show the ${kind[2]} ${kind[1]}';
  final shelf = _placeInventory.firstMatch(text);
  if (shelf != null) {
    return 'check the ${shelf[1]} for ${shelf[2]!.replaceFirst(_package, '')}';
  }
  final home = _atHome.firstMatch(text) ?? _runOut.firstMatch(text);
  if (home != null) return 'do we have ${home[1]!.replaceFirst(_package, '')}';
  final location = _where.firstMatch(text);
  if (location != null) {
    if (const {'it', 'them', 'those'}.contains(location[1])) return text;
    return 'where is ${location[1]!.replaceFirst(_package, '')}';
  }
  final count = _count.firstMatch(text);
  if (count != null) return 'how many ${count[1]} do we have ${count[2]}';
  return text
      .replaceFirstMapped(
        RegExp('^(have (?:i|we) got|do (?:i|we) have) $_pack'),
        (m) => '${m[1]} ',
      )
      .replaceFirst(RegExp(r' in (?:storage|the house)$'), ' at home');
}
