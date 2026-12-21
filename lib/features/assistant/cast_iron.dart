part of 'kitchen_lesson.dart';

// https://www.lodgecastiron.com/pages/how-to-season
// https://www.lodgecastiron.com/pages/cleaning-and-care-cast-iron-troubleshooting
// https://www.lodgecastiron.com/blogs/story/how-keep-food-sticking-cast-iron
// https://www.lecreuset.com/signature-skillet/20182US.html
// Keep bare iron care separate from advice for enamel.

abstract final class _CastIron {
  static const _purpose = KitchenLesson(
    'On bare cast iron, seasoning is a coating made from heated cooking oil. '
    'It shields the metal from moisture to slow rust and helps food lift away. '
    'A pre-seasoned skillet already has that coating. Enamel needs no seasoning.',
  );
  static const _oven = KitchenLesson(
    'The oven’s heat reaches the sides and bottom as well as the cooking surface. '
    'It helps a thin film of oil harden and bond to bare iron. This is called '
    'polymerization. Follow the maker’s directions for your pan and handle. '
    'Skip this step on enamel.',
  );
  static const _sticky = KitchenLesson(
    'A tacky surface after seasoning bare iron often means excess oil '
    'pooled instead of hardening. Let the pan cool, wash and dry it, and '
    'check the maker’s instructions for restoring the finish. Next time, '
    'wipe away any visible streaks of oil before seasoning.',
  );
  static const _release = KitchenLesson(
    'Even seasoned cast iron can grab food. For bare iron, preheat gently '
    'so the surface warms evenly. Coat the cooking area with oil and let it '
    'warm before adding food. Give the surface time to brown and release '
    'before trying to turn it. For enamel, follow the maker’s heating advice.',
  );
  static const _enamel = KitchenLesson(
    'Skip the seasoning on an enameled cooking surface. The enamel already '
    'protects the iron. Even a dark interior can be enamel, so check the '
    'maker’s description before treating it like bare metal.',
  );

  static const _pan =
      r'(?:(?:a|an|the|my|our|this) )?(?:(?:bare |new |seasoned )?cast[- ]iron'
      r'(?: (?:skillets?|pans?|frying pans?|cookware|dutch ovens?))?|skillets?|pans?|frying pans?)';
  static final _why = RegExp(
    '^(?:(?:what is the |the )?(?:purpose|point|benefit) of seasoning $_pan|'
    '(?:why |why (?:do|should|must) (?:we|you|i) (?:need to )?|'
    '(?:do|should|must) (?:we|you|i) (?:have to |need to )?)season $_pan|'
    '(?:why )?(?:does|do) $_pan need seasoning|'
    'what (?:is seasoning|does seasoning do) (?:for|on) $_pan)\$',
  );
  static final _heat = RegExp(
    '^(?:(?:what is the |the )?(?:point|purpose) of (?:the )?oven(?: step)? (?:in|when|for) seasoning $_pan|'
    'why (?:do (?:we|i|you) )?(?:bake $_pan|put $_pan in (?:the |an )?oven) (?:to season it|when seasoning)|'
    'why (?:do (?:we|i|you) )?season $_pan in (?:the |an )?oven)\$',
  );
  static final _gummy = RegExp(
    '^(?:(?:why is |why did |how come )?$_pan (?:get |is |feel |feels )?(?:still |so )?'
    '(?:sticky|tacky|gummy)(?: after (?:i seasoned it|seasoning|seasoning it))?)\$',
  );
  static const _food =
      r'(?:(?:the|my) )?(?:food|eggs?|everything|pancakes?|potatoes)';
  static final _sticks = RegExp(
    '^(?:(?:how come |why (?:does|do|is|are) )?$_food (?:still |keep |keeps )?stick(?:s|ing)? to $_pan|'
    'how (?:do|can) i (?:keep|stop|prevent) $_food (?:from )?sticking to $_pan|'
    "(?:why isn't $_pan non[- ]?stick|(?:why is )?$_pan (?:is )?(?:still )?not (?:being )?non[- ]?stick))\$",
  );
  static final _coated = RegExp(
    r'^(?:(?:do|should|must) i (?:need to |have to )?season |does )'
    r'(?:(?:my|the|an) )?enamel(?:l?ed)? (?:cast[- ]iron(?: (?:pan|skillet|dutch oven))?|pan|skillet|dutch oven)'
    r'(?: need seasoning)?$',
  );

  static KitchenLesson? answer(String q, KitchenLesson? previous) {
    if (_coated.hasMatch(q)) return _enamel;
    if (_why.hasMatch(q)) return _purpose;
    if (_heat.hasMatch(q)) return _oven;
    if (q.contains(RegExp(r'cast[- ]iron'))) {
      if (_gummy.hasMatch(q)) return _sticky;
      if (_sticks.hasMatch(q)) return _release;
    }
    if (!const {_purpose, _oven, _sticky, _release}.contains(previous)) {
      return null;
    }
    final follow = q.replaceFirst(RegExp(r'^(?:and|but|so) '), '');
    if (RegExp(
      r'^why (?:the oven|use (?:an|the) oven|put it in the oven|bake it)$',
    ).hasMatch(follow)) {
      return _oven;
    }
    if (RegExp(
      r"^(?:what if it(?:'s| is)|why is it|it(?:'s| is)) (?:still )?(?:sticky|tacky|gummy)$",
    ).hasMatch(follow)) {
      return _sticky;
    }
    if (RegExp(
      r'^(?:(?:what|how) about (?:enamel|enameled cast iron)|what if it is enameled)$',
    ).hasMatch(follow)) {
      return _enamel;
    }
    if (RegExp(
      r'^(?:do i need to season it again if food sticks|what if food (?:still )?sticks|how (?:can|do) i keep food from sticking)$',
    ).hasMatch(follow)) {
      return _release;
    }
    return null;
  }
}
