final _optionalMarks = RegExp(r'[\u0301\u0308\u0640\u064B-\u0652\u0670]');
final _vowels = RegExp('[áéíóúüأإآ]');
const _plain = {
  'á': 'a',
  'é': 'e',
  'í': 'i',
  'ó': 'o',
  'ú': 'u',
  'ü': 'u',
  'أ': 'ا',
  'إ': 'ا',
  'آ': 'ا',
};

/// Fold common keyboard variants only for searching. Keep stored names intact.
String kitchenSearchKey(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll(_optionalMarks, '')
    .replaceAllMapped(_vowels, (match) => _plain[match[0]]!);
