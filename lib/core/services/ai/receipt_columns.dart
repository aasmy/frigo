/// Keep product identifiers separate from the counts and unit prices that
/// can follow them. Some tills print the code to the right of the name.
class ReceiptColumns {
  ReceiptColumns(String merchant, List<String> lines)
    : superstore =
          merchant == 'Real Canadian Superstore' ||
          lines.any(
            (line) => _leftCode.hasMatch(line) && _taxFlag.hasMatch(line),
          ),
      walmart = merchant == 'Walmart';

  final bool superstore;
  final bool walmart;
  bool _health = false;

  static final _canadianPostcode = RegExp(
    r'\b[ABCEGHJ-NPRSTVXY]\d[ABCEGHJ-NPRSTV-Z] ?\d[ABCEGHJ-NPRSTV-Z]\d\b',
    caseSensitive: false,
  );
  static final _province = RegExp(
    r',\s*(?:AB|BC|MB|NB|NL|NS|NT|NU|ON|PE|QC|SK|YT)\b',
    caseSensitive: false,
  );

  bool isCanadian(Iterable<String> header) =>
      (superstore || walmart) &&
      (header.any(_canadianPostcode.hasMatch) ||
          header.any(_province.hasMatch) ||
          (superstore && header.any(_banner.hasMatch)));

  static final _banner = RegExp(
    r'\b(?:RCSS|REAL CANA\w*)\b',
    caseSensitive: false,
  );
  static final _section = RegExp(
    r'^\d{2}\s*[-–]\s*\d?[A-Z][A-Z0-9]+',
    caseSensitive: false,
  );
  static final _healthSection = RegExp(
    r'\b(?:HEALTH|PHARMACY|COSMETICS)',
    caseSensitive: false,
  );
  static final _taxFlag = RegExp(
    r'\s+[GTH]?[MHN]RJ(?=\s|$|\d)',
    caseSensitive: false,
  );
  static final _leftCode = RegExp(
    r'^(\(\d{1,3}\)\s*)?(?:\(?\)\s*)?\d{8,14}(?!\d)\s*(?=[A-Za-z])',
  );
  static final _priceNote = RegExp(
    r'^[S$]?\d{1,4}\.\s*\d{2}\.?\s+(?:EA\s+OR\b|'
    r'[LI1][MN]T\s*\d+[,.]\s*[S$]?\d+\.\s*\d{2}\b|'
    r'[A-Z1]{2,3}\s*\d+[,.]\s*[S$]?\d+\.\s*\d{2}\s*[EG]A)',
    caseSensitive: false,
  );
  static final _loyalty = RegExp(
    r'\b(?:IN-STORE [O0]FFERS?|PTS)\b',
    caseSensitive: false,
  );
  static final _checkout = RegExp(
    r'^(?:RECYCLING|DEPOSIT|ENVIR[O0]|YOUR STORE|MULTI (?:DISCOUNT|\d+$))',
    caseSensitive: false,
  );
  static final _checkoutTotal = RegExp(
    r'^(?:SU[B38A]\s*)?T[O0D][T1][A4R][L1]\s*[:$]?\s*\d{1,6}[. ]\d{2}$',
    caseSensitive: false,
  );
  static final _discount = RegExp(
    r'\d+\.\d{2}\s*-\s*[A-Z]{0,2}$',
    caseSensitive: false,
  );
  static final _measure = RegExp(
    r'^(?:\d+\.\d{1,3}\s*(?:KG|G|LBS?)\b|\d+\s*@)',
    caseSensitive: false,
  );
  static final _rateRow = RegExp(
    r'^(\d{1,3})\s*@\s*[s$]?(\d{1,4}\.\s*\d{2})(?!\d)',
    caseSensitive: false,
  );
  static final _amount = RegExp(r'(?<![\d.])(\d{1,4}\.\d{2})\s*[A-Z]?$');
  static final _scaleRow = RegExp(
    r'^(\d{1,2}\.\d{3})\s*(M[IL1]|GR|K[A-Z9])\s*[@SE$]\s*'
    r'(\d{1,4}\.\d{2})\s*/([A-Z9!]{2})[A-Z! $]{0,20}(\d{1,4}\.\d{2})\s*[A-Z]{0,6}$',
    caseSensitive: false,
  );
  static final _ambiguousScale = RegExp(
    r'^(?:[A-Z]{1,2}\s+)?[A-Z0]?\d{3,}\s*(?:KG|LBS?)\s*@\s*\d+\.\d{2}\s*/\S+\s+(\d+\.\d{2})\s*[A-Z]?$',
    caseSensitive: false,
  );
  // A missing space can join the barcode and price. Splitting at a guessed
  // position would invent the amount, so leave the entire token out.
  static final _mergedPrice = RegExp(r'\d{8,}\.\d{2}(?!\d)');
  static final _bottleFee = RegExp(r'^(?:BC\s+)?CRF\b', caseSensitive: false);
  static final _multiBuy = RegExp(r'\d\s*FOR\b', caseSensitive: false);
  static final _nonFood = RegExp(
    r'\b(?:LDRY|BAT BTN|TISS)\b',
    caseSensitive: false,
  );
  static final _fee = RegExp(
    r'^(?:RECYCL\s*ING FEE|DEPOS[I!T1]T)',
    caseSensitive: false,
  );
  static final _math = RegExp(
    r'^\d{1,3}\s+\d{1,4}[/.]\d{1,4}.{0,50}\d{1,4}\.\d{2}$',
  );
  // Some scans lose the @ glyph. Require EA, both prices and the same
  // integer-cent check as an intact rate before attaching it to a product.
  static final _missingAt = RegExp(
    r'^(\d{1,3})\s+[S$]?(\d{1,4}\.\s*\d{2})\s+EA\s+(?=\d)',
    caseSensitive: false,
  );
  static final _priced = RegExp(r'\d+\.\d{2}\b');
  static final _spacedPrice = RegExp(r'\$(\d{1,3}) (\d{2})(?= [A-Z]\b)');
  static final _inlineCode = RegExp(
    r'(?<=\s)\d{8,14}(?!\d|[.,]\d)[A-Z]{0,2}[.+]?(?:\s*[@/]|(?=\s|$))',
    caseSensitive: false,
  );
  static final _product = RegExp(r'[A-Za-z]{2}');
  static final _splitWeight = RegExp(
    r'^(\d{1,2})\.\s+(\d{3})\s*(kg|lbs?)\b',
    caseSensitive: false,
  );

  static bool hasProductCode(String line) {
    final code = _inlineCode.firstMatch(line);
    return code != null && _product.hasMatch(line.substring(0, code.start));
  }

  // Read department headings even when the first product comes later.
  bool section(String line) {
    if (!superstore || !_section.hasMatch(line) || _priced.hasMatch(line)) {
      return false;
    }
    _health = _healthSection.hasMatch(line);
    return true;
  }

  bool review(String line, String? previous) =>
      _bottleFee.hasMatch(line) ||
      (_multiBuy.hasMatch(line) && _discount.hasMatch(line)) ||
      (superstore &&
          (_health ||
              _fee.hasMatch(line) ||
              _loyalty.hasMatch(line) ||
              _missingAt.hasMatch(line) ||
              _math.hasMatch(line) ||
              _rateRow.hasMatch(line) ||
              (previous != null &&
                  _fee.hasMatch(previous) &&
                  !hasLeadingItem(line) &&
                  RegExp(r'^\d').hasMatch(line)))) ||
      ((superstore || walmart) &&
          (_checkout.hasMatch(line) ||
              _discount.hasMatch(line) ||
              _nonFood.hasMatch(line)));

  bool priceNote(String line) => superstore && _priceNote.hasMatch(line);

  bool checkoutTotal(String line) =>
      (walmart || superstore) && _checkoutTotal.hasMatch(line);

  bool hasLeadingItem(String line) => superstore && _leftCode.hasMatch(line);

  static int _digits(String value) => int.parse(value.replaceFirst('.', ''));

  // Accept bleed-through only when the printed thousandths and rate
  // account for the final amount to the nearest cent. Both unit labels
  // must confirm kilograms before passing the weight to the parser.
  ({double? total, String? measured})? scale(String line, String? previous) {
    final match = _ambiguousScale.firstMatch(line);
    if (match != null) return (total: double.parse(match[1]!), measured: null);
    final row = _scaleRow.firstMatch(line);
    if (row == null) return null;
    if (!walmart &&
        !superstore &&
        (previous == null || !hasProductCode(previous))) {
      return null;
    }
    final cents = (_digits(row[1]!) * _digits(row[3]!) + 500) ~/ 1000;
    if (cents != _digits(row[5]!)) return (total: null, measured: null);
    if (row[2]!.toUpperCase() == 'KG' && row[4]!.toUpperCase() == 'KG') {
      return (total: null, measured: '${row[1]} kg @ ${row[3]} /kg ${row[5]}');
    }
    return (total: double.parse(row[5]!), measured: null);
  }

  // Discard bleed-through between a unit rate and a total only when the
  // printed count and price independently confirm the exact cents.
  ({String line, int count, int cents})? verifiedRate(String line) {
    if (!superstore) return null;
    final rate = _rateRow.firstMatch(line) ?? _missingAt.firstMatch(line);
    if (rate == null) return null;
    final total = _amount.firstMatch(line.substring(rate.end));
    if (total == null) return null;
    final each = rate[2]!.replaceAll(' ', '');
    final count = int.parse(rate[1]!);
    final amount = _digits(total[1]!);
    if (count == 0 || count * _digits(each) != amount) return null;
    return (line: '$count @ $each ${total[1]}', count: count, cents: amount);
  }

  String clean(String line) {
    line = line.replaceAll(_mergedPrice, ' ');
    final weight = _splitWeight.firstMatch(line);
    if (weight != null) {
      return '${weight[1]}.${weight[2]} ${weight[3]}${line.substring(weight.end)}';
    }
    if (superstore) {
      line = line.replaceAll(_taxFlag, ' ');
    }
    line = line.replaceFirstMapped(_leftCode, (m) => m[1] ?? '');
    if (hasProductCode(line) && !_measure.hasMatch(line)) {
      line = line.replaceAll(_inlineCode, ' ');
      if (walmart) {
        line = line.replaceFirstMapped(_spacedPrice, (m) => '${m[1]}.${m[2]}');
      }
    }
    return line.replaceAll(RegExp(' +'), ' ').trim();
  }
}
