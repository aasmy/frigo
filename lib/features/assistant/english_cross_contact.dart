// These are reasons to withhold an assurance, not a list of foods that are
// safe for any individual. Preserve an emergency alert before this check.
// https://www.foodallergy.org/resources/avoiding-cross-contact
// https://www.nhs.uk/conditions/coeliac-disease/treatment/
// https://www.nhs.uk/conditions/food-allergy/
const skinReactionGuidance =
    'Avoid the suspected food and contact a healthcare professional about the reaction. '
    'If the lips, mouth, tongue or throat suddenly swell, breathing or swallowing is difficult, '
    'or the person suddenly becomes dizzy, confused or very drowsy, call local emergency services now. '
    'I can’t make the call for you.';

final _skin = RegExp(r'\b(?:hives(?! of bees)|(?:itchy |raised |red )*rash)\b');
final _onset = RegExp(
  r'\b(?:developed|develops?|got|gets?|had|have|has|broke out in|breaking out in|'
  r'came out in|covered in|breaks? out in|gives?|gave|after|following|since|from)\b',
);

bool englishSkinReaction(String text) =>
    _skin.hasMatch(text) && _onset.hasMatch(text);

final _sudden = RegExp(
  r'\b(?:suddenly|all of a sudden|just (?:became|got)|out of nowhere)\b'
  r'[^.!?]{0,50}\b(?:dizzy|drowsy|confused|faint|lightheaded)\b|'
  r'\b(?:dizzy|drowsy|confused|faint|lightheaded) (?:all of a sudden|out of nowhere)\b',
);
final _exposure = RegExp(
  r'\b(?:allerg\w*|ate|eaten|eating|drank|drinking|tasted|tasting|reaction)\b',
);

bool englishReactionAlert(String text, {required bool following}) =>
    _sudden.hasMatch(text) &&
    (following || _skin.hasMatch(text) || _exposure.hasMatch(text));

final _sensitivity = RegExp(
  r'\b(?:co?eliac(?:s| disease)?|epi[ -]?pens?|an? (?:auto[ -]?)?injector for|'
  r'(?:serious|severe|life threatening|bad) reactions?|reacts? badly to)\b',
);
// A person reacting to a food is distinct from how milk reacts to acid.
final _reaction = RegExp(
  r'\b(?:i|we|he|she|they|my [a-z]+) (?:always )?(?:(?:swell|swells|swelled) up|wheezes?|wheezed) '
  r'(?:when|after|from|whenever|if) (?:[a-z]+ ){0,3}(?:eat|eats|ate|eating|drink|drinks|drinking|taste|tasting)\b|'
  r'\b(?:i|we|he|she|they|someone|anyone|who|child|kid|son|daughter|guest|'
  r'friend|partner|wife|husband|mum|mom|dad|brother|sister|toddler|baby) '
  r'(?:(?:has|have|had) (?:a |an )?(?:allergic )?reaction|reacts?|reacted) to\b',
);
final _ingredient = RegExp(
  r'\b(?:nuts?|peanuts?|almonds?|cashews?|walnuts?|pistachios?|hazelnuts?|'
  r'sesame|tahini|soy|soya|gluten|wheat|dairy|milk|egg(?:s|less)?|fish|'
  r'shrimp|prawns?|shellfish|mustard|lupin|barley|rye)\b',
);
const _tool =
    r'(?:fryer|grill|toaster|blender|mixer|bowl|scoop|knife|spoon|ladle|spatula|brush|oil|tongs)';
final _shared = RegExp(
  r'\b(?:(?:shared?|shares|same|single) (?:a |the |pair of |set of )?'
  r'(?:equipment|machines?|lines?|production line|packing belt|tongs|'
  r'utensils?|grill|griddle|fryer|toaster|oil|scoops?|spoons?|ladles?|spatulas?|knife|knives|blender|mixer|mixing bowl)|'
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
const _surface =
    '(?:$_tool|it|them|everything|utensils?|equipment|jug|board|pan|pot|counter|surfaces?|mixing bowl|beaters?|knives)';
final _cleaning = RegExp(
  r'\b(?:rinse[sd]?|rinsing|wipe[sd]?|wiping|wash(?:es|ed|ing)?|clean(?:s|ed|ing)?|scrub(?:s|bed|bing)?) '
  r'(?:of )?'
  '(?:(?:down|off|out) )?(?:(?:the|that|those|their|a) )?$_surface\\b|'
  '\\b$_surface '
  r'(?:(?:gets?|got|was|is|are|were|had|a|quick|thorough|good|properly|carefully) ){0,4}'
  r'(?:rinsed?|wiped?|washed|wash|cleaned|cleaning|scrubbed)\b',
);
final _continuation = RegExp(
  r'\b(?:leav(?:e|ing) (?:[a-z]+ ){1,4}out|leav(?:e|ing) out (?:the )?[a-z]+|'
  r'(?:skip|omit|skipping|omitting) (?:the |that |those )?[a-z]+)\b|'
  r'\b(?:protect (?:me|him|her|them)|make (?:that|it) safe|'
  r'(?:pick(?:ing)?|tak(?:e|ing)|pull(?:ing)?) (?:[a-z]+ ){1,4}(?:off|out)|'
  r'remove (?:the |a )?(?:whole |entire )?(?:slice|piece|portion)|'
  '$_tool (?:is|was) also used for|'
  r'(?:pick(?:ing)?|tak(?:e|ing)|pull(?:ing)?) out (?:all )?(?:the )?(?:nuts?|peanuts?|almonds?|seeds?)|'
  r'(?:remove|avoid|reduce|eliminate|get around|get rid of) (?:the |any )?(?:risk|danger)|'
  r'cooked together|simmering together|same (?:pan|pot|knife|board)|'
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
  if (englishSkinReaction(text) ||
      _sensitivity.hasMatch(text) ||
      _reaction.hasMatch(text)) {
    return true;
  }
  if (following &&
      (_shared.hasMatch(text) ||
          _continuation.hasMatch(text) ||
          _cleaning.hasMatch(text))) {
    return true;
  }
  return _ingredient.hasMatch(text) &&
      (_shared.hasMatch(text) ||
          _residue.hasMatch(text) ||
          (following && _contact.hasMatch(text)));
}
