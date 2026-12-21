import 'text_normalizer.dart';

/// Observable layout and character counts only. No store IDs, product names
/// or raw amounts are passed to the classifier.
class ReceiptLayout {
  ReceiptLayout(List<String> lines)
    : _rows = lines.map(_Row.new).toList(growable: false);

  final List<_Row> _rows;
  static const width = 34;

  List<int> features(int index) {
    final row = _rows[index];
    final remaining = _rows.length - 1 - index;
    final position = index * 20 ~/ _rows.length;
    int distance(int step, bool Function(_Row) matches) {
      for (var d = 1; d <= 6; d++) {
        final n = index + d * step;
        if (n < 0 || n >= _rows.length) break;
        if (matches(_rows[n])) return d;
      }
      return 7;
    }

    final nearby = <_Row>[
      for (var d = -2; d <= 2; d++)
        if (d != 0 && index + d >= 0 && index + d < _rows.length)
          _rows[index + d],
    ];
    return [
      index,
      remaining,
      position,
      _rows.length,
      row.text.length,
      row.words,
      row.letters,
      row.digits,
      row.capitals,
      row.symbols,
      row.prices,
      row.priceTail,
      row.maxWord,
      row.maxDigits,
      row.quantity ? 1 : 0,
      row.leadingCount ? 1 : 0,
      row.currency ? 1 : 0,
      row.contact ? 1 : 0,
      row.time ? 1 : 0,
      row.address ? 1 : 0,
      row.payment ? 1 : 0,
      row.summary ? 1 : 0,
      row.separator ? 1 : 0,
      row.discount ? 1 : 0,
      distance(-1, (r) => r.prices > 0),
      distance(1, (r) => r.prices > 0),
      distance(-1, (r) => r.summary || r.payment),
      distance(1, (r) => r.summary || r.payment),
      distance(-1, (r) => r.time || r.contact),
      distance(1, (r) => r.time || r.contact),
      nearby.where((r) => r.prices > 0 && r.letters > 1).length,
      nearby.where((r) => r.prices == row.prices).length,
      nearby.where((r) => r.address || r.contact || r.payment || r.time).length,
      nearby.where((r) => r.digits > 0 && r.letters < 2).length,
    ];
  }
}

class _Row {
  static final _word = RegExp('[A-Za-z]+');
  static final _upper = RegExp('[A-Z]');
  static final _number = RegExp(r'\d+');
  static final _symbol = RegExp(r'[^A-Za-z0-9\s]');
  static final _quantity = RegExp(
    r'\d\s*(KG|G|OZ|LBS?|ML|L|PCS?|CT|PK|X)\b|@\s*\d',
  );
  static final _count = RegExp(r'^\(?\d{1,2}(\)|\s|X)');
  static final _money = RegExp(r'[$€£]|\b(USD|CAD|EUR|GBP|AED|EGP)\b');
  static final _contact = RegExp(
    r'WWW|HTTP|\.COM|[A-Z]@|TEL\b|PHONE|FAX\b|\d{3}[- )]+\d{3}',
  );
  static final _time = RegExp(
    r'\d\s*:\s*\d|\d[/-]\d{1,2}[/-]\d|\b(DATE|TIME|AM|PM)\b',
  );
  static final _address = RegExp(
    r'\b(AVE|ST|STREET|BLVD|RD|ROAD|HWY|DR|SUITE|CITY|FLOOR|ADDRESS|LOCATION)\b',
  );
  static final _payment = RegExp(
    r'\b(PAID|CASH|CREDIT|DEBIT|TENDER|CARD|VISA|AMEX|AUTH|CHANGE|PAYMENT|APPROVED|BALANCE|CUSTOMER|CASHIER|RECEIPT|ORDER|TERMINAL|TRANS|REGISTER|INVOICE|STORE|CHECK|TABLE|GUEST|SERVER)\b',
  );
  static final _summary = RegExp(
    r'TOTAL|\b(SUB|NET|DUE|TAX\w*|AMOUNT|GST|VAT|HST|TIP|GRATUITY|ITEMS|SERVICE|DELIVERY|ROUNDING|THANK)\b',
  );
  static final _separator = RegExp(r'[*=_-]{2,}|#|:');
  static final _discount = RegExp(
    r'%|DISCOUNT|SAVINGS|COUPON|POINTS|REWARD|-\s*[$\d]',
  );

  _Row(this.text) {
    for (final m in _word.allMatches(text)) {
      words++;
      letters += m.end - m.start;
      if (maxWord < m.end - m.start) maxWord = m.end - m.start;
    }
    for (final m in _number.allMatches(text)) {
      digits += m.end - m.start;
      if (maxDigits < m.end - m.start) maxDigits = m.end - m.start;
    }
    for (final m in ReceiptTextTools.pricePattern.allMatches(text)) {
      prices++;
      priceTail = text.length - m.end;
    }
  }

  final String text;
  late final _caps = text.toUpperCase();
  int words = 0, letters = 0, digits = 0, maxWord = 0, maxDigits = 0;
  int prices = 0, priceTail = 127;
  int get capitals => _upper.allMatches(text).length;
  int get symbols => _symbol.allMatches(text).length;
  bool get quantity => _quantity.hasMatch(_caps);
  bool get leadingCount => _count.hasMatch(_caps);
  bool get currency => _money.hasMatch(_caps);
  late final contact = _contact.hasMatch(_caps);
  late final time = _time.hasMatch(_caps);
  late final address = _address.hasMatch(_caps);
  late final payment = _payment.hasMatch(_caps);
  late final summary = _summary.hasMatch(_caps);
  bool get separator => _separator.hasMatch(_caps);
  bool get discount => _discount.hasMatch(_caps);
}
