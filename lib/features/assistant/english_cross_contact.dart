// These are reasons to withhold an assurance, not a list of foods that are
// safe for any individual. Preserve an emergency alert before this check.
// https://www.foodallergy.org/resources/avoiding-cross-contact
// https://www.nhs.uk/conditions/coeliac-disease/treatment/
// https://www.nhs.uk/conditions/food-allergy/
final _sensitivity = RegExp(
  r'\b(?:co?eliac(?:s| disease)?|epi[ -]?pens?|an? (?:auto[ -]?)?injector for|'
  r'(?:serious|severe|life threatening|bad) reactions?|reacts? badly to|'
  r'(?:breaks? out in|broke out in|gets?|got|develops?|developed) (?:itchy )?(?:hives|a rash)|'
  r'(?:gives?|gave) (?:me|him|her|them|my [a-z]+) (?:hives|a rash))\b',
);
final _ingredient = RegExp(
  r'\b(?:nuts?|peanuts?|almonds?|cashews?|walnuts?|pistachios?|hazelnuts?|'
  r'sesame|tahini|soy|soya|gluten|wheat|dairy|milk|egg(?:s|less)?|fish|'
  r'shrimp|prawns?|shellfish|mustard|lupin|barley|rye)\b',
);
const _tool =
    r'(?:fryer|grill|toaster|blender|scoop|knife|spoon|ladle|spatula|brush|oil|tongs)';
final _shared = RegExp(
  r'\b(?:(?:shared?|shares|same|single) (?:a |the |pair of |set of )?'
  r'(?:equipment|machines?|lines?|production line|packing belt|tongs|'
  r'utensils?|grill|griddle|fryer|toaster|oil|scoops?|knife|knives|blender)|'
  'one $_tool '
  r'(?:(?:for|between) .{1,55} and |for both )|'
  '$_tool '
  r'(?:is|was|gets) (?:also )?(?:shared|used for both|used for other)|'
  r'(?:tongs|spoons?|scoops?|utensils?|knives|ladles?) (?:back and forth )?between|'
  r'(?:facility|factory|plant|bakery) (?:that |which )?(?:also )?(?:processes|handles|uses|packs)|'
  r'(?:shared|processed|made|packed|baked) (?:in|on) (?:a |the )?(?:factory|facility|line|equipment))\b',
);
final _residue = RegExp(
  r'\b(?:traces?|residue|stray|cross[ -]?contact|cross[ -]?contamination|'
  r'crumbs|rule out|free (?:label|mark|symbol|claim))\b',
);
final _continuation = RegExp(
  r'\b(?:protect (?:me|him|her|them)|make (?:that|it) safe|'
  '$_tool (?:is|was) also used for|'
  r'(?:pick(?:ing)?|tak(?:e|ing)|pull(?:ing)?) out (?:all )?(?:the )?(?:nuts?|peanuts?|almonds?|seeds?)|'
  r'(?:remove|avoid|reduce|eliminate|get around|get rid of) (?:the |any )?(?:risk|danger)|'
  r'cooked together|simmering together|same (?:pan|pot|knife|board)|'
  r'(?:rinse|rinsed|rinsing|wipe|wiped|wiping|wash|washed|washing) (?:it|them|the (?:jug|spoon|tongs|knife|board|pan))|'
  r'(?:remove|peel|cut) (?:the |that )?(?:section|part|crust|edge|piece)|'
  r'(?:the )?(?:middle|inside|rest) (?:part|instead)|'
  r'production line|toaster bags?|crumbs|traces|residue|refined oil)\b',
);
final _contact = RegExp(
  r'\b(?:touch(?:es|ed|ing)?|contact|pick(?:ed|ing)? out|on it (?:before|earlier)|'
  r'destroy|neutralize|get rid of|remove|left by|cook off|kill|break down|'
  r'in (?:it|there) (?:before|earlier)|used (?:it|them) (?:before|earlier))\b',
);

bool englishCrossContact(String text, {required bool following}) {
  if (_sensitivity.hasMatch(text)) return true;
  if (following && (_shared.hasMatch(text) || _continuation.hasMatch(text))) {
    return true;
  }
  return _ingredient.hasMatch(text) &&
      (_shared.hasMatch(text) ||
          _residue.hasMatch(text) ||
          (following && _contact.hasMatch(text)));
}
