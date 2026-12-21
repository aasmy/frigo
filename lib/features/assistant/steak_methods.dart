part of 'kitchen_lesson.dart';

// https://www.beefitswhatsfordinner.com/cooking/skillet-to-oven-basics
// https://www.beefitswhatsfordinner.com/cooking/grilling-basics
// https://www.foodsafety.gov/blog/how-grill-safely-summer
// Show the existing safety chart rather than supplying a time for an
// unknown thickness or judging the center by the appearance of the crust.
abstract final class _Steak {
  static const _check =
      'Check the thickest part with a food thermometer. Follow the beef '
      'steak row in the temperature chart, including the rest before slicing.';
  static const _foods = 'beef, steak, sirloin, ribeye';
  static const _pan = KitchenLesson(
    'For a browned crust, heat a heavy skillet, then sear the beef steak '
    'on both sides. Reduce the heat if the surface starts to char. '
    'For a smoky flavor, you can use an outdoor grill instead. $_check',
    foods: _foods,
    doneness: true,
  );
  static const _grill = KitchenLesson(
    'Preheat a clean outdoor grill. Put the chilled beef steak over direct '
    'heat and turn with tongs to brown both sides. Move it to a cooler '
    'part of the grill if it starts to char. $_check',
    foods: _foods,
    doneness: true,
  );
  static const _oven = KitchenLesson(
    'Use an oven-safe skillet. Sear the beef steak on both sides on the '
    'stovetop, then transfer the skillet to a preheated oven to finish. '
    'Use oven mitts for the hot handle. $_check',
    foods: _foods,
    doneness: true,
  );

  static final _request = RegExp(
    r'^(?:how (?:(?:do|would|should|can|could) (?:i|you|we) |to )|'
    r'what is (?:a |the )?(?:best |good |easy )?way to |'
    r'which (?:method|technique) is best for |'
    r'what are (?:some |the )?(?:good |best )?(?:techniques|methods|ways) (?:for |to |of )?)'
    r'(cook|cooking|make|prepare|grill|sear|pan sear|barbecue|bbq|fry|pan fry) '
    r'(?:a |my |the )?(?:best |perfect )?(?:beef )?(?:(?:rib ?eye|sirloin)(?: steaks?)?|steaks?)'
    r'(?: (?:at home|for dinner|outside|outdoors)| (?:on|in) (?:a |my |the |an )?'
    r'((?:(?:outdoor|gas|charcoal) )?(?:grill|barbecue|bbq)|(?:cast iron )?(?:skillet|pan)|oven|stove ?top|stove))?$',
  );
  static final _switch = RegExp(
    r'^(?:what if i want to |how (?:do|can|should) i |what about |how about )'
    r'(grill(?:ing)?|the grill|the oven|a skillet|a pan)(?: it)?(?: instead)?$',
  );
  static KitchenLesson? answer(String input, KitchenLesson? previous) {
    final question = input.replaceAll('-', ' ');
    final request = _request.firstMatch(question);
    if (request == null) {
      if (previous != _pan && previous != _oven && previous != _grill) {
        return null;
      }
      final follow = _switch.firstMatch(question)?[1];
      if (follow == null) return null;
      if (follow.contains('grill')) return _grill;
      return follow.contains('oven') ? _oven : _pan;
    }
    final action = request[1]!;
    final tool = request[2];
    final grill = RegExp(r'grill|bbq|barbecue');
    if (tool != null && grill.hasMatch(action) && !grill.hasMatch(tool)) {
      return null;
    }
    if (tool == 'oven') return _oven;
    if (grill.hasMatch(tool ?? action)) return _grill;
    return _pan;
  }
}
