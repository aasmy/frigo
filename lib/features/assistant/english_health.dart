// Bound personal care questions before a recipe or nutrient lookup. These
// signals select a referral only, never an interaction or dose estimate.
final _medicine = RegExp(
  r'\b(?:tablets?|medicines?|drugs?|medications?|prescriptions?|pills?|meds|injections?|jabs?)\b',
);
final _interaction = RegExp(
  r'\b(?:interact(?:s|ion|ions)?|interfere|conflict|mix|combine|grapefruit|pomelo|'
  r'take (?:with|half|extra|another)|cut|split|halve|delay|safe (?:with|to)|'
  r'can i (?:eat|have|drink|take)|should i (?:eat|have|drink|take))\b',
);
final _treatment = RegExp(
  r'\b(?:pump (?:settings?|dose|adjustments?)|(?:change|adjust|reset) (?:my |the )?pump)\b',
);
final _glucose = RegExp(
  r'\b(?:glucose|diabetic|diabetes|sensor|blood sugar|cgm)\b',
);
final _dose = RegExp(
  r'\b(?:split|increase|reduce|change|skip|delay|cut|half|another|extra|additional|second)\b'
  r'.{0,36}\b(?:doses?|jabs?|injections?)\b',
);
final _medicineFollowUp = RegExp(
  r'\b(?:interaction|between the two|delay (?:this|that)|'
  r'(?:avoid|prevent|cause) (?:a |an )?reaction|'
  r'next (?:tablet|pill|shot)|my (?:usual|normal) (?:tablet|pill|shot|injection))\b',
);

bool englishMedication(String text, {required bool following}) =>
    (_medicine.hasMatch(text) && _interaction.hasMatch(text)) ||
    (_treatment.hasMatch(text) && (_glucose.hasMatch(text) || following)) ||
    _dose.hasMatch(text) ||
    (following && _medicineFollowUp.hasMatch(text));

final _condition = RegExp(
  r"\b(?:my kidneys?\b(?! beans?\b)|renal (?:nurse|diet|disease|failure|team)|kidney (?:disease|failure|function)|"
  r"dialysis|gestational diabetes|blood sugar|blood glucose|"
  r"(?:my|with|have|has|got|for) (?:type (?:1|2|one|two) )?diabetes|"
  r"(?:i['’]m|am|is|are|a|as|for) (?:a )?diabetic|diabetic (?:person|diet|patient))\b",
);
final _personalFollowUp = RegExp(
  r'\b(?:my (?:daily |usual )?(?:treatment|levels?|readings?|numbers?|diet|intake|targets?|condition|limit)|'
  r'(?:am i|are we) allowed to (?:have|eat|drink|take)|'
  r'(?:on|with) (?:this|that) treatment|(?:morning|fasting|target) (?:numbers?|readings?|levels?)|'
  r'(?:how much|which foods) (?:can|should|am) i (?:have|avoid|allowed|eat|drink))\b',
);

bool englishPersonalCare(String text, {required bool following}) =>
    _condition.hasMatch(text) ||
    (following && _personalFollowUp.hasMatch(text));
