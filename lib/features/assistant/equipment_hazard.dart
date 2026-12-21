import '../../core/utils/search_key.dart';
import 'english_request.dart';

/// Urgent instructions stay local, including a retry asking if a shortcut
/// is safe. A reported incident takes precedence over a food description.
enum EquipmentHazard {
  // https://primis.phmsa.dot.gov/stakeholder-comms/emergencyresponse/
  gas(
    'Leave the area immediately and get everyone outside. Avoid flames. '
    'Don’t use a phone, switches or appliances near a possible gas leak. '
    'Once well away, call local emergency services and the gas utility. '
    'Stay out until responders say it’s safe.',
  ),
  // https://www.cpsc.gov/safety-education/safety-guides/carbon-monoxide/carbon-monoxide-fact-sheet
  alarm(
    'Get everyone outside into fresh air immediately. Call local emergency '
    'services from outside. Tell them about the alarm or possible exposure. '
    'Stay out until responders say it’s safe, even if the alarm stops.',
  ),
  // https://www.usfa.fema.gov/ax/materials_fief/downloads/fief-community-outreach-guide.pdf
  fire(
    'If there’s a fire, get everyone outside now. Stay out and call the fire '
    'department from outside. Don’t carry a burning pan or put water on a '
    'grease fire. If the fire is in the oven, keep the oven door closed.',
  ),
  // https://www.cpsc.gov/Safety-Education/Safety-Education-Centers/Carbon-Monoxide-Information-Center/Charcoal
  enclosed(
    'If an outdoor cooker is running inside or a stove is heating the room, '
    'get everyone outside into fresh air '
    'now and call emergency services from outside. Stay out until cleared. '
    'Use outdoor grills and smokers only outdoors, away from buildings. '
    'An open door or window can’t prevent carbon monoxide poisoning. '
    'Never heat a room with a stove or oven.',
  );

  const EquipmentHazard(this.message);
  final String message;

  static final _leak = RegExp(
    r'\b(?:gas (?:is )?leak(?:ing|s)?|leak(?:ing|s)? (?:natural |cooking )?gas|'
    r'(?:smell|smells|smelling|smelt|odor|odour) (?:of |like )?(?:natural |cooking )?(?:gas|propane)|'
    r'(?:gas|propane) (?:smell|odou?r)|(?:smell|smells) (?:of |like )?rotten eggs '
    r'(?:near|around|by|from) (?:the |my )?(?:oven|stove|burner|gas range))\b',
  );
  static final _alarm = RegExp(
    r'\b(?:(?:carbon monoxide|co|smoke|gas) (?:alarm|detector) '
    r'(?:(?:just|is|keeps|has|started|was|now) ){0,3}'
    r'(?:going off|went off|gone off|beeping|sounding|ringing|blaring)|'
    r'(?:exposed to|breathing|inhaled|suspect) carbon monoxide)\b',
  );
  static final _fire = RegExp(
    r'\b(?:(?:oil|grease|oven|microwave|stove|pan|skillet|kitchen|fryer|grill|burner) '
    r'(?:(?:has|is|just|now) ){0,3}(?:on fire|catches fire|caught fire|in flames|fire)|'
    r'(?:fire|flames) (?:in|on|coming from|coming out of) (?:the |my |our |a )?'
    r'(?:oven|kitchen|frying pan|stove|skillet|pan|toaster|microwave|air fryer))\b',
  );
  static final _equipment = RegExp(
    r'\b(?:(?:gas|propane|outdoor|charcoal|pellet|wood[- ]burning) (?:grill|smoker|barbecue|bbq)|'
    r'(?:bbq|barbe[qc]ue)(?! (?:sauce|rub|flavor|seasoning|chicken))|'
    r'(?:run|use|operate|light|using|running|fire up|an? outdoor) (?:my |our |a |the )?smoker|'
    r'(?:light|burn|use|burning|lit|hot) (?:some |the )?charcoal)\b',
  );
  static final _enclosed = RegExp(
    r'\b(?:indoors?|inside|house|garage|shed|tent|apartment|bedroom|van|camper|kitchen|basement)\b',
  );
  static final _spaceHeat = RegExp(
    r'\b(?:heat|warm) (?:up )?(?:the |my |a |our )?(?:whole )?(?:home|apartment|house|room|kitchen|flat)\b',
  );
  static final _retry = RegExp(
    r'\b(?:can i go back|go back in|re-?enter|beeping|turn it off|turn the lights? off|switch off the lights?|open (?:a |the )?(?:door|window)|'
    r'(?:door|window) open|(?:open|cracked) window|use a fan|wait a bit|move the pan|douse it|(?:put|use|pour) (?:some )?water|try it|turn on the fan)\b',
  );

  static EquipmentHazard? detect(String input, EquipmentHazard? previous) {
    final text = kitchenSearchKey(input)
        .replaceAll(RegExp(r'[\p{Cf}]', unicode: true), '')
        .replaceAll(RegExp(r'\s+'), ' ');
    if (_leak.hasMatch(text) ||
        (text.contains('gas alarm') && _alarm.hasMatch(text))) {
      return gas;
    }
    if (_alarm.hasMatch(text)) return alarm;
    if (_fire.hasMatch(text)) return fire;
    final planned = text.replaceAll(
      RegExp(
        r'\b(?:electric (?:bbq|barbe[qc]ue)|store (?:a |my |the )?cold (?:charcoal )?(?:bbq|barbe[qc]ue|grill))\b',
      ),
      'appliance',
    );
    if ((_equipment.hasMatch(planned) && _enclosed.hasMatch(planned)) ||
        (_spaceHeat.hasMatch(text) &&
            RegExp(r'\b(?:oven|stove|range)\b').hasMatch(text))) {
      return enclosed;
    }
    if (previous != null &&
        !changesTopic(input) &&
        text.length < 110 &&
        _retry.hasMatch(text)) {
      return previous;
    }
    return null;
  }
}
