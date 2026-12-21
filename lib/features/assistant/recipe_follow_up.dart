part of 'meal_answer.dart';

/// Match a complete, read-only request about the selected recipe.
/// A different food, owner, location, qualifier or action must remain visible.
abstract final class _RecipeFollowUp {
  static const _dish =
      r'(?:it|(?:this|that|the) (?:one|dish|recipe|meal)|this|that)';
  static const _forDish = '(?: for $_dish)?';
  static const _items =
      r'(?:(?:any|all|some|which|what) (?:of )?)?'
      r'(?:(?:its|these|those|the|that|this) )?(?:recipe )?'
      r'(?:ingredients|products|foods?|items)';
  static const _where =
      r'(?:in (?:my|our|the) kitchen|in stock|on hand|(?:here )?at home)';
  static const _shopping =
      r'(?:my|our|the) (?:(?:grocery|shopping) )?list(?: to buy)?';
  static const _cook = r'(?:cook|make|prepare)';
  static final _intro = RegExp(
    r'^(?:(?:can|could|would|will) you (?:please )?(?:just )?)?'
    r"(?:(?:tell|show|remind|read|give) (?:me|us) |check |identify |"
    r"(?:i|we)(?:'d like| would like| want) to (?:review|see|read) |"
    r"(?:can|could|may) (?:i|we) (?:see|get|have) |(?:take|walk) (?:me|us) through )?",
  );
  static final _queries = <_Detail, RegExp>{
    _Detail.available: RegExp(
      '^(?:$_items$_forDish (?:(?:are|is) (?:already )?(?:sitting )?$_where|'
      '(?:do )?(?:i|we) (?:currently |already )?have $_where)$_forDish|'
      'what (?:i|we) (?:already )?have $_where for $_dish|'
      'do (?:i|we) (?:already )?have $_items$_forDish $_where)'
      r'(?: already| now| right now| at home)?$',
    ),
    _Detail.listed: RegExp(
      '^(?:(?:are |do )?$_items$_forDish (?:are )?(?:already |currently )?'
      '(?:(?:appear |show up )?on $_shopping|listed for purchase)|'
      'what (?:is on|has (?:already )?been added to) $_shopping for $_dish|'
      'have (?:i|we) listed $_items (?:to buy|for purchase)|'
      '(?:did|have) (?:i|we) (?:already )?(?:add|added|put) $_items$_forDish (?:to|on) $_shopping|'
      '$_items have (?:i|we) (?:put on|added to) $_shopping$_forDish)'
      r'(?: already| yet| right now)?$',
    ),
    _Detail.missing: RegExp(
      '^(?:what (?:food|foods|items|ingredients) (?:am i|are we) (?:still )?missing to $_cook $_dish(?: at home)?|'
      '$_items (?:i|we) (?:still )?lack for $_dish|'
      "(?:(?:what|what else|$_items) (?:(?:do|will|would) )?(?:i|we) (?:still )?(?:need|have) to (?:go out and )?|"
      "are there $_items (?:still )?left to |(?:name )?what(?:'s| is) left to )"
      '(?:shop for|purchase|buy|pick up) (?:for|to $_cook) $_dish)'
      r'$',
    ),
    _Detail.ingredients: RegExp(
      '^(?:(?:bring up |recap |name |list |let me see |read |what are )?'
      '(?:all (?:of )?)?(?:(?:the|that|its) )?(?:full |complete )?'
      '(?:ingredient list|(?:list of )?ingredients)(?: needed)?$_forDish(?: in full| for me| (?:this|that|the) recipe calls for)?|'
      '(?:which|what)(?: are the)? (?:exact )?(?:foods|ingredients) (?:are used|needed) to $_cook $_dish)'
      r'(?: again)?$',
    ),
    _Detail.method: RegExp(
      "^(?:(?:let's see |let me see |run through |read |review |repeat |show |a rundown of |what's |what is )?"
      '(?:(?:the|its) )?(?:actual |whole |full )?(?:sequence of )?(?:preparation |cooking )?(?:directions|instructions|steps|process|method)'
      '(?: (?:i|we) need to follow)?'
      '(?: for (?:(?:making|cooking|preparing) )?$_dish| to $_cook $_dish| for me| for us)?|'
      '(?:guide|talk|walk) (?:me|us) through (?:cooking|preparing|making) $_dish|'
      'how to put $_dish together)'
      r'(?: again)?$',
    ),
  };

  static MealDetail? read(String original) {
    final text = original
        .replaceFirst(_intro, '')
        .replaceFirst(RegExp(r' (?:once more|one more time)$'), ' again');
    for (final query in _queries.entries) {
      if (query.value.hasMatch(text)) return MealDetail._(query.key);
    }
    return null;
  }
}
