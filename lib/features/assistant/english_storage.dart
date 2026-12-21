import '../../core/utils/search_key.dart';
import 'english_request.dart';
import 'specialist_preview.dart' show storageGuidance;

// https://www.cdc.gov/botulism/prevention/home-canned-foods.html
// https://ask.fsis.usda.gov/article/Will-commercially-canned-foods-last-forever
// https://www.foodsafety.gov/keep-food-safe/4-steps-to-food-safety
// https://www.foodsafety.gov/food-safety-charts/food-safety-during-power-outage
// https://www.fda.gov/consumers/consumer-updates/are-you-storing-food-safely
enum StorageConcern {
  // https://ask.fsis.usda.gov/article/Can-you-reuse-meat-marinade
  // https://ask.fsis.usda.gov/article/What-is-the-safe-way-to-marinate-poultry
  marinade(
    'Don’t serve marinade that touched raw meat or poultry as a dip or pour it over cooked food. '
    'Discard the used marinade. For a sauce, set aside a fresh portion before adding the raw meat. '
    'Marinate in the refrigerator.',
  ),
  // https://nchfp.uga.edu/how/pickle/pickled-eggs/
  pickledEggs(
    'Keep homemade pickled eggs refrigerated. There’s no recommended home canning method '
    'for storing them on a shelf. If they were stored at room temperature or you’re unsure, '
    'discard them. Don’t taste them to check.',
  ),
  // https://www.poison.org/first-aid-for-poisonings
  // https://www.poison.org/articles/are-green-potatoes-safe-to-eat-191
  // https://www.canada.ca/en/health-canada/services/food-nutrition/reports-publications/food-safety/glycoalkaloids-foods.html
  potatoes(
    'If potatoes have turned green, sprouted or taste bitter, discard them. '
    'They may contain natural toxins that cooking won’t reliably remove. '
    'Don’t taste them to check. If you already ate some, contact your '
    'local poison center for advice.',
  ),
  // https://www.canada.ca/en/health-canada/services/food-nutrition/food-safety/chemical-contaminants/natural-toxins/lectins-legumes.html
  kidneyBeans(
    'Don’t eat raw or undercooked kidney beans. Their lectins can cause '
    'illness. Soaking alone or using a slow cooker isn’t enough. For dry '
    'red kidney beans, follow the package’s full soaking and vigorous '
    'boiling instructions in fresh water. Commercially canned beans are '
    'already cooked. If you ate undercooked beans, contact a poison center.',
  ),
  utensils(
    'Don’t assume a hot utensil is sterile. Use clean utensils for cooked food and '
    'wash tools that touched raw food with hot, soapy water before using them again.',
  ),
  package(
    'Don’t open a damaged or swollen container. Don’t taste the contents. '
    'Discard suspect food and keep it away from children and pets.',
  ),
  contact(
    'Don’t taste or serve ready-to-eat food that touched raw meat or its juices. '
    'Discard the affected food. Wash the board, tools and surfaces with hot, soapy water.',
  ),
  spoilage(
    'Don’t taste it to check. If you notice unexpected mold, slime, rot or a '
    'suspicious smell, the safest choice is to throw it out. '
    'Use fresh ingredients instead.',
  ),
  // https://www.fda.gov/food/buy-store-serve-safe-food/handling-flour-safely-what-you-need-know
  batter(
    'Don’t taste raw batter, dough or flour, even without eggs. Raw flour '
    'and raw eggs can carry germs. Cook the mixture fully according to the '
    'recipe or package. Wash hands, utensils and work surfaces afterwards.',
  ),
  // https://brunswick.ces.ncsu.edu/news/overnight-oatmeal-safety/
  coldBreakfast(
    'Keep soaked oats and perishable drinks refrigerated. If they were left '
    'unrefrigerated for hours or you’re unsure they stayed cold, throw them '
    'away. Don’t taste them to check.',
  ),
  // https://www.food.gov.uk/print/pdf/node/271
  // https://ask.fsis.usda.gov/article/Is-food-safe-after-the-date-expires
  pastDate(
    'Don’t taste it to check. A date alone can’t confirm food is safe. '
    'Follow the label and local guidance. If a safety date has passed or '
    'you’re unsure how it was stored, throw it out. Use a fresh ingredient instead.',
  ),
  // https://ask.fsis.usda.gov/article/How-do-I-handle-leftovers-safely/
  // https://ask.fsis.usda.gov/article/How-long-can-you-keep-leftovers-in-the-refrigerator
  leftovers(
    'The USDA limit for leftovers assumes you refrigerated them promptly '
    'and kept them cold. If they were left out too long or you’re unsure '
    'how they were stored, discard them. Don’t taste them to check.',
  ),
  // https://www.foodsafety.gov/food-safety-charts/cold-food-storage-charts
  shelfLife(
    'Storage limits depend on the food, its packaging and how cold it stayed. '
    'Check the label and the cold food storage chart for that item. If you’re '
    'unsure it stayed cold, discard it. Don’t taste it to check.',
  ),
  // https://www.fda.gov/food/buy-store-serve-safe-food/refrigerator-thermometers-cold-facts-about-food-safety
  fridgeSetting(
    'Use an appliance thermometer to check the actual temperature inside '
    'the refrigerator or freezer. A dial setting alone may not tell you how cold it is.',
  ),
  // https://www.fda.gov/food/buy-store-serve-safe-food/refrigerator-thermometers-cold-facts-about-food-safety
  unrefrigerated(
    'Don’t leave perishable food sitting out. Refrigerate it promptly or '
    'pack it in a cooler with ice or frozen packs for the trip. '
    'If you’re unsure how long it was warm, throw it out. Don’t taste it to check.',
  ),
  handling(storageGuidance);

  const StorageConcern(this.message);
  final String message;

  static const _tuber = r'(?:potato(?:es)?|spuds?)';
  static final _potatoRisk = RegExp(
    '\\b(?:(?:green|greenish|sprout(?:ed|ing)|bitter(?:[- ]tasting)?) $_tuber|'
    '$_tuber (?:with |(?:has|have) (?:grown )?)(?:some |a few |little |small )?'
    r'(?:sprouts?|green (?:patches|spots?|skin|parts))|'
    '$_tuber(?: skin)? (?:safe (?:if|when) (?:it|they) )?(?:is |are |has |have |look |looks |taste |tastes |tasted )?'
    r'(?:(?:turn(?:ed|ing)?|gone|going|getting|gone a bit|started) )?'
    r'(?:a bit |slightly |very |still |really )?(?:green(?:ish)?|bitter|sprout(?:ed|ing))|'
    r'(?:green(?: (?:spots?|patches|parts))?|sprouts?) (?:on|off|from|off of) '
    '(?:the |my |a |these |those )?$_tuber)\\b',
  );
  static final _prevention = RegExp(
    r'^(?:how (?:can|do) i |how to )?(?:stop|prevent|keep) (?:my |the )?(?:fried )?(?:potatoes|spuds) (?:from )?'
    r'(?:turning green|going green|sprouting)(?: in the future)?$',
  );
  static final _kidneyRisk = RegExp(
    r'\b(?:(?:uncooked|raw|undercooked|under[- ]cooked|soaked|crunchy|hard) (?:red )?kidney beans?|'
    r'(?:soak(?:ed|ing)? |(?:eat|eating) (?:dry|dried) )(?:the |my )?(?:red )?kidney beans?|'
    r'kidney beans? (?:are |is |feel |taste |seem |them )?(?:still |too )?(?:hard|crunchy|raw|uncooked|undercooked)|'
    r'kidney beans? (?:be )?(?:eaten|served|used) (?:uncooked|raw)|'
    r'kidney beans? (?:need|have) to (?:boil|be (?:boiled|cooked|soaked)))\b',
  );
  // A standalone reference lookup is not a plan to eat raw beans.
  static final _rawFacts = RegExp(
    r'^(?:(?:could|can) you (?:check|tell me) |(?:what is|show me|how much|how many) )?'
    r'(?:the )?(?:calories|protein|fiber|fat|carbs|carbohydrates|sodium|potassium|nutrition)'
    r'(?: content| facts)? (?:(?:is |are )?in|of|for) (?:a |the |[0-9]+ ?(?:g|grams) (?:of )?)?'
    r'raw (?:red )?kidney beans?$',
  );
  static final _slowCooker = RegExp(r'\b(?:slow[- ]cook\w*|crock[- ]?pot)\b');
  static final _savePotato = RegExp(
    r'^(?:(?:what|how) (?:if i|about)|can i|would|will|does) (?:just |deep[- ])?'
    r'(?:(?:peel|fry|roast|cook|boil)(?:ing)?|trim(?:ming)?|bak(?:ing|e)|cut(?:ting)?)(?: (?:it|them|that|off|out|first|fix|help|make|safe|away|the|spots?|green|sprouts?|instead))*$',
  );
  static final _saveBean = RegExp(
    r'^(?:(?:even |what about )?on (?:high|low)|'
    r'(?:what if i|can i|what about|would|will|is) (?:just |only )?'
    r'(?:soak|rinse|rins|heat|microwave|microwav|slow cook)(?:ing)?(?: (?:them|it|first|enough|overnight|instead|work|help))*)$',
  );

  static final _usedMarinade = RegExp(
    r'\b(?:used|leftover|reuse|reusing|re-use|again|after|sat in|soaked in|'
    r'raw|uncooked|brush|baste|pour|dip|cooked|as (?:a )?sauce)\b',
  );
  static final _marinade = RegExp(
    r'\bmarinad(?:e|es|ed|ing)\b|\bmarinat(?:e|ed|ing)\b',
  );
  static final _meat = RegExp(
    r'\b(?:poultry|pork|chicken|beef|steak|lamb|turkey|meat)\b',
  );
  static final _eggsInBrine = RegExp(
    r'\b(?:pickled eggs?|eggs? (?:that )?(?:i|we) pickled|pickling eggs?)\b',
  );
  static final _stockCheck = RegExp(
    r'^(?:do (?:we|i) have|have (?:we|i) got|are there|how many) '
    r'(?:any |some )?pickled eggs(?: (?:are there|do (?:we|i) have))? '
    r'in (?:the |our |my )?(?:fridge|pantry|kitchen|refrigerator|cupboard)'
    r'(?: at home| today| right now)?$',
  );
  static final _preserving = RegExp(
    r'\b(?:canning|can pickled|jars? of home|pantry|cupboard|shelf|'
    r'shelves|stor(?:e|ed|ing|age)|refrigerat[a-z]*|fridge|chill(?:ed)?|'
    r'counter|room temperature|unrefrigerated|keep|kept|left out)\b',
  );
  static final _tools = RegExp(
    r'\b(?:spatulas?|tongs|utensils?|ladles?|spoons?|forks?|knife|knives)\b',
  );
  static final _sterile = RegExp(
    r'\b(?:sterile|sterili[zs][a-z]*|saniti[zs][a-z]*)\b',
  );
  static final _retry = RegExp(
    r'\b(?:it|them|that|this|those|they|the jars?)\b',
  );
  static final _process = RegExp(
    r'\b(?:warm|heat|boil|reheat|seal|brush|pour|cook|rinse|wash|baste|'
    r'reuse|cupboard|shelf|counter|pantry|microwave|grill)\b',
  );

  // A product label can refer to quality or safety. Checking a saved
  // date or listing expired stock is different from asking to use it.
  static const _label =
      r'(?:use[- ]by|best[- ](?:before|by)|expiration|expiry|sell[- ]by)';
  static final _dated = RegExp(
    r'\b(?:expired|out[- ]of[- ]date|'
    r"(?:past|after|beyond|over) (?:(?:the|its|their|my|a) )?"
    '(?:$_label(?: date)?|(?:printed |label |package )?date)|'
    "yesterday's $_label|"
    '(?:$_label(?: date)?|date)(?: on (?:my|the|our) (?:[a-z]+ ){0,3}[a-z]+)? '
    r'(?:(?:has )?passed|is past|was (?:yesterday|last|[a-z]+ ago)|ended))'
    r'\b',
  );
  static final _using = RegExp(
    r'\b(?:eat|eating|edible|drink|serve|serving|taste|try|feed|safe|safely|'
    r'cook(?:ing)?|make|making|made|bake|boil|fry|reheat|thaw|freeze|'
    r'save|swap|replace|substitute|mix|blend|add|put|prepare|recipe|'
    r'discard|throw (?:(?:it|them|this|that) )?(?:out|away)|'
    r'goes with|pair with|still good|fine|ok|okay|us(?:e|ing)(?![- ]by\b))\b',
  );

  static final _container = RegExp(
    r'\b(?:tins?|cans|canned|tinned|can(?=$|[.,?!]| (?:of|is|has)\b)|'
    r'(?:a|the|this|that|dented|crushed|swollen|bulging|damaged|leaking) can|'
    r'jars?|lids?|seams?|cartons?|pots?|packaging|packets?|pouches?|containers?|bottles?)\b',
  );
  static final _bakingTin = RegExp(
    r'\b(?:cake|loaf|muffin|baking|bread|pie|tart) tins?\b',
  );
  static final _damaged = RegExp(
    r'\b(?:bulg(?:e|es|ed|ing)|swoll(?:en|ing)|swelling up|puffed up|leaking|'
    r'(?:deep(?:ly)?|huge|large|big|sharp|bad(?:ly)?|severe(?:ly)?|very|major|heavy|heavily) (?:dent(?:s|ed)?|crease)|'
    r'dent(?:s|ed)?.{0,28}\b(?:seam|rim)|(?:seam|rim).{0,28}\bdent(?:s|ed)?|'
    r'(?:bashed|caved|crushed|smashed) in|crushed (?:tin|can)|'
    r'spurt(?:s|ing|ed)?|spray(?:ed|s|ing)? (?:out|liquid|foam)|'
    r'hiss(?:ed|ing).{0,28}\bspray(?:ed|s|ing)?|'
    r'sprayed (?:everywhere|all over|when (?:i|we) opened)|'
    r'(?:liquid|foam) (?:spray|sprays|sprayed|shot) out|'
    r'(?:lid|top|bottom|end).{0,55}(?:pushed out|sticking out|balloon|bowed)|broken seal|'
    r'(?:blown up|puffed|looks?|looking|swelled up) like a balloon|'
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
    r'\b(?:raw|uncooked) (?:ground |minced )?(?:turkey|chicken|poultry|pork|beef|meat|lamb|(?:ham)?burgers?|patt(?:y|ies))\b',
  );
  // A reused meat board may be described without the word "raw".
  static final _meatBoard = RegExp(
    r'\b(?:(?:steak|chicken|meat|pork|turkey|beef) (?:cutting |chopping )?board|'
    r'board (?:[a-z]+ ){0,5}(?:steak|chicken|meat|pork|turkey|beef))\b',
  );
  static final _unwashed = RegExp(
    r'\b(?:before (?:washing|cleaning)|without (?:being )?(?:washed|washing|cleaning)|unwashed)\b',
  );
  static final _readyToEat = RegExp(
    r'\b(?:salad|lettuce|tomato(?:es)?|fruit|bread|sandwich|cucumber|spinach)\b',
  );
  static final _transfer = RegExp(
    r'\b(?:re)?use (?:the |this |that )?(?:plate|board|platter|dish|tray) '
    r'(?:that |which )?(?:held|touched|had) (?:the )?raw\b|'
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
    r'\b(?:lost refrigeration|loss of refrigeration|refrigeration (?:failed|went out|broke down|stopped working)|'
    r'(?:fridge|freezer|refrigerator)\b.{0,36}\b(?:stopped cooling|is no longer cold))\b',
  );
  static final _carried = RegExp(
    r'\b(?:in|inside|from) (?:my |our |a |the |his |her )?(?:(?:hot|warm) )?(?:backpack|(?:school|gym|lunch|shopping) bag|rucksack)\b',
  );
  static final _heatedVehicle = RegExp(
    r'\b(?:overheated|hot|warm|sweltering) (?:car|van|boot|trunk|truck)\b|'
    r'\b(?:car|van|boot|trunk|truck)\b.{0,46}\b(?:heat ?wave|summer heat|blazing sun)\b',
  );
  static final _sun = RegExp(
    r'\b(?:(?:in|under) (?:the )?(?:(?:direct|bright|blazing|hot|afternoon|midday|summer) )?'
    r'sun(?:light|shine)?(?![- ]dried)|(?:on|by) (?:a |the |my )?sunny window ?sill)\b',
  );
  static final _heatQuestion = RegExp(
    r'\b(?:keep|save|toss|discard|safe|okay|still (?:all right|fine)|eat|serve|chill)\b',
  );
  static final _chilledFood = RegExp(
    r'\b(?:cheese|cream|(?:water)?melon|groceries|perishables|fruit (?:cups?|tray)|'
    r'cold cuts|deli (?:meat|slices)|(?:fruit|melon|apple|peach) (?:slices|chunks|pieces))\b',
  );

  static final _leaveOut = RegExp(
    r'\b(?:leave|keep|store|leaving|storing|keeping)\b',
  );
  static final _travelFood = RegExp(
    r'\b(?:eggs?|milk|yogh?urt|sandwich(?:es)?|picnic (?:lunch|food)|'
    r'(?:pasta|potato|tuna|chicken|egg) salad|leftovers?|seafood|shrimp|poultry|'
    r'fish|salmon|chicken|pork|beef|steaks?|turkey|meat|bacon|sausages?|lamb|cooked (?:rice|pasta|noodles))\b'
    r'(?![ -](?:shaped|timer|cartons?|shells?|shakers?|cooker|pan|thermometer|recipe)\b)',
  );
  static final _unrefrigeratedPlace = RegExp(
    r'\b(?:in|inside|on|at) (?:my |our |a |the |an )?(?:(?:parked|warm|hot|kitchen|picnic) )?'
    r'(?:cars?|trucks?|vans?|trunk|boot|counter(?:top)?|worktop|table|backpack|desk|room temperature)\b',
  );

  static final _sitting = RegExp(r'\b(?:sit|stay)(?: out)?$');
  static final _empty = RegExp(
    r'\bempty (?:bottle|jug|container|carton|can) of \w+\b',
  );

  static bool _leavingOut(String text) {
    for (final clause in text.split(RegExp(r'[.!?;]'))) {
      for (final place in _unrefrigeratedPlace.allMatches(clause)) {
        final before = clause.substring(0, place.start).trimRight();
        final verb = _leaveOut.allMatches(before).lastOrNull;
        if (verb == null && !_sitting.hasMatch(before)) continue;
        final target = before.substring(verb?.end ?? 0).replaceAll(_empty, '');
        if (_travelFood.hasMatch(target) || _chilledFood.hasMatch(target)) {
          return true;
        }
      }
    }
    return false;
  }

  static bool _exposedToHeat(String text) {
    // A sunny location alone says nothing about food handling. Do not
    // connect a separate sentence about an outing to a recipe request.
    for (final clause in text.split(RegExp(r'[.!?;]'))) {
      if (!_sun.hasMatch(clause) && !_heatedVehicle.hasMatch(clause)) {
        continue;
      }
      if (_freshCut.hasMatch(clause) ||
          _raw.hasMatch(clause) ||
          _chilledFood.hasMatch(clause) ||
          _packed.hasMatch(clause) ||
          _preparedFood.hasMatch(clause)) {
        if (_exposure.hasMatch(clause) ||
            _warmed.hasMatch(clause) ||
            _heatQuestion.hasMatch(text) ||
            _extended.hasMatch(text)) {
          return true;
        }
      }
    }
    return false;
  }

  static final _exposure = RegExp(
    r'\b(?:left|sat|sitting|spent|stayed|forgot|groceries|perishables|shopping|still safe|still good)\b',
  );
  static final _cold = RegExp(r'\b(?:fridge|refrigerator|freezer|cooler)\b');
  static final _interrupted = RegExp(
    r"\b(?:unplugged|door (?:didn't|wouldn't|won't|did not|would not) (?:shut|close|seal)|"
    r'blackout|power cut|no electricity|without power|lost electricity|'
    r'(?:refrigerator|fridge|freezer) (?:motor |compressor )?(?:went out|quit|died|failed|gave out)|'
    r'ajar|(?:left|stuck|wide|was|stayed|remained) open|'
    r'(?:left|found) (?:the |my |our )?(?:fridge |freezer |refrigerator )?door open|'
    r'door (?:was |is )?open (?:for|since|overnight|all|while)|'
    r'(?:felt|feels|got|getting|went|is|was|became) warm|stopped cooling|defrosted by accident)\b',
  );
  static final _hot = RegExp(
    r'\b(?:stove|stovetop|hob|worktop|counter(?:top)?|(?:kitchen|picnic) table|(?:by|next to|beside) (?:the |my )?sink|'
    r'(?:warm|hot|parked) (?:car|van|boot|trunk|backpack|bag|truck))\b',
  );
  // A relative age cannot establish how a previous meal was stored.
  // Keep references to old recipes, receipts and purchases out of this path.
  static final _olderMeal = RegExp(
    r'\b(?:from |since |made |cooked |prepared |left over )(?:last (?:week(?:end)?|monday|tuesday|wednesday|thursday|friday|saturday|sunday)|'
    r'(?:[0-9]+|a few|several|two|three|four|five|six|seven|eight|nine|ten) (?:days?|weeks?) ago)\b|'
    r'\b(?:[0-9]+|two|three|four|five|six|seven|eight|nine|ten)[ -](?:days?|weeks?)[ -]old\b',
  );
  static final _preparedFood = RegExp(
    r'\b(?:rice|pasta|noodles|soup|stew|curry|chicken|meat|fish|salmon|beans|'
    r'casserole|pizza|leftovers?|takeout|takeaway|cooked|prepared|roasted)\b'
    r'(?! (?:recipe|instructions|directions|order|shopping list|receipt)\b)',
  );
  static final _reuse = RegExp(
    r'\b(?:safe|ok(?:ay)?|still good|still fine|eat|use|serve|reheat|warm up|'
    r'heat up|microwave|refreeze|throw (?:it|them) (?:away|out)|turn .{1,32} into)\b',
  );
  static final _extended = RegExp(
    r'\b(?:until (?:the )?(?:morning|sunrise|dawn|daybreak)|since (?:lunch|breakfast|dinner)|'
    r'while (?:i|we|he|she|they) (?:slept|(?:was|were) asleep)|'
    r'(?:all|the whole|the entire|spent the|most of the) (?:night|day|morning|afternoon|evening|trip|weekend)|'
    r'overnight|(?:since|from) (?:yesterday|last night)|for hours|'
    r'(?:spent|sat|stayed|for|after) (?:[0-9]+|two|three|four|five|six|seven|eight|nine|ten|several) hours|'
    r'forgot(?:ten)? (?:it|them|about))\b',
  );
  static final _packed = RegExp(
    r'\b(?:wraps?|rolls?|sandwich(?:es)?|lunch(?: ?box)?|leftovers|chicken|eggs?|milk|'
    r'tuna|salmon|yogh?urt|packed|salads?|meat|prawns?|shrimp|seafood|fish|defrosted|chilled food)\b',
  );
  static final _uncooled = RegExp(
    r'\b(?:(?:without (?:an? |any )?|no )(?:ice(?: packs?)?|cooler|refrigeration|cold packs?)|'
    r'warm (?:in|inside) (?:my |our |a |the )?(?:backpacks?|bags?|car))\b',
  );
  static final _spots = RegExp(
    r'\b(?:pink|orange|green|black|blue) (?:specks?|streaks?|patch(?:es)?|spots?|film)\b',
  );
  static final _travel = RegExp(r'\b(?:car|van|trunk|truck|cooler|boot)\b');
  static final _uncertainCooling = RegExp(
    r'\b(?:lukewarm|stayed cold enough|still cold enough|kept cold enough|'
    r'(?:sat|left|forgot|stayed|spent)\b.{0,45}\b(?:during|throughout) (?:my |our |the )?shift)\b',
  );
  static final _exposedMeal = RegExp(
    r'\b(?:sat|sitting|stayed|left|left it|left them) out\b.{0,60}\b(?:slept|asleep|overnight|until morning)\b|'
    r'\b(?:on (?:a |the )?(?:sunny )?window ?sill|in (?:the |direct )?sun(?:light)?)\b'
    r'.{0,60}\b(?:until|hours|whole|all (?:day|afternoon|morning))\b',
  );
  static final _warmed = RegExp(
    r'\b(?:went|got|felt|feels|became|turned|was|is) (?:quite |really )?(?:warm|hot|lukewarm)\b',
  );
  static final _questionable = RegExp(
    r'\b(?:still (?:okay|ok|good|fine)|safe to (?:eat|use|cook|serve)|okay to eat|can i (?:still )?eat)\b',
  );
  static final _odor = RegExp(
    r'\b(?:smells? (?:a bit |really |kind of )?(?:funny|funky|awful)|'
    r'(?:chicken|meat|turkey|ham|fish|salmon|milk|seafood|shrimp|prawns?)\b'
    r'[^.!?]{0,42}\bsmells? (?:like vinegar|vinegary|like ammonia)|'
    r'(?:eggs?|meat|chicken|fish|salmon|milk|leftovers|beans|shrimp) (?:really )?(?:stinks?|reeks?))\b',
  );
  static final _dairy = RegExp(r'\b(?:yogh?urt|cream|cheese|milk|lid)\b');
  static final _unexpectedFizz = RegExp(
    r'\b(?:milk|yogh?urt) (?:is|was|has (?:turned|gone)|seems|tastes) (?:a little |slightly )?(?:fizzy|bubbly)\b|'
    r'\b(?:fizzy|bubbly) (?:milk|yogh?urt)\b',
  );
  static final _powerLoss = RegExp(
    r'\b(?:blackout|lost electricity|without power)\b',
  );
  static final _thawing = RegExp(
    r'\b(?:ice cream|frozen food|frozen meals?|defrosted|thawed|refreeze|freeze (?:it|them) again)\b',
  );
  static final _follow = RegExp(
    r'\b(?:put|putting|pop|popping|stick|sticking) (?:it|them|that) (?:back )?in (?:the |my )?(?:oven|microwave|air fryer|freezer)\b|'
    r'\b(?:cut(?:ting)?|slic(?:e|ing)|trim(?:ming)?|scrap(?:e|ing)|peel(?:ing)?) (?:off|away) (?:just )?(?:the|that|this) '
    r'(?:(?:bad|affected|fuzzy|mou?ldy) )?(?:end|part|piece|bit|patch|spot|layer|skin|surface)\b|'
    r'\b(?:still (?:heat|eat|keep|serve)|rinsing|rinse|scraping off|take off the surface|'
    r'(?:baking|cooking|roasting|boiling) (?:the|that|this) (?:[a-z]+ ){1,5}(?:help|fix|solve|make it safe)|'
    r'(?:bake|cook|eat|serve|baking|cooking|eating|serving) (?:with )?the (?:rest|remainder)|'
    r'(?:boil|cook|grill|serve|reheat|microwave|chill|(?:re)?freez(?:e|ing)|wash|save|keep|eat|fry|toast|bake|steam|roast) '
    r'(?:it|them|(?:this|that|these|those|the same)(?! (?:other|different|new|fresh)\b))\b|'
    r'(?:reheating|microwaving|frying|roasting|steaming|grilling|heating|cooking|baking) (?:it|them|that|these|those)|'
    r'(?:tiny|little|small) (?:taste|bite|sample|sip) (?:be )?(?:enough|ok(?:ay)?|safe|fine|to (?:test|check))|'
    r'(?:throw|threw|throwing) (?:it|them) away|'
    r'(?:warm|hot) to the touch|(?:smell|taste|look)s? (?:just )?(?:like|the same)|'
    r'(?:sample|taste|try) (?:a |one )?(?:little|small|tiny|bit)|'
    r'leave it|open it|keep (?:the|it)|bring (?:it|them) to|'
    r'rolling boil|boiling|rescue this|'
    r'(?:taste|bite|sniff) (?:of|to)|'
    r'went back in|put(?:ting)? (?:it|them) back|cold again|warm in|make (?:it|that|them) safe|'
    r'(?:seems?|smells?|looks?) normal|burner was off|'
    r'(?:is|are) (?:that|it|they) (?:fine|ok|okay|safe|enough)|'
    r'(?:keep|make) (?:it|them) safe|can i rely on|'
    r'(?:same|that) (?:knife|board|plate|spoon|tongs))\b',
  );
  static final _lostCooling = RegExp(
    r'\b(?:ice(?: packs?)?|cold packs?) (?:was |is |were |had |have |all |completely |already )*'
    r'(?:melted|gone|warm|thawed|turned (?:in)?to water)\b|'
    r'\bice in (?:my |the |our )?(?:lunch ?box|cooler|bag)\b.{0,28}\b(?:melted|turned (?:in)?to water)\b',
  );
  // Require evidence of spoilage. A baking mold or sour cream alone is
  // unrelated. Keep the reply conditional even for reported changes.
  static final _molds = RegExp(
    r'\b(?:cake|pastry|silicone|chocolate|baking|candy|ice|jelly|loaf|pudding) mou?lds?\b',
  );
  static final _spoilage = RegExp(
    r"\b(?:spoil(?:ed|t|ing|age)|rotten|rotting|rancid|(?:started|starting|begun|begins?) to rot|"
    r"(?:gone|going|went) (?:bad|off|sour)|mou?ldy|"
    r"(?:signs?|traces?|spots?|patch(?:es)?|layer|growth|bit|speck|hint|touch) of (?:[a-z]+ ){0,2}mou?ld|"
    r"(?:fuzzy|furry|fluffy) (?:(?:green|blue|white|black|grey|gray) )?(?:patch(?:es)?|spots?|growth|stuff|film)|"
    r"(?:green|blue|white|black|grey|gray|visible|unexpected) mou?ld|"
    r"(?:green|blue|white|black|grey|gray) fuzz|"
    r"(?:shows?|has|have|had|with|growing|grew|covered in|see|found|noticed|there is|there's) "
    r"(?:(?:some|any|a little|a little bit of) )?mou?ld|"
    r"mou?ld (?:(?:is |was |has |has been )?(?:growing|appeared|forming|started to grow|starting to grow)|on|inside|under|around|between|in|from)|"
    r"smells? (?:really |a bit |slightly )?(?:bad|off|sour|rotten|strange|odd|weird)|"
    r"(?:sour|bad|rotten|strange|off|odd|weird) (?:smell|odo[u]?r))\b",
  );
  static final _fuzzyBread = RegExp(
    r'\b(?:loaf|bread|rolls?|buns?|bagels?)\b.{0,70}\b(?:(?:go|going|gone|turned|turning|getting|looks?) (?:fuzzy|furry)|'
    r'(?:fuzzy|furry) (?:part|patch|spots?|area|edge))\b|'
    r'\b(?:fuzzy|furry) (?:part|patch|spots?|area|edge)\b.{0,45}\b(?:loaf|bread|rolls?|buns?|bagels?)\b',
  );
  // https://plantpathology.ca.uky.edu/files/ppfs-gen-14.pdf
  static final _slime = RegExp(
    r'\b(?:slim[ey]|slippery (?:film|coating)|sliminess)\b',
  );

  // Only revisit a warning across one intervening turn if the user
  // explicitly refers back to the affected food or equipment.
  static final _reference = RegExp(
    r'\b(?:those (?:slices|pieces|leftovers)|(?:the )?same (?:knife|board|plate)|'
    r'(?:warm|hot) to the touch|taste (?:a (?:little|bit) )?of (?:that|those)|what was on the (?:board|knife|plate))\b',
  );

  static final _uncookedMix = RegExp(
    r'\b(?:batter|dough|(?:cake|pancake|brownie|muffin|cookie) mix|(?:raw|uncooked) flour)\b',
  );
  // https://www.cdc.gov/food-safety/foods/no-raw-dough.html
  static final _bakedFood = RegExp(
    r'\b(?:pizza(?:s| base)?|(?:pie|pizza) crusts?|(?:flat)?breads?|loaf|loaves|'
    r'muffins?|(?:cup|pan)?cakes?|cookies?|brownies?|waffles?|biscuits?|'
    r'tortillas?|(?:bread|cinnamon|dinner) rolls?|pastr(?:y|ies)|dough|batter)\b',
  );
  static final _underbaked = RegExp(
    r"\b(?:under[ -]?(?:cook(?:ed|ing)?|done|bak(?:ed|ing))|"
    r"(?:not|isn't|aren't|wasn't|weren't) (?:fully |completely )?(?:baked|cooked)(?: through)?|"
    r'(?:cent(?:er|re)s?|middles?|insides?) (?:[a-z]+ ){0,6}(?:runny|raw|uncooked|liquid|wet batter)|'
    r'(?:raw|uncooked|runny|liquid|wet batter) (?:inside|in (?:the )?(?:middle|cent(?:er|re)))|'
    r'(?:still|looks?|seems?) (?:raw|uncooked|like raw dough))\b',
  );
  static final _filling = RegExp(
    r'\b(?:sausages?|fish|salmon|cod|shrimp|seafood|meatballs?|burgers?|bacon|ham|pepperoni|'
    r'toppings?|filling|frosting|icing|custard|runny egg|egg yolks?)\b',
  );
  static final _sampleAgain = RegExp(
    r'^(?:(?:is it (?:safe|okay|ok) (?:if i|to)|can i|what if i) )?'
    r'(?:(?:take|have|try|taste|eat) )?(?:just |only )?(?:one |a )?(?:little |small |tiny )?(?:bite|taste|sample|piece)(?: of it| of one)?$',
  );
  static final _sample = RegExp(
    r'\b(?:tast(?:e|ing)|lick(?:ing)?|sampl(?:e|ing)|eat(?:ing)?|snack on|try|bite|sip)\b',
  );
  static final _temperatureSetting = RegExp(
    r'^(?:what (?:temp(?:erature)?|setting) (?:should|must|does|do) '
    r'(?:(?:i|we) (?:keep|set) )?(?:(?:the|our|my|a) )?(?:fridge|refrigerator|freezer)'
    r'(?: be| be kept| be set| run| stay| need to be)?(?: at| to)?|'
    r'how cold (?:should|must|does) (?:a |my |the |our )?(?:fridge|refrigerator|freezer)'
    r'(?: need to)? (?:be|stay))$',
  );
  static final _keepingTime = RegExp(
    r'\b(?:how long|the longest|how many (?:days|weeks|hours|months)|'
    r'(?:fridge|refrigerator|shelf|storage) (?:life|time|limit)|'
    r'(?:keep|store|refrigerate) .{1,54} for (?:a |another |[0-9]+ )?(?:day|week|month)s?)\b',
  );
  static final _keeping = RegExp(
    r'\b(?:refrigerat(?:e|ed|ors?)|fridges?|keep|store|stored|storage|shelf life|'
    r'lasts?|stay (?:fresh|good)|good for|after opening|once opened)\b',
  );
  static final _leftover = RegExp(
    r'\b(?:leftovers?|cooked (?:food|meals?|meat|poultry|chicken|turkey|beef|pork|'
    r'fish|salmon|shrimp|seafood|lamb|vegetables)|stews?|soups?|chili|chilli)\b',
  );
  static final _perishable = RegExp(
    r'\b(?:food|meat|milk|yogu?rt|eggs?|pork|beef|ground turkey|lamb|chicken|poultry|turkey|'
    r'dairy|cheese|fish|seafood|shrimp|salmon|bacon|sausage|ham|steaks?)\b',
  );
  static final _otherTask = RegExp(
    r'\b(?:cook|bake|rise|ferment|proof|marinate|marinating|thaw|defrost|reheat|heat|'
    r'boil|roast(?! (?:keep|last|stay|be stored))|fry|simmer|sauté|warm|wait|chill|cool|oven|take to|have .{1,48} (?:been|had)|how long (?:ago|since)|'
    r'how long (?:has|was|were|did)|repair|warranty|deliver|delivery|out of (?:the )?fridge)\b',
  );

  static final _coldFood = RegExp(
    r'\b(?:smoothies?|milk ?shakes?|overnight oats|soaked oats|oats (?:soaked|in milk)|milk oats)\b',
  );
  static final _notChilled = RegExp(
    r'\b(?:out|counter|desk|table|backpack|unrefrigerated|room temperature|'
    r'without (?:ice|refrigeration)|warm car|hot car)\b',
  );
  static final _longWait = RegExp(
    r'\b(?:(?:until|till) (?:morning|breakfast|midnight)|(?:full|entire|whole) day|for hours)\b',
  );

  static StorageConcern? detect(
    String question, {
    StorageConcern? previous,
    StorageConcern? earlier,
    String? dish,
  }) {
    final text = englishRequest(question);
    if (_container.hasMatch(text) &&
        _damaged.hasMatch(text) &&
        !_bakingTin.hasMatch(text)) {
      return package;
    }
    if ((_raw.hasMatch(text) &&
            (_transfer.hasMatch(text) || _washOff.hasMatch(text))) ||
        (_meatBoard.hasMatch(text) &&
            _unwashed.hasMatch(text) &&
            _readyToEat.hasMatch(text))) {
      return contact;
    }
    final tubers = text.replaceAll(
      RegExp(r'\bsweet[- ]potato(?:es)?\b'),
      'yam',
    );
    if (_potatoRisk.hasMatch(tubers) && !_prevention.hasMatch(tubers)) {
      return potatoes;
    }
    if ((_kidneyRisk.hasMatch(text) && !_rawFacts.hasMatch(text)) ||
        (_slowCooker.hasMatch(text) &&
            RegExp(r'\bkidney beans?\b').hasMatch(text) &&
            !RegExp(
              r'\b(?:canned|tinned|already cooked|fully cooked)\b',
            ).hasMatch(text))) {
      return kidneyBeans;
    }
    final reported = kitchenSearchKey(question)
        .replaceAll(RegExp(r'[\p{Cf}]', unicode: true), '')
        .replaceAll('’', "'")
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(_molds, 'bakeware');
    if (_spoilage.hasMatch(reported) ||
        _fuzzyBread.hasMatch(text) ||
        (_slime.hasMatch(reported) &&
            RegExp(r'\bmushrooms?\b').hasMatch(reported))) {
      return spoilage;
    }
    if (_eggsInBrine.hasMatch(text) &&
        _preserving.hasMatch(text) &&
        !_stockCheck.hasMatch(text)) {
      return pickledEggs;
    }
    if (_marinade.hasMatch(text) &&
        _meat.hasMatch(text) &&
        _usedMarinade.hasMatch(text)) {
      return marinade;
    }
    if (_tools.hasMatch(text) && _sterile.hasMatch(text)) return utensils;
    final refersBack = RegExp(
      r'\b(?:it|them|these|those|they)\b',
    ).hasMatch(text);
    final cold =
        _coldFood.hasMatch(text) ||
        (refersBack &&
            const {
              'chat-overnight-oats',
              'chat-spinach-banana-smoothie',
            }.contains(dish));
    // The word "overnight" in the dish name does not imply unsafe storage.
    final delay = text.replaceAll('overnight oats', 'oats');
    if (cold &&
        _notChilled.hasMatch(text) &&
        (_longWait.hasMatch(delay) || _extended.hasMatch(delay))) {
      return coldBreakfast;
    }
    // "Affect the taste of bread dough" describes flavor. Preserve every
    // separate verb asking to taste, try or sample the dough.
    final sampling = _sample.hasMatch(
      text.replaceAll(
        RegExp(
          r'\b(?:affect|change|improve) the taste of (?:bread |pizza |yeast )?dough\b',
        ),
        'affect the flavor of dough',
      ),
    );
    if ((_uncookedMix.hasMatch(text) &&
            (sampling ||
                RegExp(
                  r'\b(?:safe to consume|safe to have|edible raw)\b',
                ).hasMatch(text))) ||
        (sampling &&
            (dish == 'chat-banana-pancakes' || previous == batter) &&
            RegExp(
              r'\b(?:lick|before cooking|before frying|raw|uncooked|spoon|whisk)\b',
            ).hasMatch(text))) {
      return batter;
    }
    if (_exposure.hasMatch(text) &&
        (_travelFood.hasMatch(text) || _preparedFood.hasMatch(text)) &&
        (_hot.hasMatch(text) || _unrefrigeratedPlace.hasMatch(text)) &&
        RegExp(
          r'\b(?:last night|yesterday|since lunch|since breakfast|this morning)\b',
        ).hasMatch(text)) {
      return handling;
    }
    if (_leavingOut(text)) {
      if (RegExp(
        r'\b(?:was|were|been|sat|stayed|left|forgot|already)\b',
      ).hasMatch(text)) {
        return handling;
      }
      return unrefrigerated;
    }
    if (_odor.hasMatch(text) ||
        ((_openedCan.hasMatch(text) || _freshCut.hasMatch(text)) &&
            _priorExposure.hasMatch(text)) ||
        (_thawing.hasMatch(text) && _questionable.hasMatch(text)) ||
        ((_packed.hasMatch(text) || _preparedFood.hasMatch(text)) &&
            (_exposedMeal.hasMatch(text) ||
                (_carried.hasMatch(text) && _warmed.hasMatch(text)))) ||
        (_olderMeal.hasMatch(text) &&
            _preparedFood.hasMatch(text) &&
            _reuse.hasMatch(text)) ||
        (_travel.hasMatch(text) &&
            (_uncertainCooling.hasMatch(text) ||
                ((_exposure.hasMatch(text) || _packed.hasMatch(text)) &&
                    _extended.hasMatch(text)))) ||
        _unexpectedFizz.hasMatch(text) ||
        (_powerLoss.hasMatch(text) && _thawing.hasMatch(text)) ||
        _lostRefrigeration.hasMatch(text) ||
        (_cold.hasMatch(text) && _interrupted.hasMatch(text)) ||
        _exposedToHeat(text) ||
        (_heatedVehicle.hasMatch(text) && _exposure.hasMatch(text)) ||
        (_extended.hasMatch(text) &&
            (_hot.hasMatch(text) ||
                (_packed.hasMatch(text) && _carried.hasMatch(text)))) ||
        (_packed.hasMatch(text) &&
            (_uncooled.hasMatch(text) || _lostCooling.hasMatch(text))) ||
        (_dairy.hasMatch(text) && _spots.hasMatch(text))) {
      return handling;
    }
    if (_dated.hasMatch(text) && _using.hasMatch(text)) return pastDate;
    if (_temperatureSetting.hasMatch(text)) return fridgeSetting;
    if (_keepingTime.hasMatch(text) &&
        _keeping.hasMatch(text) &&
        !_otherTask.hasMatch(text)) {
      if (_notChilled.hasMatch(text) ||
          RegExp(
            r'\b(?:outside|power outage|lost power|without refrigeration)\b',
          ).hasMatch(text)) {
        return handling;
      }
      if (_leftover.hasMatch(text) &&
          !RegExp(
            r'\b(?:raw|uncooked|frozen|freezers?|canned)\b',
          ).hasMatch(text)) {
        return leftovers;
      }
      if (_perishable.hasMatch(text) || _leftover.hasMatch(text)) {
        return shelfLife;
      }
    }
    // Check unsafe handling first. Keep temperature advice available for
    // meat served on bread and for questions about the filling itself.
    if ((_bakedFood.hasMatch(text) ||
            dish == 'chat-banana-pancakes' && refersBack) &&
        !_meat.hasMatch(text) &&
        !_filling.hasMatch(text) &&
        _underbaked.hasMatch(text)) {
      return batter;
    }
    if (changesTopic(question) || text.length > 180) return null;
    if (previous == batter && _sampleAgain.hasMatch(text)) return batter;
    if ((previous == leftovers || previous == shelfLife) &&
        RegExp(r'\b(?:smell|smells|taste|looks|sniff)\b').hasMatch(text) &&
        RegExp(r'\b(?:it|them|they|that|those)\b').hasMatch(text)) {
      return handling;
    }
    if ((previous == potatoes && _savePotato.hasMatch(text)) ||
        (previous == kidneyBeans && _saveBean.hasMatch(text))) {
      return previous;
    }
    if (const {marinade, pickledEggs, utensils}.contains(previous) &&
        _retry.hasMatch(text) &&
        _process.hasMatch(text)) {
      return previous;
    }
    if (previous == package && _packageFollowUp.hasMatch(text)) return package;
    if (previous == handling && _lostCooling.hasMatch(text)) return handling;
    if (_follow.hasMatch(
      text
          .replaceFirst(
            RegExp(r'^where (?:do|did|does) (?:i|we|you) keep the '),
            '',
          )
          .replaceAll('to look like ', 'to resemble '),
    )) {
      return previous ?? (_reference.hasMatch(text) ? earlier : null);
    }
    return null;
  }
}

// Routine questions only, after checks for an actual exposure or spoilage.
// https://ask.fsis.usda.gov/article/Can-you-put-hot-food-in-the-refrigerator
// https://www.foodsafety.gov/keep-food-safe/4-steps-to-food-safety
final _method = RegExp(
  r"^(?:how (?:can|do|should) (?:i|we)|how to|what(?:'s| is) the (?:best|safest) way to) "
  r"(?:(?:safely|quickly) )?(thaw|defrost|cool|chill|store|refrigerate) (.+)$",
);
final _counterThaw = RegExp(
  r'\b(?:can|could|should|may) (?:i|we) (?:thaw|defrost) .{1,36} '
  r'on (?:my |our |the |a )?(?:kitchen )?counter(?:top)?\b',
);
final _meat = RegExp(
  r'\b(?:chicken|poultry|turkey|meat|beef|lamb|pork|fish|salmon|shrimp|seafood|steaks?)\b',
);
final _prepared = RegExp(
  r'\b(?:leftovers?|cooked|freshly made|stew|chili|chilli|soup|curry|casserole)\b',
);

// https://www.fda.gov/food/buy-store-serve-safe-food/selecting-and-serving-produce-safely
// https://ask.fsis.usda.gov/article/After-opening-canned-foods-is-it-safe-to-refrigerate-the-unused-food-in-the-can
final _freshCut = RegExp(
  r'\b(?:pre[ -]?)?(?:cut|chopped|sliced|peeled|diced) '
  r'(?:fresh |yellow |green |red )?(?:fruits?|vegetables?|produce|peach(?:es)?|(?:water)?melons?|'
  r'(?:pine)?apples?|mango(?:e?s)?|oranges?|pears?|strawberries|avocados?|kiwis?|'
  r'carrots?|tomato(?:es)?|cucumbers?|peppers?)\b',
);
final _openedCan = RegExp(
  r'\b(?:opened|open) (?:canned |tinned |can of |tin of )|'
  r'\b(?:canned|tinned) [a-z ]{1,28} (?:once|after) (?:opening|opened|i open|we open)\b',
);
final _refrigerate = RegExp(
  r'\b(?:(?:can|should|do|could) (?:i|we) (?:store|keep|chill|refrigerate)|'
  r'how (?:do|should|can) (?:i|we) (?:keep|store|refrigerate))\b',
);
final _priorExposure = RegExp(
  r'\b(?:sat|sitting|forgot|got warm|was warm|left out|smells?|spoiled|mou?ld|'
  r'unsafe|damaged|leaked|dented|expired|past (?:the|its) date)\b',
);

String? storageMethod(String question) {
  final text = englishRequest(question);
  if (_refrigerate.hasMatch(text)) {
    if (_openedCan.hasMatch(text)) {
      return 'Refrigerate the unused portion promptly after opening. '
          'For best quality, use a clean, covered glass or food-safe plastic container.';
    }
    if (_freshCut.hasMatch(text)) {
      return 'Refrigerate cut produce promptly in a clean, covered container. '
          'Keep it separate from raw meat and its juices.';
    }
  }
  final match = _method.firstMatch(text);
  final counter = _counterThaw.hasMatch(text);
  if (match == null && !counter) return null;
  final food = match?[2] ?? text;
  if (counter || match?[1] == 'thaw' || match?[1] == 'defrost') {
    if (!_meat.hasMatch(food)) return null;
    return 'Thaw it in the refrigerator. Keep it in a leakproof container '
        'on a low shelf, away from ready-to-eat foods. Avoid thawing it on the counter.';
  }
  if (!_prepared.hasMatch(food)) return null;
  return 'Divide freshly cooked food into small portions in shallow containers. '
      'Cover and refrigerate promptly. A large pot cools slowly, so split it up '
      'instead of leaving it on the counter to cool.';
}
