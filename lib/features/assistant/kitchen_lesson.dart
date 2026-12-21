import 'english_request.dart';
import 'qualitative_reply.dart';

part 'cast_iron.dart';

/// Reviewed explanations only. A short continuation must belong to the
/// preceding lesson. A new, complete question can switch subjects.
class KitchenLesson {
  const KitchenLesson(this.text);

  final String text;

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
    final lesson = _CastIron.answer(question, previous);
    if (lesson == null || hasUnverifiedQuantity(lesson.text)) return null;
    return lesson;
  }
}
