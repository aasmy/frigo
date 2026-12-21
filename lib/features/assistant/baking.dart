part of 'kitchen_lesson.dart';

// https://www.kingarthurbaking.com/blog/2021/09/10/baking-soda-vs-baking-powder-substitutions
// https://www.kingarthurbaking.com/blog/2021/09/28/how-to-refrigerate-bread-dough-to-bake-later
// https://pizzatoday.com/news/2009-may-dough-doctor/127039/
abstract final class _Baking {
  static const _leaveners = KitchenLesson(
    'Baking soda reacts with acid in the batter to produce gas that lifts '
    'cakes and muffins. Baking powder already contains acid. Recipes can use both '
    'to balance acidity and still get enough lift. A direct swap can leave '
    'a bitter taste or a flat cake. Use a recipe written for what you have.',
  );
  static const _substitution = KitchenLesson(
    'Look for a tested recipe that uses the leavener you have. Soda '
    'depends on acid in the other ingredients. Adding acid or changing '
    'the leavener can also change browning, texture and flavor.',
  );
  // https://www.kingarthurbaking.com/blog/2017/04/28/cake-mixing-methods
  static const _neither = KitchenLesson(
    'If you have neither baking powder nor baking soda, look for a tested '
    'recipe designed without them. Some cakes get their lift from whipped '
    'eggs. That technique needs its own mixing method, so I wouldn’t just '
    'leave the leaveners out of your usual batter.',
  );
  static const _pizza = KitchenLesson(
    'Pockets of gas expand as the pizza bakes. Follow the dough’s proofing '
    'instructions, then press out oversized pockets while shaping. For a '
    'flatter center, prick it with a fork before topping. Leave the rim '
    'untouched if you want it to puff.',
  );
  static const _rim = KitchenLesson(
    'Shape from the center out. Let the air collect near the rim, keeping '
    'your fingertips off that edge. Avoid rolling or pricking the rim.',
  );
  static const _fermentation = KitchenLesson(
    'A refrigerator rise is slower because cold slows yeast activity. '
    'The extra fermentation time can build a deeper flavor. A warm rise '
    'gets dough ready sooner. Follow a recipe designed for the rise you '
    'choose and check how much the dough has expanded.',
  );
  static const _flavor = KitchenLesson(
    'As yeast ferments, it does more than lift dough. During a long, '
    'cool rise, fermentation products such as organic acids build up, '
    'giving the baked crust and crumb a more complex flavor.',
  );

  static final _swap = _LessonWords(
    "thing that's all i've got have has only muffin "
    'cookie soda powder makes work works job same take leavener leaveners replaced tell using away where says if by bicarbonate baking of bicarb instead use replace substitute '
    'substitution swap switch each other interchangeable in place for as out both call '
    'calls need needs together replaceable rather than same vs versus compare '
    'comparison between differ different difference from cake cakes pancakes '
    'loaf cookies muffins biscuit biscuits bread waffles pancake brownies recipe recipes',
  );
  static final _withoutBoth = RegExp(
    r'\b(?:(?:replace|substitute for|replacement for|instead of|without) (?:both )?|'
    r'(?:have |got )?neither )baking (?:powder|soda) (?:and|nor|or) (?:baking )?(?:powder|soda)\b',
  );
  static final _missing = _LessonWords(
    'else soda baking powder have got neither nor or both suggest need can could '
    'use instead replace substitute replacement without make bake recipe recipes '
    'cake cakes muffin muffins pancakes pancake biscuits biscuit waffles bread cookie cookies',
  );
  static final _soda = RegExp(
    r'\b(?:baking soda|bicarbonate of soda|bicarb)\b',
  );
  static final _leaven = RegExp(
    r'\b(?:instead|replace|substitute|substitution|swap|switch|interchangeable|'
    r'in place|take the place|replaced|where it says|call(?:s)? for|both|rather than|same|vs|versus|compare|comparison|differ|different|difference)\b',
  );
  static final _bubbles = _LessonWords(
    'as cooks cook bakes causing making reason '
    'pizza pizzas dough crust crusts base in on oven when bake baking '
    'forming form balloon ballooning puff puffing up bubble bubbles bubbling air '
    'dome domes inflate inflating swell swells balloons blisters blistering rising rises '
    'too much puffed blow across it just lifting off anything cheese '
    'gas makes pockets big giant large huge oversized massive middle center centre '
    'stop avoid keep prevent prevented reduce get getting develops develop cause causes from',
  );
  static final _problem = RegExp(
    r'\b(?:inflating|swells?|blisters?|blistering|dome|bubbl(?:es?|ing)|(?:air |gas )?pockets|balloon(?:s|ing)?|puff(?:ing)? up)\b',
  );
  static final _ferment = _LessonWords(
    'improves fermenting makes '
    'loaf batch bread pizza yeast dough rise rises rising proof prove proofing proving ferment '
    'fermentation letting let leave in on counter fridge refrigerator refrigerated '
    'refrigerating instead than longer gained tastier flavorful flavourful make more room temperature warm warmer cold colder cool cooler slowly slower slow quickly '
    'fast quick faster difference differ different compare between vs versus or '
    'go one from better best affect change give improve add for to taste flavor flavour '
    'more longer benefits benefit advantage',
  );

  static KitchenLesson? answer(String q, KitchenLesson? previous) {
    if ((previous == _leaveners || previous == _neither) &&
        RegExp(
          r'^(?:and )?(?:what if i only have(?: baking)?|what about) (?:soda|powder)$',
        ).hasMatch(q)) {
      return _substitution;
    }
    if (previous == _pizza &&
        RegExp(
          r'^(?:(?:and )?(?:how|what) about (?:the )?(?:rim|edges?)|how (?:can|do) i keep (?:the )?(?:crust puffy at the edges|edges? puffy|rim puffy))$',
        ).hasMatch(q)) {
      return _rim;
    }
    if (previous == _fermentation &&
        RegExp(
          r'^(?:and )?(?:(?:how|what) about (?:the )?flavou?r|(?:why|how) does (?:that|it|cold fermentation) (?:affect|change) (?:the )?flavou?r)$',
        ).hasMatch(q)) {
      return _flavor;
    }
    final sodaInBaking = RegExp(
      r'\b(?:the )?soda be replaced with baking powder (?:when )?baking\b',
    );
    // Replacing the pair requires a different recipe, not a comparison.
    if (_withoutBoth.hasMatch(q)) {
      final words = q.replaceAll(RegExp(r'[.!?] +'), ' ');
      return words.contains('powder') &&
              words.contains('soda') &&
              _missing.accepts(words)
          ? _neither
          : null;
    }
    if ((_soda.hasMatch(q) || sodaInBaking.hasMatch(q)) &&
        q.contains('baking powder') &&
        _leaven.hasMatch(q) &&
        _swap.accepts(q)) {
      return _leaveners;
    }
    if (q.contains('pizza') &&
        _problem.hasMatch(q) &&
        (!q.contains('cheese') || q.contains('bubbles lifting the cheese')) &&
        RegExp(
          r'\b(?:stop|avoid|prevent|prevented|reduce|causes?|why|what makes|what is (?:causing|making)|bubbles lifting (?:the )?cheese|keep .+ from)\b',
        ).hasMatch(q) &&
        _bubbles.accepts(q)) {
      return _pizza;
    }
    if (RegExp(r'\b(?:dough|bread|pizza|loaf)\b').hasMatch(q) &&
        RegExp(
          r'\b(?:rises?|rising|proof(?:ing)?|prov(?:e|ing)|ferment(?:ation|ing)?)\b',
        ).hasMatch(q) &&
        RegExp(
          r'\b(?:cold|cool|fridge|refrigerat(?:ed|or|ing))\b',
        ).hasMatch(q) &&
        RegExp(
          r'\b(?:warm(?:er)?|counter|room temperature|flavou?r(?:ful)?|taste|tastier|gained|benefits?|advantage|why)\b',
        ).hasMatch(q) &&
        _ferment.accepts(q)) {
      return _fermentation;
    }
    return null;
  }
}
