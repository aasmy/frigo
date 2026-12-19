final _marks = RegExp(r'[\p{M}\p{Cf}ـ]', unicode: true);
final _token = RegExp(r'[\p{L}\p{N}_]+', unicode: true);

/// A repeated phrase must appear at least three times in a row and cover
/// six tokens. Keep this check in sync with the text endpoint.
bool hasReplyLoop(String text) {
  final words = _token
      .allMatches(text.toLowerCase().replaceAll(_marks, ''))
      .map((match) => match[0]!)
      .toList(growable: false);
  for (var width = 1; width <= 16 && width * 3 <= words.length; width++) {
    var matched = 0;
    for (var i = width; i < words.length; i++) {
      matched = words[i] == words[i - width] ? matched + 1 : 0;
      if (matched + width >= 6 && matched + width >= width * 3) return true;
    }
  }
  return false;
}
