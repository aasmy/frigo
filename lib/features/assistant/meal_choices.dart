part of 'meal_answer.dart';

/// Keep a shortlist of IDs, never a snapshot of ingredients or preferences.
/// Opening a choice runs the ordinary recipe checks again.
class MealChoices {
  const MealChoices._(
    this.request,
    this.ids,
    this.limit, {
    this.offer = false,
    this.lowEffort = false,
    this.titles = const [],
  });

  final MealRequest request;
  final List<String> ids;
  final int limit;
  final bool offer;
  final bool lowEffort;
  final List<String> titles;

  String get heading =>
      ids.length == 1 ? 'I found one match.' : 'Here are some ideas.';

  String pickPrompt(int index) =>
      const ['The first one', 'The second one', 'The third one'][index];

  static final _intro = RegExp(
    r'^(?:(?:can|could|would|will) you (?:please )?)?'
    r'(?:(?:give|show|tell) (?:me|us) |provide (?:me|us) with |'
    r'suggest |recommend |list |brainstorm |think (?:of|up) |what are |'
    r'do you have |(?:can|could) (?:i|we) (?:get|have) )?',
  );
  static final _count = RegExp(
    r'^(some|any|a few|two|three|2|3|a couple of|a number of|a bunch of) ',
  );
  static final _subject = RegExp(
    r'^(?:(?:meal|dish|recipe|dinner|lunch|breakfast) )?'
    r'(?:ideas|options|suggestions|meals|dishes|recipes|dinners|lunches|breakfasts)'
    r'(?: (?:to|(?:i|we|you) (?:can|could)) (?:cook|prepare|make|try)(?: at home)?)?'
    r'(?: (?:with|using|featuring|that (?:include|use)) (.+))?$',
  );
  static final _suggest = RegExp(
    r'^what (?:(?:can|could|should) (?:i|we) (?:eat|have)|do you (?:suggest|recommend)) '
    r'for (breakfast|lunch|dinner|supper)(?: today| tonight| this evening| tomorrow)?$',
  );
  static final _ways = RegExp(
    r'^(?:different )?ways (?:to|i can|we can|you can|of) '
    r'(?:cook|make|prepare|cooking|making|preparing) (.+)$',
  );
  static final _ordinal = RegExp(
    r"^(?:(?:i'd like|i'll (?:take|try|have)|let's (?:make|do|try|cook|go with)|show me|"
    r'give me|open|make|cook|try|go with|how about) )?(?:the )?'
    r'(first|second|third|last)(?: one| option| recipe| dish)?(?: will do)?$',
  );

  static MealChoices? parse(String input, MealChoices? previous) {
    if (input.length > 160) return null;
    var text = englishRequest(input);
    if (previous != null) {
      if (previous.offer &&
          RegExp(
            r'^(?:(?:yeah|yes|sure|ok|okay),? )?(?:yeah|yes|sure|ok|okay|show me|go ahead)$',
          ).hasMatch(text)) {
        return MealChoices._(previous.request, const [], previous.limit);
      }
      if (previous.ids.isNotEmpty &&
          RegExp(
            r'^(?:more|more (?:ideas|options)|what else|any others|any more(?: ideas| options)?|show me more)$',
          ).hasMatch(text)) {
        return previous;
      }
    }
    final suggestion = _suggest.firstMatch(text);
    if (suggestion != null) text = 'ideas for ${suggestion[1]}';
    text = text.replaceFirst(_intro, '');
    final count = _count.firstMatch(text)?[1];
    final limit = const {'two', '2', 'a couple of'}.contains(count) ? 2 : 3;
    text = text
        .replaceFirst(_count, '')
        .replaceFirst(RegExp(r' at home$'), '')
        .replaceFirst(
          RegExp(r' (?:for )?(?:tonight|this evening|today|tomorrow)$'),
          '',
        )
        .replaceFirst(RegExp(r' for (?:us|me)$'), '')
        .replaceFirst(
          RegExp(
            r'^(?:(?:easy|simple|tasty|delicious|different)(?: and)? ){1,2}',
          ),
          '',
        );
    final effort = RegExp(r'^(?:lazy|low[ -]effort) ');
    final lowEffort = effort.hasMatch(text);
    text = text.replaceFirst(effort, '');
    final dinner = RegExp(
      r'\b(?:dinners?|lunch(?:es)?|supper)\b',
    ).hasMatch(text);
    // Normalize plural heads only, leaving the full ingredient clause intact.
    final normalized = text.replaceFirstMapped(
      RegExp(
        r'^(?:[a-z-]+ ){0,4}(?:meals|dishes|lunches|dinners|breakfasts|options|suggestions)\b',
      ),
      (m) => m[0]!.endsWith('breakfasts')
          ? m[0]!.replaceFirst('breakfasts', 'breakfast ideas')
          : m[0]!.replaceFirst(RegExp(r'[a-z]+$'), 'ideas'),
    );
    final result = MealFilters.extract(
      normalized.replaceFirst(
        RegExp(r'\blunch (?=ideas|options|suggestions)'),
        'dinner ',
      ),
    );
    if (result == null) return null;
    final subject = result.text.replaceFirst(
      RegExp(r' for (?:dinner|supper|lunch)$'),
      '',
    );
    final match = _subject.firstMatch(subject) ?? _ways.firstMatch(subject);
    if (match == null) return null;
    final foods =
        match[1]?.split(RegExp(r', (?:and )?| and | & ')) ?? <String>[];
    if (foods.any(
      (f) =>
          !MealFilters.recognizes(f) ||
          RegExp(
            r'\b(?:fresh|raw|dry|dried|cooked|frozen|leftover|expired)\b',
          ).hasMatch(f),
    )) {
      return null;
    }
    if (dinner && result.filters.breakfast) return null;
    return MealChoices._(
      MealRequest._(
        foods.map(recipeFoodKey).toList(),
        dinner,
        {},
        filters: result.filters,
      ),
      const [],
      limit,
      lowEffort: lowEffort,
    );
  }

  MealRequest? pick(String input) {
    if (ids.isEmpty || input.length > 90) return null;
    final text = englishRequest(input);
    final title = MealRequest.resolveTitle(text, null);
    final word = _ordinal.firstMatch(text)?[1];
    final index = switch (word) {
      'first' => 0,
      'second' => 1,
      'third' => 2,
      'last' => ids.length - 1,
      _ => title == null ? -1 : ids.indexOf(title),
    };
    if (index < 0 || index >= ids.length) return null;
    return MealRequest._(
      request.foods,
      request.dinner,
      {},
      dishId: ids[index],
      filters: request.filters,
    );
  }

  ({String text, MealChoices? next}) answer(
    List<Recipe> meals,
    UserPreferences prefs,
  ) {
    var cursor = request;
    final titles = <String>[];
    final found = <String>[];
    // Explicit lists can include recipes that still need a grocery trip.
    // For a low-effort request, favor assembly and short ingredient lists.
    // Keep stock ordering within each group and avoid promising a prep time.
    final candidates = lowEffort
        ? [
            ...meals.where((r) => r.tags.contains('No cook')),
            ...meals.where(
              (r) => !r.tags.contains('No cook') && r.ingredients.length <= 5,
            ),
          ]
        : meals;
    for (final recipe in candidates) {
      if (cursor.shown.contains(recipe.id)) continue;
      final target = MealRequest._(
        cursor.foods,
        cursor.dinner,
        cursor.shown,
        dishId: recipe.id,
        filters: cursor.filters,
      );
      final result = target.answer([recipe], prefs);
      if (result.next == null) continue;
      found.add(recipe.id);
      titles.add(result.text.split('\n').first);
      cursor = MealRequest._(
        cursor.foods,
        cursor.dinner,
        result.next!.shown,
        filters: cursor.filters,
      );
      if (found.length == limit) break;
    }
    if (found.isEmpty) {
      final filters = request.filters;
      if (filters.quick && !filters.noCook && request.shown.isEmpty) {
        final cold = MealFilters(
          diet: filters.diet,
          excluded: filters.excluded,
          breakfast: filters.breakfast,
          noCook: true,
        );
        final alternative = MealChoices._(
          MealRequest._(request.foods, request.dinner, {}, filters: cold),
          const [],
          limit,
          offer: true,
        );
        if (alternative.answer(meals, prefs).next != null) {
          return (
            text:
                'I don’t have a timed match. Would you like no-cook ideas instead? I can’t verify the prep time.',
            next: alternative,
          );
        }
      }
      return (
        text: request.shown.isEmpty
            ? 'I couldn’t match those requirements to a recipe. Try a different ingredient.'
            : 'That’s all I found with those requirements.',
        next: null,
      );
    }
    final choices = MealChoices._(
      cursor,
      List.unmodifiable(found),
      limit,
      lowEffort: lowEffort,
      titles: List.unmodifiable(titles),
    );
    return (
      text: [
        choices.heading,
        titles.map((title) => '• $title').join('\n'),
        'Pick by name or say “the first one” for ingredients and steps.',
      ].join('\n\n'),
      next: choices,
    );
  }
}
