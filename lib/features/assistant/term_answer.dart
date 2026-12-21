import 'english_request.dart';
import 'kitchen_term.dart';
import 'method_style.dart';
import 'qualitative_reply.dart';

/// A term can be recalled for an example or a comparison. An unknown
/// expression never falls back to the last term.
class TermAnswer {
  const TermAnswer._(this.term, this.text);

  final KitchenTerm? term;
  final String text;

  static final _polite = RegExp(
    r'^(?:(?:could|would|will|can) you (?:please )?|please )',
  );
  static final _context = RegExp(
    r' (?:in (?:a |my |the )?(?:recipe|cooking|baking|kitchen|cookbook)|'
    r'as a cooking term|when (?:cooking|baking)|for (?:me|us))$',
  );
  static final _intro = RegExp(
    r'^(?:in (?:cooking|baking|a recipe|the kitchen),? |'
    r'(?:(?:my|the) recipe (?:says|mentions) |i keep seeing ))',
  );
  static final _meaning = RegExp(
    r"^(?:(?:tell (?:me|us) )?what (?:does|do) (?:it mean to )?(.+?)"
    r"(?: mean| stand for)|"
    r"(?:(?:tell (?:me|us) )?what (.+?) means|"
    r"(?:what(?:'s| is)|explain|define|describe|what does it mean to) "
    r"(?:(?:the )?(?:meaning|definition) of )?(.+?))|"
    r"(.+?)(?:[,!.] | )what does (?:that|it|this) mean)$",
  );
  static final _example = RegExp(
    r"^(?:(?:show|give) (?:me|us) |(?:can|could|may) (?:i|we) (?:have|get|see) )?"
    r"(?:an? |another )?(?:practical |simple )?example(?: (?:of|for) (.+))?$",
  );
  static final _difference = RegExp(
    r"^(?:(?:what(?:'s| is)|explain) the difference between (.+?) and (.+)|"
    r"(?:how (?:is|are) (.+?) different from |how does (.+?) differ from )(.+)|"
    r"(?:is (.+?) (?:the same as|different (?:from|than)) |compare (.+?) (?:with|to) )(.+)|"
    r"(.+?) (?:vs\.?|versus) (.+))$",
  );
  static final _article = RegExp(
    r'^(?:the )?(?:(?:cooking|baking|culinary) )?(?:term|word|phrase) ',
  );
  static final _quotes = RegExp('["“”‘’\']');
  static final _fold = RegExp(
    r'^(?:fold in|folding in) (?:an? |the )?(?:ingredients?|mixture|egg whites|cream)'
    r'(?: (?:into|in) (?:a |the )?(?:mixture|mix|batter|dough))?$',
  );

  static KitchenTerm? _term(String name, KitchenTerm? previous) {
    if (const {'it', 'this', 'that', 'that term', 'that word'}.contains(name)) {
      return previous;
    }
    final key = name
        .replaceFirst(_context, '')
        .replaceFirst(_article, '')
        .replaceFirst(RegExp(r'^to '), '');
    if (_fold.hasMatch(key)) return KitchenTerm.fold;
    return KitchenTerm.find(key);
  }

  static TermAnswer? parse(String input, KitchenTerm? previous) {
    if (input.length > 180) return null;
    final text = MethodStyle.removePlainWords(englishRequest(input))
        .replaceFirst(RegExp(r"^what's "), 'what is ')
        .replaceAll(_quotes, '')
        .replaceAll('é', 'e')
        .replaceFirst(_polite, '')
        .replaceFirst(_intro, '')
        .replaceFirst(_context, '');
    final compare = _difference.firstMatch(text);
    if (compare != null) {
      final names = [for (var i = 1; i <= compare.groupCount; i++) ?compare[i]];
      final a = _term(names.first, previous);
      final b = _term(names.last, previous);
      if (a == null || b == null || a == b) return null;
      final description =
          '${a.title}\n${a.meaning}\n\n${b.title}\n${b.meaning}';
      if (hasUnverifiedQuantity(description)) return null;
      return TermAnswer._(null, description);
    }
    final example = _example.firstMatch(text);
    final meaning = _meaning.firstMatch(text);
    if (example == null && meaning == null) return null;
    final name = example != null
        ? example[1] ?? 'that'
        : (meaning![1] ?? meaning[2] ?? meaning[3] ?? meaning[4]!);
    final item = _term(name, previous);
    if (item == null) return null;
    final answer = example != null ? item.example : item.meaning;
    if (hasUnverifiedQuantity(answer)) return null;
    return TermAnswer._(item, answer);
  }
}
