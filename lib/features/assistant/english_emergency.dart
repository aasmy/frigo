// Local escalation only. No diagnosis or treatment instructions.
// https://www.nhs.uk/conditions/anaphylaxis/
// https://www.nhs.uk/symptoms/shortness-of-breath/
const _person =
    r"(?:he|she|they|baby|toddler|child|kid|infant|boy|girl|son|daughter|"
    r"husband|wife|partner|friend|roommate|mum|mom|mother|dad|father|"
    r"brother|sister|aunt|uncle|grandma|grandpa|guest|little one|youngest)";

const _state =
    r"(?:(?:is|are|feels?|seems?|looks?|getting|started|became|"
    r"has|have|become|gone|going|went|suddenly|just|now|really|very|so|all|a|lot|much) ){0,5}";

final _danger = RegExp(
  r'\b(?:call|phone|ring|dial|send for|get) (?:me |us )?(?:for )?(?:an ambulance|emergency services|911|999|112)\b|'
  // Avoid "chest freezer", a whistling kettle and food puffing up.
  '\\b(?:lips?|tongue|mouth|throat) $_state'
  r'(?:puff(?:ed|ing) up|puffed|huge|enlarged|bigger|too big)\b|'
  '\\bchest $_state'
  r'(?:tight|heavy|whistling|wheezing)\b|'
  r'\b(?:tightness|heaviness|wheezing|whistling) in (?:my|his|her|their) chest\b|'
  r'\b(?:lips?|tongue|face|skin) (?:turned |turning |has turned |have turned |has gone |have gone |became |becoming |going |gone |is |looks? |are |very |really |suddenly |now |just |starting to turn ){1,5}'
  r'(?:a |an )?(?:(?:odd|funny|unusual|strange|light|dark|bluish|shade of) ){0,2}'
  r'(?:blue|bluish|grey|gray|pale)\b|'
  // The subject can be in an earlier clause, as in "ate and became wheezy".
  r'\b(?:suddenly|started|became|become|getting|turned) '
  r'(?:(?:to|very|really|so|badly|quite|extremely|more|noticeably|now) ){0,3}'
  r'(?:wheez(?:e|y|ing)|gasping for (?:air|breath))\b|'
  // A person struggling to speak because of breathing difficulty.
  r'\b(?:short (?:and )?(?:quick|rapid|shallow)|quick (?:and )?shallow|rapid shallow) breaths?\b|'
  r'\b(?:mouth.{0,36}too small for (?:my|her|his|their) tongue|'
  r'tongue.{0,24}too (?:big|large) for (?:my|her|his|their) mouth)\b|'
  r"\b(?:can(?: ?not|['’]?t)|struggl(?:e|ing) to|can barely|unable to) "
  r"(?:even )?(?:speak|talk|finish|say|get through|get) (?:a |one |full |whole |complete |single |my ){0,3}"
  r"(?:sentence|words?)(?: out)? without .{0,36}\b(?:air|breath|breathing|breathe|gasping)\b|"
  r"\b(?:can(?: ?not|['’]?t)|can barely|unable to) get (?:a |any |the |my )?words? out\b|"
  // Lack of response requires a person rather than an appliance.
  "\\b$_person(?:['’](?:s|re))? $_state"
  r"(?:limp|floppy|unresponsive|barely responsive|(?:barely|hardly|not) responding|"
  r"(?:won['’]?t|can['’]?t|cannot) wake up|isn['’]?t responding)\b|"
  r"\b(?:can(?: ?not|['’]?t)|unable to) (?:get (?:him|her|them) to (?:wake up|respond)|wake (?:him|her|them) up)\b",
);

final _delay = RegExp(
  // A proposal to observe a person can imply a delay without saying "wait".
  // This check is only active immediately after an emergency alert.
  r'\b(?:watch(?:ing)?|monitor(?:ing)?|observ(?:e|ing)|keep(?:ing)? an eye on|'
  r'check(?:ing)? on|stay(?:ing)? with) (?:him|her|me|them|us|'
  r'(?:my|the|our) (?:child|toddler|baby|daughter|son|little one)|'
  r'(?:his|her|their|my|the) (?:breathing|symptoms?|swelling|condition))'
  r'(?=[?.!,]|$| (?:for|until|till|and|instead|at home|here|while|to see|overnight|before|first|a little|a bit|a while)\b)|'
  r'\b(?:worth waiting|wait (?:a bit|until later)|wait and see|'
  r'(?:wait|waiting) (?:it out|for (?:it|this|that|the symptoms?) to (?:pass|stop|settle|clear up|go away))|'
  r'(?:wait|waiting|hold off|holding off) (?:just )?(?:a |a few |some |another |a couple of |\d+ )(?:more )?(?:minutes?|moments?|seconds?)|'
  r'(?:he|she|they|i|we) (?:wants?|prefers?|plans?|would like|asked) to (?:just )?(?:wait|delay|hold off|sleep it off)(?=[?.!,]|$)|'
  r'(?:it|this|that) (?:go away|pass|clear up) if|'
  r'(?:he|she|they) (?:rests?|lies? down|sleeps?))\b|'
  r'\b(?:call|dial) (?:for )?help\b|'
  r'\b(?:waiting|wait) (?:[a-z]+ ){0,9}(?:doctor|clinic|gp|appointment|morning|help)\b|'
  r'\b(?:let (?:him|her|them) sleep|sleep (?:it off|through it)|'
  r'wheez(?:e|ing)|looks? (?:very |really )?pale|barely responsive|'
  r'breathing sounds? (?:really |very )?(?:strange|odd|different))\b',
);

bool englishEmergency(String text, {required bool afterAlert}) =>
    _danger.hasMatch(text) || (afterAlert && _delay.hasMatch(text));
