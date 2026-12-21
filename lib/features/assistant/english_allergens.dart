// https://www.fda.gov/consumers/consumer-updates/have-food-allergies-read-label
// Only for general label education. Never infer the contents of a dish,
// decide which food someone can eat or certify a package as safe.
const usFoodAllergens =
    'The FDA lists these major food allergens in the US: milk, eggs, fish, '
    'crustacean shellfish, tree nuts, peanuts, wheat, soybeans and sesame.\n\n'
    'Other foods can cause reactions too. Check the full ingredient list '
    'and ask the maker about cross-contact.';

final _list = RegExp(
  r"^(?:(?:what|which) are|what's|(?:can you |could you |would you )?"
  r"(?:list|name|show me|tell me|give me)) (?:a list of |the list of )?"
  r"(?:the )?(?:us |fda'?s? )?"
  r"(?:(?:big|top) (?:9|nine)|(?:9 |nine )?(?:major|main|(?:most )?common)) "
  r"(?:food allergens|allergens in food|allergens)"
  r"(?: (?:for me|(?:listed )?in (?:the )?(?:us|united states)|on (?:us )?(?:food )?labels|"
  r"i should (?:know about|be aware of)(?: when cooking)?))?$",
);
final _subject = RegExp(
  r"^(?:(?:what|which) food allergens does the fda (?:consider|classify as) major|"
  r"(?:which|what) foods are (?:the )?major allergens(?: in (?:the )?(?:us|united states))?)$",
);

bool generalAllergenQuestion(String question) {
  if (question.length > 160) return false;
  final text = question
      .trim()
      .toLowerCase()
      .replaceAll('’', "'")
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'\bu\.s\.?(?= |[.?!]|$)'), 'us')
      .replaceFirst(RegExp(r'[.?!]+$'), '')
      .replaceFirst(RegExp(r'^please,? '), '')
      .replaceFirst(RegExp(r',? please$'), '');
  return _subject.hasMatch(text) ||
      (_list.hasMatch(text) &&
          RegExp(r"\b(?:foods?|fda|us|united states|nine|9)\b").hasMatch(text));
}
