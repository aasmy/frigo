/// A technique is directional. Preventing browning and trying to brown
/// something share the same words, but need different instructions.
const _result =
    r'(?:brown(?:ed|ing)?|golden|crisp(?:y|ier|ing)?|crunch(?:y)?|'
    r'crust|smooth(?:er|ly)?|cream(?:y|ier|iness)|thick(?:er|en|ening)?|'
    r'silk(?:y|ier)|rich(?:er)?|velvety|fluff(?:y|ier)|tender|softer?|'
    r'apart|separate(?:d)?|'
    r'season(?:ed|ing)?|sear(?:ed|ing)?|flavou?r(?:ful)?|tastier)';
final _avoidResult = RegExp(
  r'\b(?:stop|avoid|prevent|keep .{0,64}?from|without|remove)\b'
  '.{0,50}?\\b$_result\\b|'
  '\\b(?:too|less|too much) $_result\\b',
);
final _seekProblem = RegExp(
  r'\b(?:want|need|trying|help me|prefer|aiming for|my goal is|(?:i|we) (?:would )?(?:like|love)|'
  r'(?:i am|we are) after|way to (?:get|make|keep)|'
  r'keep(?! .{0,48}\bfrom\b)(?! (?:getting|going|turning|coming|ending)\b)|'
  r'how (?:do|can|could|should|would) (?:i|we|you) '
  r'(?:make|get|dry|turn(?! .{1,55} around\b)|give))\b'
  r'(?:(?!\b(?:stop|avoid|prevent|less|fix|instead of|from|without|get rid of|turn .{1,55} around)\b).){0,90}?'
  r'\b(?:grainy|gritty|lumpy|split|oily|curdle|thin|watery|runny|'
  r'dry|drying|rubbery|chewy|tough|stick|sticky|sticking|stuck|clumps?|clumped|clumping|glued|'
  r'pale|soft on top|bland|boring|tasteless|dull|flat|steam|soggy)\b',
);
final _opposite = RegExp(
  r'\b(?:dry scrambled eggs for|to thin|to water down|overseasoned|'
  r'(?:take|get) .{0,35}?(?:crust|top) off)\b',
);

// Soft scrambled eggs are the goal. A soft potato topping is the issue.
bool incompatibleCookingGoal(String text) =>
    _avoidResult.hasMatch(text.replaceAll('soft on top', 'soggy on top')) ||
    _seekProblem.hasMatch(text) ||
    _opposite.hasMatch(text);

// Restrict spelling recovery to a single adjacent transposition or a
// repeated letter in a known subject. Never discard a word or correct
// quantities, restrictions, other ingredients or preparation instructions.
const _subjects = [
  'scrambled',
  'pasta',
  'spaghetti',
  'mushrooms',
  'cheese',
  'tomato',
  'potatoes',
  'carrots',
  'beans',
];

final _spellings = <String, String>{
  for (final name in _subjects) ...{
    for (var i = 0; i < name.length; i++)
      name.replaceRange(i, i, name[i]): name,
    for (var i = 0; i < name.length - 1; i++)
      if (name[i] != name[i + 1])
        name.replaceRange(i, i + 2, name[i + 1] + name[i]): name,
  },
};

String cookingSubject(String word) => _spellings[word] ?? word;
