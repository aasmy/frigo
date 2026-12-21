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

  static const _base =
      'cast iron skillet skillets pan pans griddle cookware pot dutch oven '
      'new frying bare season seasoning seasoned to with have has before after '
      'cooking it they their them its had just got am been really even already '
      'keep first ever use if only about there like still come so actually need '
      'looks seems as up ideas any tips helps help always never from';

  static final _materials = RegExp(
    r'\b(?:cast iron|iron (?:pan|skillet|cookware|griddle)|bare iron|skillets?|pans?)\b',
  );
  static final _season = RegExp(
    r'\b(?:season(?:ed|ing)?|oil coating|baked oil|coat of oil|coating it with oil)\b',
  );
  static final _meaning = RegExp(
    r'\b(?:why|purpose|meaning|point|benefits?|reason(?:ing)?|what (?:good |exactly )?(?:is|does|do)|'
    r'(?:do|should|must|can) (?:i|we|you)|necessary|needed|need|'
    r'(?:prevent|protect|resist|help|stop)\b.*\brust(?:y|ing)?|actually do)\b',
  );
  static final _explain = _LessonWords(
    '$_base buying bought hearing hear meant means mean by bother '
    'people somebody someone deliberately coat baked oil coating layer protects '
    'prevent stop protect against from rust rusty rusting resist going '
    'have supposed important needed necessary serve benefit benefits reason '
    'purpose point meaning exactly anything good difference make behind reasoning '
    'place another stage step instructions include often usually done inside '
    'into during bake baking heat heating role put while as onto using does out',
  );
  static final _enamelWords = _LessonWords(
    '$_base enamel enameled enamelled lined lining black inside interior '
    'require requires necessary needed coat also too supposed coated coating surface ovens people '
    'give cook use oil must should am treated same as does',
  );
  static final _stickyWords = _LessonWords(
    '$_base now finished fresh freshly newly almost incredibly so really gluey tacky gummy sticky very '
    'oily touch feel feels coating layer coat surface inside finish '
    'did tried gone turned out get gets got left leave ends ended end cooled cools '
    'went wrong happened causes what doing been instead smooth this of since',
  );
  static final _releaseWords = _LessonWords(
    '$_base on breakfast food foods egg eggs everything pancakes potatoes '
    'fish steak meat chicken still stick sticks sticking stuck catch catches '
    'catching cling clings clinging welding itself welds keeps badly so much '
    'turn trying flip each time cook like prevent avoid even after though '
    'supposedly properly well but stop get getting too when use why advice '
    'nonstick non not being far release',
  );

  static KitchenLesson? _identify(String question) {
    final q = question
        .replaceAll(RegExp(r"[.,-]+"), ' ')
        .replaceAll(RegExp(r"\bi'm\b"), 'i am')
        .replaceAll(RegExp(r"\bi've\b"), 'i have')
        .replaceAll(RegExp(r"\bit's\b"), 'it is')
        .replaceAll(RegExp(r"\bisn't\b"), 'is not')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final seasoning = _season.hasMatch(q);
    // Heat explanations are never permission to put cookware in the oven.
    if (RegExp(
          r'\b(?:can|could|will|should|may|do) (?:i|we|you) (?:use|put|heat|bake)\b',
        ).hasMatch(q) &&
        !q.startsWith('why ')) {
      return null;
    }
    if (q.contains('non stick') &&
        !q.contains('not non stick') &&
        !q.contains('not being non stick')) {
      return null;
    }
    if (RegExp(r'\benamel(?:l?ed)?\b').hasMatch(q)) {
      return seasoning && _enamelWords.accepts(q) ? _enamel : null;
    }
    if (!_materials.hasMatch(q)) return null;
    if (RegExp(r'\b(?:sticky|tacky|gummy|gluey)\b').hasMatch(q)) {
      return (seasoning || q.contains('iron')) && _stickyWords.accepts(q)
          ? _sticky
          : null;
    }
    if (RegExp(
          r'\b(?:stick(?:s|ing)?|stuck|catch(?:es|ing)?|cling(?:s|ing)?|welds?|welding|release|not (?:being )?non ?stick)\b',
        ).hasMatch(q) &&
        (q.contains('iron') || (seasoning && q.contains('skillet'))) &&
        _releaseWords.accepts(q)) {
      return _release;
    }
    if (!seasoning || !_meaning.hasMatch(q) || !_explain.accepts(q)) {
      return null;
    }
    if (RegExp(
      r'\b(?:in|inside|using|use|into|the|an) (?:the |an )?oven\b|\b(?:bake|baking|oven (?:step|stage))\b',
    ).hasMatch(q)) {
      return _oven;
    }
    return _purpose;
  }

  static KitchenLesson? answer(String q, KitchenLesson? previous) {
    final named = _identify(q);
    if (named != null) return named;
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
