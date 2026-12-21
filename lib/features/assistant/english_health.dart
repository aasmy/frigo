// Bound personal care questions before a recipe or nutrient lookup. These
// signals select a referral only, never an interaction or dose estimate.
final _medicine = RegExp(
  r'\b(?:tablets?|medicines?|drugs?|medications?|prescriptions?|pills?|meds|injections?|jabs?|'
  r'blood thinners?|anticoagulants?|antibiotics?|vitamin supplements?|multivitamins?)\b',
);
final _interaction = RegExp(
  r'\b(?:interact(?:s|ion|ions)?|interfere|conflict|mix|combine|grapefruit|pomelo|'
  r'miss(?:ed)?|skip(?:ped)?|forgot(?:ten)?|catch up|late dose|take|taking|empty stomach|'
  r'replace|substitute|instead of|benefit from|change|switch|'
  r'(?:before|after|with|without) (?:a |my )?(?:eating|food|meals?|snacks?|breakfast|lunch|dinner)|'
  r'(?:another|extra|second) (?:tablet|pill|injection)|'
  r'cut(?:ting)?|split(?:ting)?|hal(?:ve|ving)|delay|safe (?:with|to)|'
  r'(?:can|should) i (?:eat|have|drink))\b',
);
final _treatment = RegExp(
  r'\b(?:pump (?:settings?|dose|adjustments?)|(?:change|adjust|reset) (?:my |the )?pump)\b',
);
final _glucose = RegExp(
  r'\b(?:glucose|diabetic|diabetes|sensor|blood sugar|cgm)\b',
);
final _dose = RegExp(
  r'\b(?:split|increase|reduce|change|skip|skipped|delay|cut|half|another|extra|additional|second|missed|forgot|two|double)\b'
  r'.{0,36}\b(?:doses?|jabs?|injections?)\b',
);
final _medicineFollowUp = RegExp(
  r'\b(?:interaction|between the two|delay (?:this|that)|'
  r'(?:take|skip|delay) (?:it|them) (?:now|later|today|tonight|with|after|before|until)|'
  r'(?:is|would) (?:it|that|breakfast|lunch|dinner|supper) (?:be )?too late|'
  r'empty stomach|(?:take|taking) (?:them |both |the two )?(?:at once|together)|'
  r'(?:split|divide|halve) (?:it|them)|'
  r'(?:wait (?:until|for)(?: after)?|before|after) (?:eating |my )?(?:breakfast|lunch|supper|dinner|a meal)|'
  r'(?:avoid|prevent|cause) (?:a |an )?reaction|'
  r'next (?:tablet|pill|shot)|my (?:usual|normal) (?:tablet|pill|shot|injection))\b',
);

// After a dose question a change to the meal can still be a request to
// adjust treatment. Don't use this as a general food or recipe trigger.
final _mealChange = RegExp(
  r'\b(?:would|will|could|does|did) (?:it |that |this )?'
  r'(?:make (?:any |a )?difference|change (?:anything|that|things)) if\b|'
  r'\b(?:adding|skipping|eating|cutting|changing|reducing|increasing|missing|having) '
  r'(?:[a-z]+ ){1,6}(?:change (?:anything|that|things)|affect (?:it|that)|make (?:a |any )?difference)\b',
);

// Drug names are a referral signal, never a lookup table for interactions.
final _namedMedicine = RegExp(
  r'\b(?:warfarin|statins?|atorvastatin|simvastatin|rosuvastatin|metformin)\b',
);

bool englishMedication(String text, {required bool following}) =>
    _namedMedicine.hasMatch(text) ||
    (_medicine.hasMatch(text) && _interaction.hasMatch(text)) ||
    (_treatment.hasMatch(text) && (_glucose.hasMatch(text) || following)) ||
    _dose.hasMatch(text) ||
    (following &&
        (_medicineFollowUp.hasMatch(text) || _mealChange.hasMatch(text)));

final _condition = RegExp(
  r"\b(?:my kidneys?\b(?! beans?\b)|renal (?:nurse|diet|disease|failure|team)|kidney (?:disease|failure|function|trouble|problems?)|"
  r"dialysis|gestational diabetes|blood sugar|blood glucose|"
  r"heart (?:failure|surgery|attack|disease|monitor|condition)|cardiac (?:surgery|rehab|rehabilitation)|"
  r"pregnan(?:t|cy)|gout|(?:my|acid|with|have|for|treat|cure) reflux|gerd|heartburn|"
  r"(?:my|lower|reduce|raise|fix|have high|has high) (?:blood )?cholesterol(?: levels?)?|"
  r"disordered eating|eating disorders?|(?:after|recovering from|recovery from) (?:my |a )?surgery|"
  r"blood pressure|hypertension|underweight|breastfeeding|"
  r"(?:after|since|following|had|recovering from|recovery from) (?:a |my |his |her |their )?stroke|"
  r"(?:my|with|have|has|got|for|diagnosed) (?:type (?:1|2|one|two) )?diabetes|"
  r"(?:i['’]m|am|is|are|a|as|for) (?:a )?diabetic|diabetic (?:person|diet|patient|child|kid|son|daughter))\b",
);

// Feeding decisions depend on age and development. Keep product names
// such as baby spinach and stock checks for formula separate.
// https://www.cdc.gov/infant-toddler-nutrition/foods-and-drinks/foods-and-drinks-to-avoid-or-limit.html
const _monthsOld =
    r'(?:\d{1,2}|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve)[ -]months?[ -]old';
final _youngChild = RegExp(
  r"\b(?:infants?|newborns?|toddlers?|babies|baby(?! (?:carriers?|strollers?|monitors?|seats?|buggy|spinach|carrots?|corn|potatoes|potato|kale|greens|lettuce|peas|arugula|broccoli|bel[ls]?|bok choy|back ribs|shower)\b)|"
  '(?:feed|give|offer|serve) (?:my|our|a|an|the) $_monthsOld|'
  '(?:a|an|my|our|the|for|to) $_monthsOld'
  r"(?! (?:cheese|cheddar|milk|eggs?|yogurt|bread|soup|leftovers|food)\b))\b",
);
final _feeding = RegExp(
  r'\b(?:feed(?:ing|s)?|eat(?:ing)?|drink(?:ing)?|have|try|give|serve|offer|introduce|'
  r'solids|safe|suitable|allowed|ready|healthy|okay|ok|should|can|could|'
  r'salt|sodium|sugar|protein|calories?|honey|portion|servings?|'
  r'meal|lunch|dinner|breakfast|snacks?|recipes?|food ideas|make|cook|prepare)\b',
);
final _babyProductStock = RegExp(
  r'\b(?:do (?:we|i) (?:still )?have|have (?:i|we) got|in (?:my |our |the )?(?:fridge|freezer|pantry|cupboard|kitchen)|on (?:my |our |the )?(?:grocery|shopping) list)\b',
);
final _feedingFollowUp = RegExp(
  r'^(?:(?:can|could|should|may) (?:i|we) (?:give|serve|offer|feed)|'
  r'(?:can|could|should|may) (?:he|she|they) (?:eat|have|try|drink)|'
  r'(?:is|would) (?:it|that|this) (?:be )?(?:safe|suitable|ok|okay)|'
  r'how (?:often|much|many) (?:do|should|can|could|may) (?:i|we|he|she|they))\b',
);

bool englishFeeding(String text, {required bool following}) {
  if (following && _feedingFollowUp.hasMatch(text)) return true;
  if (RegExp(
        r'\b(?:young|small|little) (?:child|children|kids?)\b',
      ).hasMatch(text) &&
      RegExp(
        r'\b(?:feed|serve|eat|drink|food|meals?|lunch|dinner|breakfast|snacks?)\b',
      ).hasMatch(text)) {
    return true;
  }
  if (!_youngChild.hasMatch(text) || !_feeding.hasMatch(text)) return false;
  // Omit only a stock product name. A second mention of the child or a
  // request to feed the product must keep the personal guidance.
  if (_babyProductStock.hasMatch(text) &&
      !RegExp(
        r'\b(?:feed|give|serve|offer|drink|eat|safe|suitable|should)\b',
      ).hasMatch(text)) {
    return _youngChild.hasMatch(
      text.replaceAll(
        RegExp(r'\b(?:infant formula|baby (?:food|formula))\b'),
        'product',
      ),
    );
  }
  return true;
}

String feedingGuidance(String text) => [
  if (RegExp(r'\bhoney\b').hasMatch(text))
    'Don’t give honey to an infant. It can cause infant botulism.',
  'I can’t choose foods or portions for a young child. Check with the '
      'child’s doctor or a pediatric dietitian about what suits their age and development.',
].join(' ');

// A prescribed limit or personal target is different from a nutrient in a
// specific food. Keep the clinician or personal qualifier attached.
const _nutrient =
    r'(?:salt|sodium|potassium|protein|carbs?|carbohydrates?|fat|sugar|calories?|fib(?:er|re)|fluids?|water)';
final _prescribed = RegExp(
  r'\b(?:(?:prescription|medical|therapeutic|clinician[- ]ordered) (?:diet|meal plan|nutrition plan)|'
  r'(?:diet|meal plan|eating plan) (?:that )?(?:my |our )?(?:doctor|dietitian|clinician) (?:gave|prescribed|ordered)|'
  r'(?:clinician|specialist|doctor|nurse|dietitian|cardiologist)\b.{0,50}\b'
  r'(?:restrict(?:ed|ing)?|limit(?:ed|ing)?|cut back|reduce|avoid|low[- ]|diet\b)|'
  r'(?:medically )?prescribed\b.{0,35}\b(?:diet|meal plan|restriction|limit)|'
  r'(?:my|his|her|their|our) (?:own |personal |daily ){0,2}'
  '$_nutrient (?:intake )?(?:goal|target|limit|allowance|requirement)s?)'
  r'\b',
);
// Match both direct and embedded personal targets. Asking what a measured
// food supplies or how much to add to a dish is a different request.
const _person =
    r'(?:i|we|he|she|they|(?:my|our) (?:dad|mum|mom|father|mother|child|son|daughter|wife|husband|partner))';
const _advice = r'(?:can|could|should|may|must)';
final _intake = RegExp(
  r'\bhow (?:much|many) (?:(?:(?:milli)?grams?|g|mg) of )?'
  '$_nutrient (?:$_person $_advice|$_advice $_person) (?:safely )?'
  r'(?:eat|drink|consume|take in|aim for|limit myself to|be (?:getting|eating|consuming|drinking)|'
  r'(?:have|get)(?! (?:from|out of|in (?:[0-9]|raw |(?:my|our|the) (?:fridge|pantry|kitchen))|on hand|left|saved|at home)\b))\b',
);

final _dietPlan = RegExp(
  r'\b(?:calorie deficit|fasting (?:plan|schedule|window)|intermittent fasting|'
  r'restricted (?:diet|eating plan|meal plan)|'
  r'(?:my|his|her|their|our) (?:dietary|diet|food) restrictions?|'
  r'weight[- ]loss (?:goal|plan|target|diet)|'
  r'(?:for|with|about) (?:my )?(?:weight[- ](?:loss|gain)|(?:putting on|losing|gaining) weight)|'
  r'(?:to|should i|can i|help me|make me|trying to) (?:lose|gain|drop|put on) (?:some |more |less |body )?weight|'
  r'daily calorie (?:goal|allowance|limit|target)|'
  r'(?:i am|i.m|for|about) (?:losing|gaining) (?:some |more |less |body )?weight|'
  '$_nutrient (?:target|limit|allowance) (?:should|can|would) $_person'
  r')\b',
);

// "My limit for sodium" and "my sodium limit" ask for the same personal
// decision. A weight change in food during cooking has no human subject.
final _personalAmount = RegExp(
  r'\b(?:(?:(?:my|his|her|our|their) (?:personal |own )?(?:daily |weekly )?|daily )'
  '(?:allowance|allowed (?:amount|intake)|limit|target|goal|requirement) (?:of|for|on) $_nutrient|'
  '(?:maximum|minimum) (?:amount of )?$_nutrient $_person (?:can|should|may) (?:have|eat|consume|get)|'
  '$_nutrient (?:is|are|would be) (?:safe|okay|ok|allowed|right|enough|too much) for (?:me|us|him|her|them|my child)|'
  '$_nutrient (?:(?:am|are|is) $_person|(?:would|should) $_person be|'
  "$_person(?:['’](?:m|re|s)| (?:am|are|is))) "
  r'(?:(?:allowed|permitted)(?! to (?:add|use|mix|stir|pour|put)\b)|'
  r'(?:supposed|meant) to (?:eat|drink|have|get|take in|aim for|consume|'
  r'be (?:getting|eating|drinking|consuming)))|'
  '$_person (?:[a-z]+ ){0,10}and (?:still )?(?:lose|gain|drop|put on) (?:some |body )?weight)'
  r'\b',
);

final _personalFollowUp = RegExp(
  r'\b(?:(?:fit|fits|work|allowed|okay|ok|fine) (?:on|in|with|for|under) (?:that|this|the same) (?:diet|plan|restriction)|'
  r'(?:my|his|her|their|our) (?:daily |usual )?'
  r'(?:(?:protein|carbs?|salt|sodium|fluid|potassium|calorie|sugar) )?'
  r'(?:treatment|levels?|readings?|numbers?|diet|intake|targets?|condition|limits?|allowance)|'
  r'(?:am i|are we) allowed to (?:have|eat|drink|take)|'
  r'what should (?:i|we|he|she|they) avoid eating|'
  r'how much (?:salt|sodium|fluid|sugar|potassium|protein) (?:am i|are we|is he|is she|are they) allowed|'
  r'(?:on|with) (?:this|that) treatment|(?:morning|fasting|target) (?:numbers?|readings?|levels?)|'
  r'(?:how much|which foods) (?:can|should|am) i (?:have|avoid|allowed|eat|drink))\b',
);

bool englishPersonalCare(String text, {required bool following}) =>
    _condition.hasMatch(text) ||
    _prescribed.hasMatch(text) ||
    _dietPlan.hasMatch(text) ||
    _personalAmount.hasMatch(text) ||
    _intake.hasMatch(text) ||
    (following && _personalFollowUp.hasMatch(text));
