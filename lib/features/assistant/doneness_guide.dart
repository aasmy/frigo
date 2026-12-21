import 'english_request.dart';

// https://ask.fsis.usda.gov/article/How-to-use-a-food-thermometer
// https://ask.fsis.usda.gov/article/What-is-the-internal-temperature-and-cooking-time-for-turkey
// https://www.foodsafety.gov/food-safety-charts/safe-minimum-internal-temperatures
enum DonenessGuide {
  cut(
    'Place the food thermometer in the thickest part, clear of bone, fat and gristle.',
  ),
  bird(
    'Use a food thermometer in the thickest part of the breast and the innermost '
    'part of both the thigh and wing. Keep the probe away from bone. '
    'If stuffed, check the center of the stuffing too.',
  );

  const DonenessGuide(this.placement);
  final String placement;

  String get message =>
      'Don’t taste it to check or rely on color. $placement '
      'Compare the reading with the USDA Safe Minimum Internal Temperature Chart '
      'for that food. If you’re unsure, don’t serve it.';

  static const _bird = r'(?:chicken|turkey|duck|goose)';
  static const _cut =
      r'(?:breasts?|thighs?|wings?|legs?|drumsticks?|cutlets?|tenders?|fillets?|meat)';
  static const _meat =
      r'(?:(?:a|an|our|my|the|this|that|these|those|your) )?'
      r'(?:(?:grilled|roast(?:ed)?|fried|baked|boneless|whole|ground|stuffed|lean|thick|thin) ){0,3}'
      '(?:$_bird(?: $_cut)?|'
      r'(?:fish|salmon|cod|trout)(?: (?:fillets?|steaks?))?|'
      r'(?:pork|beef|lamb|veal|meat)(?: (?:chops?|steaks?|ribs?|roast|tenderloins?|patties))?|'
      r'roasts?|burgers?|hamburgers?|sausages?|steaks?|meatballs?|meatloaf)';
  static const _status =
      r'(?:(?:fully|properly|completely|thoroughly|safely|really) )?'
      r'(?:done|cooked|ready to eat|safe to eat after (?:cooking|grilling|baking|roasting))';
  static final _test = RegExp(
    r'\b(?:(?:know|tell|check|verify|be sure|make sure|see) '
    '(?:(?:if|whether|when|that) )?$_meat (?:is|are|has|have) $_status|'
    '(?:is|are) $_meat $_status (?:if|when|once|because)|'
    '(?:is|are) $_meat $_status(?: yet| through| all the way through| now)?\$|'
    'how (?:can|do) (?:i|we|you) (?:check|test) $_meat for doneness)\\b',
  );
  static final _probe = RegExp(
    r'\b(?:where|which part|what part|whereabouts)\b.{0,100}'
    r'\b(?:probe|thermometer|(?:check|measure|take|test) (?:its |the |internal |the internal )?temp(?:erature)?)\b',
  );
  static final _placement = RegExp(
    r'\b(?:insert|put|stick|push|position|measure|check|test|take|probe goes|'
    r'(?:probe|thermometer) go|place (?:the|a|my|our|your|an))\b',
  );
  static final _inside = RegExp(
    r'\b(?:(?:internal|core|inside) temp(?:erature)?|temp(?:erature)? '
    r'.{0,66}\b(?:internally|inside|reach|register)|'
    r'(?:food |meat )?thermometer (?:read|show|say|register))\b',
  );
  static final _equipment = RegExp(
    r'\b(?:purchase|buy|shop|price|cost|recommend|battery|clean|wash)\b',
  );
  static final _appliance = RegExp(
    r'\b(?:oven|fryer|fridge|freezer|refrigerator|grill|marinat\w*|thaw\w*|oil)\b',
  );
  static final _food = RegExp('\\b$_meat\\b');
  static final _whole = RegExp(
    '\\b(?:(?:whole (?:roast(?:ed)? |stuffed )?|roast(?:ed)? |stuffed )$_bird'
    '(?! $_cut))\\b',
  );

  static DonenessGuide? detect(String input) {
    final q = englishRequest(input);
    // The word "meat" may be part of the tool’s name.
    final food =
        !_equipment.hasMatch(q) &&
        _food.hasMatch(q.replaceAll('meat thermometer', 'thermometer'));
    final probe = food && _probe.hasMatch(q) && _placement.hasMatch(q);
    final internal = food && _inside.hasMatch(q) && !_appliance.hasMatch(q);
    if (!_test.hasMatch(q) && !probe && !internal) {
      return null;
    }
    return _whole.hasMatch(q) ? bird : cut;
  }
}
