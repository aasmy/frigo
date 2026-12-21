import '../../core/models/user_preferences.dart';
import '../../core/services/recipes/recipe_diet.dart';
import 'english_request.dart';
import 'qualitative_reply.dart';

part 'baking.dart';
part 'cast_iron.dart';
part 'egg_methods.dart';
part 'ingredient_types.dart';
part 'produce.dart';
part 'steak_methods.dart';

/// Reviewed explanations only. A short continuation must belong to the
/// preceding lesson. A new, complete question can switch subjects.
class KitchenLesson {
  const KitchenLesson(this.text, {this.foods, this.doneness = false});

  final String text;
  final String? foods;
  final bool doneness;

  bool allows(UserPreferences preferences) =>
      foods == null ||
      RecipeDiet.allows(
        foods!,
        diet: preferences.diet,
        exclude: preferences.excludedIngredients,
      );

  static final _intro = RegExp(
    r'^(?:(?:can|could|would|will) you (?:please )?(?:tell me |explain )?|'
    r'(?:i|we) (?:want|need) to know |tell (?:me|us) |explain )',
  );

  static KitchenLesson? answer(String input, KitchenLesson? previous) {
    if (input.length > 180) return null;
    final question = englishRequest(input)
        .replaceFirst(_intro, '')
        .replaceFirst(
          RegExp(r'^why (?:i|we|you) (?:should |must |need to )?'),
          'why ',
        )
        .replaceFirst(RegExp(r"^what's "), 'what is ')
        .replaceAll(RegExp('[“”"]'), '');
    final lesson =
        _CastIron.answer(question, previous) ??
        _Baking.answer(question, previous) ??
        _Produce.answer(question, previous) ??
        _Eggs.answer(question, previous) ??
        _Steak.answer(question, previous) ??
        _IngredientTypes.answer(question);
    if (lesson == null || hasUnverifiedQuantity(lesson.text)) return null;
    return lesson;
  }
}

// Keep every qualifier. Each topic must also identify its own subject
// and supported intent before this final vocabulary check.
class _LessonWords {
  _LessonWords(String words) : _allowed = '$_common $words'.split(' ').toSet();

  final Set<String> _allowed;
  static const _common =
      'a an the my our this that it how when why what which is are do does did '
      'can could would should will must you i we and to for of with in on at be '
      "how come there any an easy way tips help advice trick doing always still "
      "anyone sometimes all while if it's it its my want once just been "
      "get getting so very from out by about like then try keep keeps "
      "any ideas end up into quite i've never really possible";

  bool accepts(String question) =>
      question.split(RegExp(r'[,. ]+')).every(_allowed.contains);
}
