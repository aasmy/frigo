part of 'kitchen_lesson.dart';

// https://www.fda.gov/food/buy-store-serve-safe-food/what-you-need-know-about-egg-safety
// https://www.incredibleegg.org/recipes/cooking-school/how-to-make-scrambled-eggs/
// https://www.incredibleegg.org/recipes/cooking-school/how-to-hard-boil-eggs/
// https://www.foodnetwork.com/recipes/jeff-mauro/perfect-sunny-side-up-eggs-3672187
abstract final class _Eggs {
  static const _overview = KitchenLesson(
    'You can scramble eggs in a pan for soft curds, hard-boil them in their '
    'shells for slicing, or fry them in a skillet. Cook the whites and '
    'yolks until firm. Which method would you like to try?',
    foods: 'eggs',
  );
  static const _scramble = KitchenLesson(
    'For scrambled eggs, whisk the yolks and whites together. Pour into a '
    'lightly oiled nonstick skillet over medium heat. As the edges set, '
    'gently draw them toward the center with a spatula. Move the curds to '
    'a plate as soon as they’re fully set with no liquid egg left.',
    foods: 'eggs, oil',
  );
  static const _boil = KitchenLesson(
    'For hard-boiled eggs, arrange the eggs in a single layer in a saucepan '
    'and cover them with cold water. Bring to a boil, remove from the heat '
    'and cover. Use a tested timing guide for your egg size. The whites and '
    'yolks should both be firm. Cool promptly in ice water.',
    foods: 'eggs',
  );
  static const _fry = KitchenLesson(
    'Sunny-side-up eggs cook without flipping. For over-easy eggs, flip '
    'them gently once the whites start to set. Both styles usually have a '
    'runny yolk. For a fully cooked version, fry in a lightly oiled skillet '
    'and cook both sides until the whites and yolks are firm.',
    foods: 'eggs, oil',
  );
  static final _method = RegExp(
    r"^(?:how (?:(?:can|do|should|would|could) (?:you|i|we|a beginner) |to )|"
    r"what is (?:the |an? )?(?:(?:best|easiest|simplest|easy|simple) )?way to )"
    r"(?:(?:make|cook|prepare) )?(.+?)"
    r"(?: in (?:my |a |the )?(?:nonstick )?(?:pan|skillet)| for breakfast| on the stove)?$",
  );
  static final _style = RegExp(
    r'^(?:(?:fried )?eggs? )?(?:sunny side up|over easy)(?: eggs?)?$',
  );
  static final _compare = RegExp(
    r'^(?:what is the difference between |compare )'
    r'(?:an? )?(?:(?:fried )?egg prepared )?(?:sunny side up|over easy)(?: eggs?)? (?:and|vs) '
    r'(?:an? )?(?:(?:fried )?egg prepared )?(?:sunny side up|over easy)(?: eggs?)?$',
  );
  static KitchenLesson? answer(String input, KitchenLesson? last) {
    final text = input
        .replaceAll('-', ' ')
        .replaceFirst(
          RegExp(
            r"^how (?:do|can|should) i cook eggs (?:as a beginner|if i(?:'m| am) a beginner)$",
          ),
          'how do i cook eggs',
        );
    if (RegExp(
      r'^help (?:me|us) (?:cook|make) eggs(?: for breakfast)?[.,] what can (?:i|we) do$',
    ).hasMatch(text)) {
      return _overview;
    }
    if ((_compare.hasMatch(text) &&
            text.contains('sunny side up') &&
            text.contains('over easy')) ||
        RegExp(
          r'^what does (?:sunny side up|over easy) mean(?: for eggs)?$',
        ).hasMatch(text)) {
      return _fry;
    }
    final method = _method.firstMatch(text);
    if (last == _overview ||
        last == _scramble ||
        last == _boil ||
        last == _fry) {
      final follow = (method?[1] ?? text)
          .replaceFirst(RegExp(r' instead$'), '')
          .replaceFirst(RegExp(r'^(?:and )?(?:how about|what about) '), '');
      if (RegExp(r'^scrambl(?:e|ed|ing)(?: them| eggs)?$').hasMatch(follow)) {
        return _scramble;
      }
      if (RegExp(
        r'^(?:hard )?boil(?:ed|ing)?(?: them| eggs)?$',
      ).hasMatch(follow)) {
        return _boil;
      }
      if (RegExp(
        r'^(?:fry(?:ing)?|fried|sunny side up|over easy)(?: them| eggs)?$',
      ).hasMatch(follow)) {
        return _fry;
      }
    }
    if (method == null) return null;
    final subject = method[1]!
        .replaceFirst(RegExp(r'^an? '), '')
        .replaceFirst(' an egg', ' egg');
    if (RegExp(
      r'^(?:scramble|(?:fluffy )?scrambled) eggs?$',
    ).hasMatch(subject)) {
      return _scramble;
    }
    if (RegExp(
      r'^(?:hard )?boil(?:ed)? eggs?(?: in (?:a |my |the )?(?:pot|saucepan))?$',
    ).hasMatch(subject)) {
      return _boil;
    }
    if (subject.contains('egg') &&
        (_style.hasMatch(subject.replaceFirst('fry ', '')) ||
            RegExp(r'^(?:fry|fried) eggs?$').hasMatch(subject))) {
      return _fry;
    }
    if ((subject == 'egg' || subject == 'eggs') &&
        RegExp(r'\b(?:cook|make|prepare)\b').hasMatch(text)) {
      return _overview;
    }
    return null;
  }
}
