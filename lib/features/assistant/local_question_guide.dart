import 'english_request.dart';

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
      r'\b(?:expir(?:y|ation|ing|es?)|use[ -]by(?! (?:day|week|month|year)\b)|best[ -]before|sell[ -]by)\b',
    ),
    shopping: RegExp(r'\b(?:shopping|grocery list|buy)\b'),
    nutrition: RegExp(
      r'\b(?:nutrition(?:al)?|calories?|kcal|protein|carbohydrates?|carbs?|fat|fiber|fibre|macros?)\b',
    ),
    meal: RegExp(
      r'\b(?:recipes?|dinner|breakfast|lunch|meals?|cook|cooking)\b',
    ),
    stock: RegExp(
      r'\b(?:fridge|refrigerator|pantry|freezer|inventory|stock|'
      r'(?:saved|stored) groceries|groceries (?:at home|(?:i|we) (?:own|have at home)))\b',
    ),
  };

  static LocalQuestionGuide? forQuestion(String input) {
    final text = input.toLowerCase();
    for (final topic in _topics.entries) {
      if (topic.value.hasMatch(text)) return topic.key;
    }
    // Generic groceries may mean a future purchase. A named location or
    // explicit reference to saved food takes precedence above.
    if (RegExp(r'\bgroceries\b').hasMatch(text)) return shopping;
    return null;
  }

  // Only used for unmatched local requests. A recipe substitution or a
  // correction to a food weight must still go through the normal handlers.
  static String? unsupportedAction(String input) {
    final request = englishRequest(input).replaceFirst(
      RegExp(
        r"^(?:(?:can|could|will|would) you (?:please )?|i(?: need| want|'d like) you to )",
      ),
      '',
    );
    if (RegExp(
      r'^(?:send|share|forward|mail|e-?mail|text|message|post)\b',
    ).hasMatch(request)) {
      return 'I didn’t send anything. This chat can’t share your information with other people.';
    }
    if (RegExp(
      r'^(?:export|download)\b|'
      r'^(?:create|make|save|generate|convert)\b.{0,96}\b(?:pdf|csv|spreadsheet|excel|file)\b',
    ).hasMatch(request)) {
      return 'I didn’t export anything. This chat can’t create or download files.';
    }
    if (RegExp(
      r'^(?:pay|make (?:a |the )?payment|charge (?:my|the) (?:credit |debit )?card)\b',
    ).hasMatch(request)) {
      return 'I didn’t make a payment. This chat can’t spend money or use a card.';
    }
    if (RegExp(
      r'^(?:print|translate\b.{0,100}\band print)\b',
    ).hasMatch(request)) {
      return 'I didn’t print anything. This chat can’t send documents to a printer.';
    }
    if (RegExp(
      r'^(?:turn|switch|start|stop|preheat|set) (?:on |off )?(?:my |our |the )?'
      r'(?:oven|stove|hob|grill|microwave|air fryer|slow cooker)\b',
    ).hasMatch(request)) {
      return 'I can’t control kitchen appliances. Nothing changed. Check the appliance directly.';
    }
    if (RegExp(
      r'^(?:buy|order|purchase|place (?:an? |the |my )?(?:delivery |grocery )?order|check ?out|'
      r'arrange (?:a |the )?(?:grocery )?delivery|(?:get|have) .{1,88}\bdelivered)\b',
    ).hasMatch(request)) {
      return 'I didn’t place an order. You can check what’s on your shopping list here.';
    }
    if (RegExp(
      r'^(?:reserve|book|make (?:a |the )?(?:(?:breakfast|brunch|lunch|dinner|restaurant) )?reservation)\b',
    ).hasMatch(request)) {
      return 'I didn’t book anything. This chat can’t make reservations.';
    }
    if (RegExp(
      r'^(?:remind|schedule|set (?:a |an |the |my )?(?:reminder|alarm|timer))\b',
    ).hasMatch(request)) {
      return 'This chat can’t set reminders or timers, so nothing changed.';
    }
    if (RegExp(
      r'^(?:delete|clear|erase|remove|reset|mark|check off|uncheck|add|put|save|update|rename|move)\b',
    ).hasMatch(request)) {
      return 'This chat can’t edit your kitchen or shopping list, so nothing changed. Open the item to edit it.';
    }
    return null;
  }
}
