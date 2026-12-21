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
      r'(?:ingredients|products|foods|items)';
  static const _where =
      r'(?:in (?:my|our|the) kitchen|in stock|on hand|(?:here )?at home)';
  static const _shopping =
      r'(?:my|our|the) (?:(?:grocery|shopping) )?list(?: to buy)?';
  static const _cook = r'(?:cook|make|prepare)';
  static final _intro = RegExp(
    r'^(?:(?:can|could|would|will) you (?:please )?)?'
    r'(?:(?:tell|show) (?:me|us) |check |identify )?',
  );
  static final _queries = <_Detail, RegExp>{
    _Detail.available: RegExp(
      '^(?:$_items$_forDish (?:are (?:already )?(?:sitting )?$_where|'
      'do (?:i|we) (?:already )?have $_where)|'
      'do (?:i|we) (?:already )?have $_items$_forDish $_where)'
      r'(?: already)?$',
    ),
    _Detail.listed: RegExp(
      '^(?:(?:are |do )?$_items$_forDish (?:already |currently )?'
      '(?:(?:appear )?on $_shopping|listed for purchase)|'
      '(?:did|have) (?:i|we) (?:already )?(?:add|added|put) $_items$_forDish (?:to|on) $_shopping|'
      '$_items have (?:i|we) (?:put on|added to) $_shopping$_forDish)'
      r'(?: already| yet)?$',
    ),
    _Detail.missing: RegExp(
      '^(?:what (?:food|foods|items|ingredients) (?:am i|are we) (?:still )?missing to $_cook $_dish(?: at home)?|'
      '$_items (?:i|we) (?:still )?lack for $_dish|'
      '(?:what|$_items) (?:do )?(?:i|we) (?:still )?need to '
      '(?:shop for|purchase|buy|pick up) (?:for|to $_cook) $_dish)'
      r'$',
    ),
    _Detail.ingredients: RegExp(
      '^(?:(?:bring up |recap |name |list |let me see |read )?'
      '(?:all (?:of )?)?(?:(?:the|that|its) )?(?:full |complete )?'
      '(?:ingredient list|(?:list of )?ingredients)(?: needed)?$_forDish(?: in full| for me)?|'
      '(?:which|what) (?:foods|ingredients) are used to $_cook $_dish)'
      r'(?: again)?$',
    ),
    _Detail.method: RegExp(
      "^(?:(?:let's see |let me see |run through |read |review |repeat )?"
      '(?:(?:the|its) )?(?:actual )?(?:preparation |cooking )?(?:directions|instructions|steps|method)'
      '(?: for $_dish| to $_cook $_dish| for me| for us)?|'
      '(?:guide|talk|walk) (?:me|us) through (?:cooking|preparing|making) $_dish|'
      'how to put $_dish together)'
      r'(?: again)?$',
    ),
  };

  static MealDetail? read(String original) {
    final text = original.replaceFirst(_intro, '');
    for (final query in _queries.entries) {
      if (query.value.hasMatch(text)) return MealDetail._(query.key);
    }
    return null;
  }
}
