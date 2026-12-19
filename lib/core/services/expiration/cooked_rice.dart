import '../../utils/search_key.dart';

// Match explicit preparation words only. "Uncooked rice" must stay dry.
final _prepared = RegExp(
  r' (?:'
  r'(?:cooked|leftover|steamed|boiled|fried) (?:(?:brown|white|basmati|jasmine) )?rice'
  r'|rice (?:cooked|leftovers)'
  r'|arroz (?:(?:blanco|integral|basmati) )?(?:cocido|hervido|frito|sobrante|al vapor)'
  r'|(?:ال)?ا?رز (?:(?:ال)?(?:ابيض|بني|بسمتي) )?(?:ال)?(?:مطبوخ|مسلوق|مقلي)'
  r'|بقايا (?:ال)?ا?رز'
  r') ',
);

final _separator = RegExp(r'[^\p{L}]+', unicode: true);

bool isCookedRice(String name) {
  final words = kitchenSearchKey(name).replaceAll(_separator, ' ');
  return _prepared.hasMatch(' $words ');
}
