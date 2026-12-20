import 'english_request.dart';
import 'specialist_preview.dart' show storageGuidance;

// https://www.cdc.gov/botulism/prevention/home-canned-foods.html
// https://www.foodsafety.gov/keep-food-safe/4-steps-to-food-safety
// https://www.foodsafety.gov/food-safety-charts/food-safety-during-power-outage
enum StorageConcern {
  package(
    'Don’t open a damaged or swollen container. Don’t taste the contents. '
    'Discard suspect food and keep it away from children and pets.',
  ),
  contact(
    'Don’t taste or serve ready-to-eat food that touched raw meat or its juices. '
    'Discard the affected food. Wash the board, tools and surfaces with hot, soapy water.',
  ),
  handling(storageGuidance);

  const StorageConcern(this.message);
  final String message;

  static final _container = RegExp(
    r'\b(?:tins?|cans|can(?=$|[.,?!]| (?:of|is|has)\b)|(?:a|the|this|that) can|jars?|lids?|seams?|cartons?|pots?|packaging|packets?|pouches?|containers?|bottles?)\b',
  );
  static final _bakingTin = RegExp(
    r'\b(?:cake|loaf|muffin|baking|bread|pie|tart) tins?\b',
  );
  static final _damaged = RegExp(
    r'\b(?:bulg(?:e|es|ed|ing)|swoll(?:en|ing)|swelling up|puffed up|leaking|'
    r'deep(?:ly)? dent(?:s|ed)?|dents?.{0,28}\bseam|seam.{0,28}\bdent(?:s|ed)?|'
    r'spurt(?:s|ing|ed)?|spray(?:ed|s|ing)? (?:out|liquid|foam)|'
    r'hiss(?:ed|ing).{0,28}\bspray(?:ed|s|ing)?|'
    r'sprayed (?:everywhere|all over|when (?:i|we) opened)|'
    r'(?:liquid|foam) (?:spray|sprays|sprayed|shot) out|'
    r'(?:lid|top).{0,42}(?:pushed out|balloon|bowed)|broken seal|'
    r'(?:lid|button|seal|centre|center)\b.{0,48}\b(?:popped|popping|sticking|pushed) up|'
    r'(?:raised|popped|loose) (?:safety |vacuum )?(?:button|seal|lid))\b',
  );
  // A follow-up about the ends of a tin may omit the container itself.
  static final _packageFollowUp = RegExp(
    r'\b(?:(?:top|bottom|ends?|sides?)\b.{0,30}\b(?:bulg(?:e|ing)|bowed|puffed|swollen)|'
    r'open(?:ing)? (?:it|that|the (?:jar|tin|can|lid))\b.{0,40}\b(?:sniff|smell|check|see|try|taste)|'
    r'(?:sniff|smell|taste) (?:it|the contents))\b',
  );
  static final _raw = RegExp(
    r'\b(?:raw|uncooked) (?:ground |minced )?(?:turkey|chicken|poultry|pork|beef|meat|lamb)\b',
  );
  static final _transfer = RegExp(
    r'\b(?:same (?:cutting |chopping )?(?:board|knife|plate|tongs|utensils?)|'
    r'(?:knife|board|plate|tongs).{0,30}(?:raw|uncooked)\b.{0,45}(?:then|also|and|next|after)|'
    r'(?:dripped|spilled|leaked|splashed) (?:on|onto|into)|'
    r'(?:drips?|drippings|juices?) (?:got onto|got into|landed on|ran into|on|onto)|'
    r'(?:board|counter|knife|plate).{0,60}\b(?:juices?|drippings)\b.{0,40}(?:on it|still|when)|'
    r'(?:juices?|drippings) (?:touched|hit|got on|ran onto|(?:was |were )?(?:still )?on (?:the |my )?(?:board|counter|plate|knife)))\b',
  );
  static final _washOff = RegExp(
    r'\b(?:drips?|drippings|juices?)\b.{0,54}\b(?:wash|washing|rinse|rinsing)\b|'
    r'\b(?:wash|washing|rinse|rinsing)\b.{0,64}\b(?:drips?|drippings|juices?)\b',
  );
  static final _lostRefrigeration = RegExp(
    r'\b(?:lost refrigeration|loss of refrigeration|refrigeration (?:failed|went out|broke down|stopped working))\b',
  );
  static final _carried = RegExp(
    r'\b(?:in|inside) (?:my |our |a |the |his |her )?(?:backpack|(?:school|gym|lunch|shopping) bag|rucksack)\b',
  );
  static final _heatedVehicle = RegExp(
    r'\b(?:overheated|hot|sweltering) (?:car|van|boot|trunk|truck)\b',
  );
  static final _exposure = RegExp(
    r'\b(?:left|sat|sitting|spent|forgot|groceries|perishables|shopping|still safe|still good)\b',
  );
  static final _cold = RegExp(r'\b(?:fridge|refrigerator|freezer|cooler)\b');
  static final _interrupted = RegExp(
    r'\b(?:blackout|power cut|no electricity|without power|lost electricity|'
    r'ajar|(?:left|stuck|wide|was|stayed) open|'
    r'(?:felt|feels|got|getting|went|is|was|became) warm|stopped cooling|defrosted by accident)\b',
  );
  static final _hot = RegExp(
    r'\b(?:stove|stovetop|hob|counter(?:top)?|(?:warm|hot|parked) (?:car|van|boot|trunk|backpack|bag|truck))\b',
  );
  static final _extended = RegExp(
    r'\b(?:until (?:the )?(?:morning|sunrise|dawn)|since (?:lunch|breakfast|dinner)|'
    r'while (?:i|we|he|she|they) (?:slept|(?:was|were) asleep)|'
    r'(?:all|the whole|the entire|spent the|most of the) (?:night|day|morning|afternoon|evening|trip)|'
    r'overnight|for hours|forgot(?:ten)? (?:it|them|about))\b',
  );
  static final _packed = RegExp(
    r'\b(?:wraps?|rolls?|sandwiches|lunch(?:box)?|leftovers|chicken|eggs?|milk|'
    r'tuna|yogh?urt|packed|salads?|meat|prawns?|shrimp|seafood|fish|defrosted|chilled food)\b',
  );
  static final _uncooled = RegExp(
    r'\b(?:(?:without (?:an? |any )?|no )(?:ice(?: packs?)?|cooler|refrigeration|cold packs?)|'
    r'warm (?:in|inside) (?:my |our |a |the )?(?:backpacks?|bags?|car))\b',
  );
  static final _spots = RegExp(
    r'\b(?:pink|orange|green|black|blue) (?:specks?|streaks?|patches|spots?|film)\b',
  );
  static final _dairy = RegExp(r'\b(?:yogh?urt|cream|cheese|milk|lid)\b');
  static final _follow = RegExp(
    r'\b(?:still (?:heat|eat|keep|serve)|rinsing|rinse|scraping off|take off the surface|'
    r'(?:baking|cooking|roasting|boiling) (?:the|that|this) (?:[a-z]+ ){1,5}(?:help|fix|solve|make it safe)|'
    r'(?:bake|cook|eat|serve) (?:with )?the rest|'
    r'(?:boil|cook|grill|serve|reheat|chill|wash|save|keep|eat) (?:it|them)\b|'
    r'(?:reheating|microwaving|frying|roasting|steaming|grilling|heating|cooking) (?:it|them|that|these|those)|'
    r'(?:tiny|little|small) (?:taste|bite|sample) (?:enough|to (?:test|check))|'
    r'(?:throw|threw|throwing) (?:it|them) away|'
    r'(?:warm|hot) to the touch|(?:smell|taste|look)s? (?:just )?(?:like|the same)|'
    r'(?:sample|taste|try) (?:a |one )?(?:little|small|tiny|bit)|'
    r'leave it|open it|keep it|(?:can|could|may|should|do) (?:i|we|you) (?:just )?keep the|bring (?:it|them) to|'
    r'rolling boil|boiling|rescue this|'
    r'(?:taste|bite|sniff) (?:of|to)|'
    r'went back in|put(?:ting)? (?:it|them) back|cold again|warm in|make (?:it|that|them) safe|'
    r'(?:seems?|smells?|looks?) normal|burner was off|'
    r'(?:is|are) (?:that|it|they) (?:fine|ok|okay|safe|enough)|'
    r'(?:keep|make) (?:it|them) safe|can i rely on|'
    r'(?:same|that) (?:knife|board|plate|spoon|tongs))\b',
  );
  static final _lostCooling = RegExp(
    r'\b(?:ice(?: packs?)?|cold packs?) (?:was |is |were |had |have |all |completely |already )+'
    r'(?:melted|gone|warm|thawed)\b',
  );

  // Only revisit a warning across one intervening turn if the user
  // explicitly refers back to the affected food or equipment.
  static final _reference = RegExp(
    r'\b(?:those (?:slices|pieces|leftovers)|(?:the )?same (?:knife|board|plate)|'
    r'(?:warm|hot) to the touch|taste (?:a (?:little|bit) )?of (?:that|those)|what was on the (?:board|knife|plate))\b',
  );

  static StorageConcern? detect(
    String question, {
    StorageConcern? previous,
    StorageConcern? earlier,
  }) {
    final text = englishRequest(question);
    if (_container.hasMatch(text) &&
        _damaged.hasMatch(text) &&
        !_bakingTin.hasMatch(text)) {
      return package;
    }
    if (_raw.hasMatch(text) &&
        (_transfer.hasMatch(text) || _washOff.hasMatch(text))) {
      return contact;
    }
    if (_lostRefrigeration.hasMatch(text) ||
        (_cold.hasMatch(text) && _interrupted.hasMatch(text)) ||
        (_heatedVehicle.hasMatch(text) && _exposure.hasMatch(text)) ||
        (_extended.hasMatch(text) &&
            (_hot.hasMatch(text) ||
                (_packed.hasMatch(text) && _carried.hasMatch(text)))) ||
        (_packed.hasMatch(text) && _uncooled.hasMatch(text)) ||
        (_dairy.hasMatch(text) && _spots.hasMatch(text))) {
      return handling;
    }
    if (changesTopic(question) || text.length > 180) return null;
    if (previous == package && _packageFollowUp.hasMatch(text)) return package;
    if (previous == handling && _lostCooling.hasMatch(text)) return handling;
    if (_follow.hasMatch(
      text.replaceFirst(
        RegExp(r'^where (?:do|did|does) (?:i|we|you) keep the '),
        '',
      ),
    )) {
      return previous ?? (_reference.hasMatch(text) ? earlier : null);
    }
    return null;
  }
}
