part of 'kitchen_lesson.dart';

// https://blogs.extension.iastate.edu/answerline/2026/04/28/which-fruit-will-ripen-after-picking/
// https://ucanr.edu/blog/stanislaus-sprout/article/use-taste-rather-rind-color-determine-when-harvest-citrus
// https://www.bonappetit.com/recipe/spinach-artichoke-dip
// https://www.thekitchn.com/how-to-perfectly-dice-any-tomato-234389
// https://www.ndsu.edu/agriculture/extension/publications/potatoes-garden-table
// https://extension.illinois.edu/blogs/simply-nutritious-quick-and-delicious/2014-12-04-theres-always-room-gelatin-salad
// https://www.thekitchn.com/how-to-make-vegetable-stock-cooking-lessons-from-the-kitchn-136725
// https://www.bonappetit.com/recipe/vegetable-stock-recipe
abstract final class _Produce {
  static const _citrus = KitchenLesson(
    'Oranges and grapefruit won’t get sweeter once picked. The rind can '
    'change color without the fruit ripening further. If the fruit is '
    'fresh but tart, try its juice in a dressing where acidity helps.',
  );
  static const _bag = KitchenLesson(
    'A paper bag can trap the gas that helps some fruit ripen. It won’t '
    'make picked citrus build up more sugar. Check the fruit itself '
    'instead of waiting for the peel to change color.',
  );
  static const _spinach = KitchenLesson(
    'Drain the cooked spinach and let it cool enough to handle. Spread it '
    'in a sieve and press with the back of a spoon. For a dry filling, '
    'wrap the spinach in a clean kitchen towel and twist it over the sink.',
  );
  static const _tomato = KitchenLesson(
    'Use a sharp serrated knife. Cut the fleshy sides away from the core '
    'so the seed pockets stay together. Lay the sides flat, slice into '
    'strips, then cut across the strips to dice without crushing the flesh.',
  );
  static const _seeds = KitchenLesson(
    'For a drier dice, separate the seeds and juice over a bowl. Save that '
    'liquid to stir into sauce or whisk into a dressing.',
  );
  static const _potato = KitchenLesson(
    'Try Russet potatoes for fries. Their high starch and low moisture '
    'give you a fluffy middle and help the surface crisp. Look for a '
    'floury baking variety if you can’t find Russets.',
  );
  static const _waxy = KitchenLesson(
    'You can make fries with waxy potatoes. Expect a firmer, creamier '
    'center instead of the fluffy texture you get with floury potatoes.',
  );
  static const _gelatin = KitchenLesson(
    'If the dessert uses gelatin, fresh pineapple, kiwi and papaya have '
    'enzymes that cut the protein chains gelatin needs to form a gel. '
    'That can leave it runny. A tested recipe using canned fruit avoids '
    'that problem. Other gelling agents work differently.',
  );
  static const _canned = KitchenLesson(
    'The heat used in commercial canning deactivates those enzymes. Use '
    'canned fruit as directed in your gelatin recipe so extra juice '
    'doesn’t dilute the mixture.',
  );
  static const _broth = KitchenLesson(
    'Check which vegetables went into the pot. Zucchini and green beans '
    'can turn bitter in a long simmer. Even with the same cooking time, '
    'different scraps can change the flavor. Try a simpler base next time '
    'and compare before adding more vegetables.',
  );
  static const _scraps = KitchenLesson(
    'Leave out broccoli and cabbage for a milder stock. Their strong '
    'flavors can take over. Zucchini and green beans can add bitterness '
    'during a long simmer.',
  );

  static final _topics = [
    _Subject(
      _citrus,
      r'oranges?|grapefruits?|citrus',
      r'ripen|ripening|riper|sweeter|sweeten',
      'oranges orange grapefruits grapefruit citrus fruit fruits green '
          'fresh freshly buying sour sweeten riper waiting wait yesterday window windowsill way putting tart unripe bought buy store store-bought supermarket from just '
          'after already harvest harvesting harvested pick picking picked once '
          'some leave sit left bag paper home kitchen counter tree off them they been being have '
          'continue keep get become make ripen ripening sweeter up any still',
    ),
    _Subject(
      _spinach,
      r'(?:cooked|steamed|wilted|boiled|blanched) spinach|spinach (?:after (?:cooking|steaming|wilting)|has wilted)',
      r'squeeze|squeezing|drain|dry(?:ing)?|(?:remove|get) (?:the |all |extra |excess )*(?:moisture|water|liquid|juice)|press|wring|less watery|stop .+ adding water',
      "make drying leaves steaming wilting before once filling fill pastry adding stop less has the cooked steamed wilted boiled blanched spinach after cooking squeeze squeezing "
          "squeezed drain dry remove get press wring out off excess all extra water "
          "dripping moisture liquid juice watery wet from best easiest quick quickly efficient "
          "most way from so soggy filling isn't dip quiche pie lasagna without mess",
    ),
    _Subject(
      _tomato,
      r'tomato(?:es)?',
      r'chop|chopping|dice|dicing|cut|cutting',
      'good technique cubes collapse cut small little neat neatly wrecking wet counter board puddle over turning tomatoes tomato ripe fresh juicy soft chop chopping dice dicing cut cutting '
          'up going spilling everywhere stay stays clean cleanly without mess making messy less best easy way methods make '
          'juice seeds everywhere them squashing crushing getting losing all from',
    ),
    _Subject(
      _potato,
      r'potato(?:es)?|spuds?',
      r'chips|fries',
      "spud spuds middle center gives scratch recommend recommendation love i'd prefer "
          'home floury potato potatoes variety varieties types type kind kinds homemade best better '
          'good work works choose most use buy pick using making make use makes go '
          'suitable really well crispy crisp crispiest crunchy fluffy chips fries french or',
    ),
    _Subject(
      _gelatin,
      r'gelatin|gelatine|jelly|jell-?o',
      r'pineapple|kiwi|kiwifruit|papaya|paw ?paw',
      "isn't stay stays still how come dessert raw could caused cause have why can't interfere interferes "
          "putting properly even chilling blame left gelatin gelatine jelly jello jell-o pineapple kiwi fruit kiwifruit papaya "
          "paw pawpaw fresh pieces added add adding mix put crystal crystals packet box "
          "say says not use single out as will won't wouldn't didn't doesn't don't "
          "set setting gel gelling preventing prevent prevents stop stops from "
          "fail failed keep after if runny stay liquid",
    ),
    _Subject(
      _broth,
      r'(?:vegetable|veggie|veg) (?:broth|stock)|vegetables make (?:the )?stock|stock .+ (?:veg|vegetable (?:scraps|trimmings))',
      r'bitter|bitterness',
      'avoid use has make vegetables little flavor flavour going behind stop leftover prevent scraps trimmings aftertaste pot vegetable veggie veg homemade home made broth stock chicken but not '
          'taste tastes so gets get become turn turns turned bitter bitterness really '
          'too very causes cause makes making simmer simmering after long',
    ),
  ];

  static KitchenLesson? answer(String question, KitchenLesson? previous) {
    final q = question.replaceAll(' / ', ' or ').trim();
    for (final topic in _topics) {
      final subject = topic.lesson == _citrus
          ? q.replaceFirst(
              RegExp(r' (?:the way|like) (?:bananas|pears|peaches|apples) do$'),
              '',
            )
          : q;
      if (topic.matches(subject)) {
        // In "keep cut tomatoes fresh", cut describes their current state.
        if (topic.lesson == _tomato &&
            RegExp(
              r'\bkeep (?:my |the )?(?:cut |fresh )?tomato(?:es)?\b',
            ).hasMatch(q)) {
          return null;
        }
        if (topic.lesson == _gelatin &&
            !RegExp(
              r'\b(?:set|setting|gel|gelling|runny|liquid)\b',
            ).hasMatch(q)) {
          return null;
        }
        return topic.lesson;
      }
    }
    final follow = q.replaceFirst(RegExp(r'^(?:and|but|so) '), '');
    if (previous == _citrus &&
        RegExp(
          r'^(?:(?:what|how) about a paper bag|(?:what if|can) i put (?:it|them) in a paper bag)$',
        ).hasMatch(follow)) {
      return _bag;
    }
    if (previous == _tomato &&
        RegExp(
          r'^(?:what|how) about (?:the )?(?:juice|seeds)$',
        ).hasMatch(follow)) {
      return _seeds;
    }
    if (previous == _potato &&
        RegExp(
          r'^(?:what about|how about|can i use) waxy potatoes$',
        ).hasMatch(follow)) {
      return _waxy;
    }
    if (previous == _gelatin &&
        RegExp(
          r'^(?:what about|how about|what if i use|can i use) canned (?:fruit|pineapple|papaya|kiwi)$',
        ).hasMatch(follow)) {
      return _canned;
    }
    if (previous == _broth &&
        RegExp(
          r'^(?:(?:what|which) (?:vegetables |scraps )?should i (?:avoid|leave out|skip)|what about (?:cabbage|broccoli))$',
        ).hasMatch(follow)) {
      return _scraps;
    }
    return null;
  }
}

class _Subject {
  _Subject(this.lesson, String subject, String goal, String words)
    : _subject = RegExp('\\b(?:$subject)\\b'),
      _goal = RegExp('\\b(?:$goal)\\b'),
      _allowed = _LessonWords(words);

  final KitchenLesson lesson;
  final RegExp _subject;
  final RegExp _goal;
  final _LessonWords _allowed;

  bool matches(String question) =>
      _subject.hasMatch(question) &&
      _goal.hasMatch(question) &&
      _allowed.accepts(question);
}
