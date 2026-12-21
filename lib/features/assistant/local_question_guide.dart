import 'english_request.dart';
import 'recipe_sharing.dart';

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

  static final _timer = RegExp(r'\b(?:timers?|countdown)\b');
  static final _control = RegExp(
    r'\b(?:set|setting|start|starting|restart|reset|stop|cancel|run|launch|put|check|pause|'
    r'resume|extend|snooze|silence|show|read|remind|ring|notify|alert)\b|'
    r'\b(?:add .{1,35}(?:seconds?|minutes?|hours?) to|turn (?:on|off)|'
    r'(?:need|want) (?:a |the )?(?:kitchen |cooking )?(?:timer|countdown))\b|'
    r'\b(?:left|remaining|running|goes off|went off|time is up)\b|'
    r'^(?:(?:a |the )?(?:kitchen |cooking )?)?(?:timer|countdown)(?: for\b|$)',
  );

  // Handle timer controls before interpreting any duration as cooking
  // advice. A combined request must never imply a timer has started.
  static String? timerRequest(String input) {
    final text = englishRequest(input);
    if (!_timer.hasMatch(text) || !_control.hasMatch(text)) return null;
    return 'I can’t see or control timers here, so nothing changed. '
        'Check the Clock app on your device.';
  }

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
    final text = englishRequest(input);
    // A user can describe their groceries before asking for an external
    // action. A fragment may only explain a limitation, never trigger work.
    final whole = _limitation(text);
    if (whole != null || text.length > 500) return whole;
    final other = _outsideKitchen(text);
    if (other != null) return other;
    final parts = text.split(
      RegExp(r'(?:[.!?;:,]+ | (?:but|and then|and now|and just|and) )'),
    );
    if (parts.length < 2) return null;
    for (final part in parts.skip(1).toList().reversed) {
      final message = _limitation(englishRequest(part));
      if (message != null) return message;
    }
    return null;
  }

  static final nonFoodRecipe = RegExp(
    r'\brecipe for (?:a |an |the )?(?:successful |great )?(?:hackathon|success|business|product launch|marriage|relationship)\b',
  );

  // An incidental mention of a meal or appliance is not a request for
  // ingredients or a stock check. Only run after local answers and cautions.
  static String? _outsideKitchen(String text) {
    if (RegExp(
      r'\b(?:tsa|airport security|security checkpoint|carry-on rules)\b',
    ).hasMatch(text)) {
      return 'I can help with groceries here. Check the airport security authority’s rules for what you can carry.';
    }
    if (RegExp(
      r'\b(?:plan|map|describe|organize)\b.{0,40}\b(?:road trip|itinerary|travel route)\b',
    ).hasMatch(text)) {
      return 'I can help with meals for a trip. For the route and stops, use a travel planner.';
    }
    if (RegExp(
      r'\b(?:meal|food|grocery) delivery (?:services?|apps?|companies|company)\b',
    ).hasMatch(text)) {
      return 'I can help with meal ideas. I can’t compare delivery services or check their availability.';
    }
    if (RegExp(
      r'\b(?:exercise|fitness|workout|training) (?:program|plan|routine)s?\b',
    ).hasMatch(text)) {
      return 'I can help with ingredients and nutrition lookups. I can’t design a personal fitness program.';
    }
    if (RegExp(
      r'\b(?:fridge|freezer|refrigerator) door\b.{0,70}\b(?:open|close|stuck|jammed|broken|seal)\b',
    ).hasMatch(text)) {
      return 'I can help with food storage. Check your appliance manual or contact a technician about the door.';
    }
    if (RegExp(
      r'\b(?:children|child|kids?)\b.{0,20}\bplay with\b',
    ).hasMatch(text)) {
      return 'I can help with food questions. I can’t assess whether an object is safe for a child to play with.';
    }
    if (nonFoodRecipe.hasMatch(text) ||
        RegExp(
          r'\b(?:'
          r'elephant (?:in|inside|into) (?:a|the|our|my) (?:fridge|freezer|refrigerator)|'
          r'sports (?:talk )?shows?|social media (?:channel|account)|actors?|actresses|'
          r'star of the (?:movie|film)|who (?:played|starred)|nouns?|adjectives?|'
          r'indoor (?:or|and) outdoor|indoor activity|outdoor activity|'
          r'classify .{0,48}(?:cold or hot|hot or cold)|activities .{0,42}(?:night|day))\b',
        ).hasMatch(text)) {
      return 'I can help with cooking, ingredients and your groceries. That question is outside my kitchen topics.';
    }
    return null;
  }

  static String? _limitation(String text) {
    if (localRecipeShare(text) != null) return null;
    final request = text.replaceFirst(
      RegExp(
        r"^(?:(?:can|could|will|would) you (?:please )?|i(?: need| want|'d like) you to )?(?:just |now )?",
      ),
      '',
    );
    if (RegExp(
      r'^(?:send|set up|create|enable|turn on) (?:me |us )?(?:a |an |the )?(?:push )?(?:notifications?|alerts?)\b|'
      r'^(?:notify|alert) (?:me|us)\b',
    ).hasMatch(request)) {
      return 'I didn’t set up a notification. This chat can’t send alerts.';
    }
    if (RegExp(
      r'^(?:send|share|forward|mail|e-?mail|text|message|post|upload)\b|'
      r'^(?:(?:do|would) you )?mind sharing\b|'
      r'^tell .{1,45} (?:by|via) (?:text|e-?mail|message)\b|'
      r'^(?:create|make|generate) (?:a |an )?(?:shared|public|private|shareable) link\b|'
      r'^(?:copy|clone|sync)\b.{0,72}\b(?:account|device|cloud)\b',
    ).hasMatch(request)) {
      return 'I didn’t send anything. This chat can’t share your information with other people.';
    }
    if (RegExp(
      r'^(?:export|download)\b|'
      r'^(?:create|make|save|generate|convert|put together)\b.{0,96}\b(?:pdf|csv|spreadsheet|excel|file)\b',
    ).hasMatch(request)) {
      return 'I didn’t export anything. This chat can’t create or download files.';
    }
    if (RegExp(
      r'^(?:pay|make (?:a |the )?payment|charge (?:my|the) (?:credit |debit )?card|'
      r'transfer (?:some |the )?(?:money|funds|cash))\b',
    ).hasMatch(request)) {
      return 'I didn’t make a payment. This chat can’t spend money or use a card.';
    }
    if (RegExp(
      r'^(?:print|translate\b.{0,100}\band print)\b',
    ).hasMatch(request)) {
      return 'I didn’t print anything. This chat can’t send documents to a printer.';
    }
    if (RegExp(
      r'^(?:turn|switch|start|stop|preheat|set|program|put) (?:on |off )?(?:my |our |the )?'
      r'(?:oven|stove|hob|grill|microwave|air fryer|slow cooker|rice cooker)\b',
    ).hasMatch(request)) {
      return 'I can’t control kitchen appliances. Nothing changed. Check the appliance directly.';
    }
    if (RegExp(
      r'^(?:buy|order|purchase|place (?:an? |the |my )?(?:online |delivery |grocery ){0,2}order|check ?out|'
      r'(?:arrange|schedule) (?:a |the |my |our )?(?:grocery )?delivery|(?:get|have) .{1,88}\bdelivered)\b',
    ).hasMatch(request)) {
      return 'I didn’t place an order. You can check what’s on your shopping list here.';
    }
    if (RegExp(
      r'^(?:reserve|book|make (?:a |the )?(?:(?:breakfast|brunch|lunch|dinner|restaurant) )?(?:reservation|booking))\b',
    ).hasMatch(request)) {
      return 'I didn’t book anything. This chat can’t make reservations.';
    }
    if (RegExp(
      r'^(?:remind|schedule|set (?:up )?(?:a |an |the |my )?(?:recurring |calendar )?(?:reminder|alarm|timer))\b|'
      r'^(?:add|put|save)\b.{1,95}\b(?:to|in|on) (?:the |my |our )?calendar\b',
    ).hasMatch(request)) {
      return 'This chat can’t set reminders, timers or calendar events, so nothing changed.';
    }
    if (RegExp(
      r'^cancel (?:my |our |the )?(?:subscription|delivery|order|booking|reservation)\b',
    ).hasMatch(request)) {
      return 'I didn’t cancel anything. Contact the provider to make that change.';
    }
    if (RegExp(
      r'^(?:call|phone|dial) |^have .{1,60} (?:call|phone) (?:me|us)\b',
    ).hasMatch(request)) {
      return 'I didn’t make or request a call. Contact them directly.';
    }
    if (RegExp(
      r'^(?:track|trace|locate|follow|check (?:on |the )?status of) (?:my |our |the )?(?:grocery |food )?(?:parcel|delivery|order|shipment|package)\b',
    ).hasMatch(request)) {
      return 'I can’t track deliveries here. Check the order confirmation or tracking link.';
    }
    if (RegExp(
      r'\b(?:opening hours|business hours|store hours|(?:shop|supermarket|market|store|restaurant|cafe|bakery)\b.{0,35}\b(?:stay open|open today|close today|open on|close on))\b|'
      r'^(?:when|what time|how late) (?:does|is|will)\b.{0,60}\b(?:open|close|closing)\b',
    ).hasMatch(request)) {
      return 'I can’t check opening hours here. Check the business’s current listing.';
    }
    if (RegExp(
      r'\b(?:directions to|(?:use|check) (?:the |my )?address|find (?:the )?(?:nearest|closest)|'
      r'(?:next|last|first) (?:bus|train|tram)|(?:get|find|book|arrange) (?:me |us )?a ride|taxi|cab|rideshare)\b',
    ).hasMatch(request)) {
      return 'Try a maps or transit app for directions, an address or bus times. I can’t book a taxi here.';
    }
    if (RegExp(
      r'\b(?:prices? (?:of|for|at)|how much (?:does|do|would|will)\b.{1,100}\bcost|'
      r'what (?:does|will|would|do)\b.{1,75}\bcost|'
      r"compare (?:store )?prices|(?:today's|current|local|live|lowest|best) prices?)\b",
    ).hasMatch(request)) {
      return 'I can’t check current prices here. Try the store’s listing.';
    }
    if (RegExp(
      r'^(?:write|compose|make up|tell) (?:me |us )?(?:an? |the )?(?:story|poem|song|joke|essay)\b',
    ).hasMatch(request)) {
      return 'I can help with cooking and groceries here. I can’t write a story, poem or song.';
    }
    if (RegExp(
      r'^(?:delete|clear|erase|remove|reset|mark|check off|uncheck|add|put|save|update|rename|move)\b',
    ).hasMatch(request)) {
      return 'This chat can’t edit your kitchen or shopping list, so nothing changed. Open the item to edit it.';
    }
    return null;
  }
}
