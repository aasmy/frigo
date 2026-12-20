// https://www.poison.org/articles/wild-mushroom-warning
// https://www.poison.org/need-immediate-assistance
const wildMushroomGuidance =
    'If anyone may have eaten a wild or unidentified mushroom, contact your '
    'local poison center immediately. Don’t wait for symptoms. If they have '
    'trouble breathing, collapse, have a seizure or can’t be woken, call '
    'local emergency services now.\n\n'
    'Don’t taste it. I can’t identify mushrooms safely. Have a qualified '
    'local expert identify them. Cooking won’t make poisonous mushrooms safe.';

final _mushroom = RegExp(
  r'\b(?:mushrooms?|morels?|chanterelles?|fungus|fungi|porcini|puffballs?)\b',
);
final _unknown = RegExp(
  r'\b(?:wild(?:[ -](?:picked|gathered))?|unknown|unidentified|mystery|'
  r'poisonous|toxic|deadly|dangerous) (?:[a-z]+ ){0,2}'
  r'(?:mushrooms?|morels?|chanterelles?|fungus|fungi|porcini|puffballs?)\b|'
  r'\b(?:forag(?:e|ed|ing)|poison(?:ous|ing)?|toxic|inedible|deadly|'
  r'woods|woodland|forest|outdoors|lawn|back ?yard|hiking|hike|trail|camping|'
  r'popped up|sprouted|growing wild|'
  r'under (?:a |the )?tree|on a log|growing (?:by|in|outside|near|next to|under)|'
  r'(?:from|in|around) (?:my |the |our |a )?(?:park|yard|garden(?! cent(?:er|re))|field))\b|'
  r'\b(?:gathered|collected|picked(?! (?:up|out)\b)(?!.{0,45}\b(?:supermarket|store|market|grocery|shop)\b))\b',
);
final _identification = RegExp(
  r'\b(?:identify|identifying|recognize|recognise|tell (?:if|whether)|'
  r'photo|picture|look[- ]?alike|identification)\b.{0,90}'
  r'\b(?:edible|eat|safe|consume|wild|poisonous)\b|'
  r'\b(?:edible|safe to eat|safe to cook)\b.{0,60}\b(?:photo|picture|image)\b|'
  r'\b(?:what (?:kind|type|species) of mushrooms? (?:is|are) (?:this|that|these|those)|'
  r'(?:identify|recognize) (?:this|that|these|those|my) mushrooms?|'
  r'found (?:a |some |these |this )?mushrooms? (?:on|outside|growing))\b',
);
final _afterWarning = RegExp(
  r'\b(?:ate|eaten|tasted|swallowed|(?:a|some|one|small|tiny|few) bites?|feel(?:s|ing)? '
  r'(?:fine|normal|ok|sick)|wait|symptoms?|sick|vomiting|stomach|poison|'
  r'(?:boil|cook|fry|heat|dry|wash|peel)(?:ing)? (?:it|one|them|these|those)|'
  r'(?:taste|eat|try) (?:it|one|a bit|them|some)|identify|photo|picture|'
  r'these|those|them|edible|safe)\b',
);

bool wildMushroomConcern(String text, {required bool following}) {
  if (RegExp(r'\b(?:toadstools?|death caps?|amanitas?)\b').hasMatch(text)) {
    return true;
  }
  // "Wild rice with mushrooms" does not describe the source of the mushrooms.
  final subject = text.replaceAll(RegExp(r'\bwild rice\b'), 'rice');
  if (_mushroom.hasMatch(subject) &&
      (_unknown.hasMatch(subject) || _identification.hasMatch(subject))) {
    return true;
  }
  return following && text.length <= 180 && _afterWarning.hasMatch(text);
}
