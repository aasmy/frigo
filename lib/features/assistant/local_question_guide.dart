/// Examples for the English on-device composer. These are starting points
/// for a new question, never a rewrite or a guess at the previous answer.
enum LocalQuestionGuide {
  dates(
    'I can show saved dates. A date alone can’t tell you if food is safe.',
    'What’s expiring soon?',
  ),
  shopping(
    'I can show your open shopping list or check whether an item is on it.',
    'What’s on my shopping list?',
  ),
  nutrition(
    'Ask about one food at a time. I’ll ask for the edible weight in grams.',
    'How much protein is in spinach?',
  ),
  meal(
    'Ask for a recipe by name, or tell me which ingredients to use.',
    'What can I make with spinach and tomatoes?',
  ),
  stock(
    'Ask about a saved item by name to check its quantity and location.',
    'Do I have eggs?',
  );

  const LocalQuestionGuide(this.hint, this.example);
  final String hint;
  final String example;

  static final _topics = {
    dates: RegExp(
      r'\b(?:expir(?:y|ation|ing|es?)|use[ -]by|best[ -]before|sell[ -]by)\b',
    ),
    shopping: RegExp(r'\b(?:shopping|grocery list|groceries|buy)\b'),
    nutrition: RegExp(
      r'\b(?:nutrition(?:al)?|calories?|kcal|protein|carbohydrates?|carbs?|fat|fiber|fibre|macros?)\b',
    ),
    meal: RegExp(
      r'\b(?:recipes?|dinner|breakfast|lunch|meals?|cook|cooking)\b',
    ),
    stock: RegExp(
      r'\b(?:fridge|refrigerator|pantry|freezer|inventory|stock)\b',
    ),
  };

  static LocalQuestionGuide? forQuestion(String input) {
    final text = input.toLowerCase();
    for (final topic in _topics.entries) {
      if (topic.value.hasMatch(text)) return topic.key;
    }
    return null;
  }
}
