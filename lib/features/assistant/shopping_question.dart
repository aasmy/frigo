// Read-only list requests. Retain qualifiers and never turn an imperative
// to buy or change something into an answer about the saved shopping list.
final _intro = RegExp(
  r"^(?:(?:i'm|we're|i am|we are) checking (?:the|my|our) (?:fridge|kitchen|pantry)(?: today)?|"
  r"(?:my|our) (?:protein|calorie|carb) count is sorted|"
  r"no need for (?:another|a) recipe|skip the kitchen search|"
  r"we(?:'ve| have) made (?:the |our )?[a-z ]{1,32} (?:dinner|lunch|breakfast)|"
  r"(?:the |our |my )?[a-z -]{1,30} (?:are|is) near expiry)"
  r"(?:[.,;] | but )(?:now |just )?",
);
final _mention = RegExp(
  r"^(?:(?:i|we)(?:'ve| have) got (.+?) in (?:the|my|our) (?:fridge|pantry|freezer)(?: already)?|"
  r"i know (?:we|i) ran out of (.+?)|"
  r"i remember (?:the )?(.+?) went in (?:the|my|our) (?:fridge|pantry|freezer))"
  r"(?:[.,;] | but )(.+)$",
);
final _past = RegExp(
  r'^(?:(?:did (?:i|we) (?:already )?(?:tick|check) off|have (?:i|we) (?:already )?(?:ticked|checked) off) (.+?)'
  r'(?: after (?:our|the|my) last trip)?|'
  r'(?:did (?:i|we) mark|have (?:i|we) marked) (.+?) as (?:bought|purchased|done))(?: yet| already)?$',
);
final _byName = [
  RegExp(
    r'^how (?:many|much) (.+?) did (?:we|i) (?:put|write down|list) on (?:my |our |the )?(?:shopping |grocery )?list$',
  ),
  // Retrieve the saved entry and unit. A quantity question is never an
  // instruction to change the number of packages on the shopping list.
  RegExp(
    r'^(?:(?:could|can|may) (?:i|we) (?:see|check) )?how (?:many|much) (.+?) '
    r'(?:is|are) (?:still |already )?(?:listed )?on (?:my |the |our )?'
    r'(?:open )?(?:grocery |shopping )?list$',
  ),
  RegExp(
    r'^(?:is|are) (.+?) (?:marked as something (?:i|we) need to buy|down as a purchase)$',
  ),
  RegExp(
    r"^(?:what(?:'s| is) the (?:quantity|amount) (?:i|we) (?:planned|wanted) to (?:get|buy) for|"
    r'was i supposed to buy(?: more)?|were we supposed to buy(?: more)?) (?:the )?(.+?)(?: on this trip)?$',
  ),
  RegExp(
    r'^how (?:much|many) (.+?) did (?:we|i) (?:write down|plan) to (?:get|buy|pick up)$',
  ),
  RegExp(r'^did (?:i|we) (?:also )?list (.+?) for purchase$'),
];
final _all = RegExp(
  r'^(?:what|which) (?:items|groceries) have (?:i|we) (?:still )?got to (?:buy|pick up) on (?:the |my |our )?(?:grocery |shopping )?list$|'
  r'^what do (?:i|we) (?:still )?have on (?:my |the |our )?(?:grocery |shopping )?list for shopping$|'
  r'^(?:(?:could|can|may) (?:i|we) see|show (?:me|us)) all (?:the )?(?:groceries|items) (?:still )?outstanding on (?:my|our|the) (?:shopping |grocery )?list$|'
  r'^read (?:me|us) the (?:open )?list (?:i|we) made for the (?:grocery store|shop|market|supermarket)$|'
  r'^what (?:were we meant|was i meant|did (?:i|we) say) to (?:pick up|buy|get|grab)'
  r'(?: (?:at|from) (?:the )?(?:farmers? market|market|store|shop|supermarket))?$',
);
final _group = RegExp(
  r'^(?:show|list)(?: me| us)? (?:the )?(fruit|vegetables|veggies) (?:that )?(?:i|we) (?:still )?need to buy$',
);

typedef ShoppingQuery = ({String text, String? checkedFood, String? group});

ShoppingQuery readShoppingQuery(String input) {
  var text = input.replaceFirst(_intro, '');
  final context = _mention.firstMatch(text);
  if (context != null) {
    final food = context[1] ?? context[2] ?? context[3]!;
    if (!RegExp(r'^[a-z-]+(?: [a-z-]+){0,3}$').hasMatch(food)) {
      return (text: input, checkedFood: null, group: null);
    }
    text = context[4]!.replaceFirst(RegExp(r'\b(?:it|them|they)\b'), food);
  }
  final past = _past.firstMatch(text);
  if (past != null) {
    return (text: text, checkedFood: past[1] ?? past[2], group: null);
  }
  final group = _group.firstMatch(text);
  if (group != null) return (text: text, checkedFood: null, group: group[1]);
  if (_all.hasMatch(text)) {
    text = 'show my shopping list';
  } else {
    for (final pattern in _byName) {
      final match = pattern.firstMatch(text);
      if (match != null) {
        text = 'is ${match[1]} on my shopping list';
        break;
      }
    }
  }
  text = text
      .replaceFirst(' actually on ', ' on ')
      .replaceFirst(' written on ', ' on ')
      .replaceFirst(' on my open ', ' on my ')
      .replaceFirst(' on our open ', ' on our ')
      .replaceFirst(' on the open ', ' on the ')
      .replaceFirst(' to grab ', ' to get ');
  return (text: text, checkedFood: null, group: null);
}
