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
    r' (?:in (?:a |my |the )?(?:recipes?|cooking|baking|kitchen|cookbook)|at home|'
    r'as a cooking term|when (?:cooking|baking)(?: (?:a |the )?(?:sauce|soup|cake|bread|stew))?|for (?:me|us|a beginner|beginners))$',
  );
  static final _intro = RegExp(
    r'^(?:in (?:cooking|baking|a recipe|the kitchen),? |'
    r'(?:(?:when )?(?:my|the|a) (?:recipe|cookbook) (?:says|mentions) |i keep (?:seeing|coming across) )|'
    r'(?:(?:i am|we are) (?:a beginner |beginners )?trying to (?:understand|figure out|think of)|'
    r'(?:i|we) (?:would like|want|need) to (?:know|understand|see)) )',
  );
  static final _meaning = RegExp(
    r"^(?:(?:tell (?:me|us) )?what (?:does|do) (?:it mean to )?(.+?)"
    r"(?: mean| stand for)|"
    r"(?:(?:tell (?:me|us) )?what (.+?) means|"
    r"(?:what(?:'s| is)|explain|define|describe|what does it mean to) "
    r"(?:(?:the )?(?:meaning|definition) of )?(.+?))|"
    r"(.+?)(?:[,!.] | )(?:what does (?:that|it|this) (?:actually |really )?mean|what is (?:it|that))|"
    r"(?:tell (?:me|us) )?what (?:do |does )?(?:chefs|cooks|a chef|a cook|people|they|you) mean (?:by|when (?:they|you) say) (.+)|"
    r"what (?:a chef|a cook|people|chefs|cooks) means? by (.+)|"
    r"(?:(?:i|we) (?:need|want|would like)|give (?:me|us)) (?:a |an )?(?:plain english |simple |short )?"
    r"(?:definition|explanation) (?:of|for) (.+))$",
  );
  static final _example = RegExp(
    r"^(?:(?:what (?:is|would be) |(?:show|give) (?:me|us) |(?:can|could|may) (?:i|we) (?:have|get|see) |"
    r"(?:i|we) (?:want|need|would like) )?"
    r"(?:an? |another )?(?:practical |simple |real |everyday )?(?:example|use)"
    r"(?: (?:of|for|that uses|using) (.+?))?|"
    r"where (?:can|could|would) (?:i|we|a beginner|a chef|you) use (.+?)|"
    r"(?:(?:show|tell) (?:me|us) )?how (?:is (.+?)|(.+?) is) used)"
    r"(?: in (?:a|my|the) (?:dish|recipe|kitchen))?$",
  );
  static final _difference = RegExp(
    r"^(?:(?:(?:(?:what is|explain|describe|tell (?:me|us)) the |is there (?:a |any )?|"
    r"how (?:can|could|do|does) (?:i|we|you|a beginner) tell the )(?:real |main )?"
    r"(?:difference|distinction) between |how (?:would|do|does) (?:you|a chef|cooks) compare )"
    r"(.+?) and (.+)|how (?:do )?(.+?) and (.+?) differ|"
    r"(?:how (?:is|are) (.+?) different from |how does (.+?) differ from )(.+)|"
    r"(?:is (.+?) (?:the same as|different (?:from|than)) |compare (.+?) (?:with|to) )(.+)|"
    r"(.+?) (?:vs\.?|versus) (.+))$",
  );
  static final _article = RegExp(
    r'^(?:the )?(?:(?:cooking|baking|culinary) )?(?:terms?|word|phrase|technique) ',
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
        .replaceFirst(
          RegExp(
            r'^what does it mean to fold (?:something|ingredients|flour) into (?:the |a )?batter$',
          ),
          'what does fold in mean',
        )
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
    final match = (example ?? meaning)!;
    final name =
        [for (var i = 1; i <= match.groupCount; i++) ?match[i]].firstOrNull ??
        'that';
    final item = _term(name, previous);
    if (item == null) return null;
    final answer = example != null ? item.example : item.meaning;
    if (hasUnverifiedQuantity(answer)) return null;
    return TermAnswer._(item, answer);
  }
}
