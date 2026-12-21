import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../models/enums.dart';
import '../../models/receipt_item.dart';
import '../../utils/search_key.dart';
import '../recipes/ingredients.dart';
import 'food_knowledge_base.dart';
import 'receipt_columns.dart';
import 'receipt_layout.dart';
import 'receipt_line_model.dart';
import 'receipt_review.dart';
import 'text_normalizer.dart';

/// Structured result of reading a receipt.
class ReceiptParseResult {
  const ReceiptParseResult({
    required this.merchant,
    required this.date,
    required this.currency,
    required this.items,
  });

  final String merchant;
  final DateTime? date;
  final String currency;
  final List<ReceiptItem> items;
}

/// Turns a raw OCR dump into structured, de-noised grocery items.
///
/// Rather than trying to understand every line, it first works out the *shape*
/// of the receipt — where the item list starts and ends — then classifies each
/// line inside that window as a product, a continuation of the product above
/// (weight / "N @ price" math), a department header, or junk. That structural
/// pass is what makes it survive very different receipt layouts.
class ReceiptParser {
  ReceiptParser([Uuid? uuid]) : _uuid = uuid ?? const Uuid();

  final Uuid _uuid;

  /// Test-only: prints per-line classification.
  static bool debugTrace = false;

  // Footer starts here — nothing after this is a grocery.
  static final RegExp _footer = RegExp(
    r'\b(SUB\s*-?\s*TOTAL|TOTAL|BALANCE|AMOUNT\s+DUE|GRAND\s+TOTAL|CHANGE\s+DUE)\b'
    r'|^(?:الإجمالي|الاجمالي|المجموع|إجمالي|اجمالي)(?:[\s:]|$)',
    caseSensitive: false,
  );

  static const _departments = {
    'PRODUCE', 'GROCERY', 'DAIRY', 'DELI', 'MEAT', 'SEAFOOD', 'FISH', 'BAKERY',
    'FROZEN', 'PHARMACY', 'HABA', 'HEALTH', 'BEAUTY', 'HOUSEHOLD', 'GENERAL',
    'MERCHANDISE', 'LIQUOR', 'BEER', 'WINE', 'FLORAL', 'NATURAL', 'SNACKS',
    'BEVERAGES', 'PANTRY', 'PET', 'BULK', 'REFRIGERATED',
  };

  static const _taxCodes = {
    'M', 'R', 'J', 'H', 'P', 'G', 'X', 'O', 'N', 'F', 'T', 'W', 'A', 'S', 'D',
    'MRJ', 'MRj', 'HMRJ', 'MR', 'RJ', 'HM', 'FS', 'TF', 'HD', 'GST', 'PST',
    'HST', 'QST', 'FP', 'FPM',
  };

  static const _junkKeywords = [
    'RCSS', 'METROTOWN', 'KINGSWAY', 'OPTIMUM', 'POINTS', 'EARNED', 'REWARD',
    'PC FINANCIAL', 'PC MONEY', 'MONEY ACCOUNT', 'RETAIN', 'VALIDATION',
    'CUSTOMER COPY', 'THANK', 'APPROVED', 'TRANS.', 'TRANS ', 'ACCOUNT:',
    'ACCOUNT ', 'CARD TYPE', 'CARD NUMBER', 'CARD #', 'DATETIME', 'DATE:',
    'DATE ', 'TIME:', 'REF #', 'REF#', 'REF.', 'REF:', 'AUTH #', 'AUTH#',
    'AUTH:', 'AUTH.', 'GST', 'PST', 'HST', 'QST',
    'ENTRY METHOD', 'CONTACTLESS', 'TERMINAL', 'MERCHANT',
    'STORE #', 'STORE#', 'ST#', 'OP#', 'MANAGER', 'CASHIER', 'PHONE', 'TEL:',
    'TEL ', 'WWW', 'HTTP', '.COM', '.CA', 'SURVEY', 'ITEMS SOLD', '# ITEMS',
    'YOU COULD HAVE', 'PURCHASE', 'CHANGE', 'TENDER', 'ROUNDING', 'DEPOSIT',
    'ENVIRO', 'RECYCL', 'SUBTOTAL', 'PAYMENT', 'VISA', 'DEBIT', 'MASTERCARD',
    'MASTER CARD', 'AMEX', 'INTERAC', 'CREDIT', 'PC EXPRESS', 'LOYALTY',
    'MEMBER', 'SAVINGS', 'INVOICE', 'RECEIPT', 'COPY',
  ];

  static final RegExp _addressLine = RegExp(
    r'\b(AVE|AVENUE|BLVD|BOULEVARD|STREET|ST|RD|ROAD|DRIVE|DR|WAY|HWY|SUITE|UNIT|PLACE|PL|COURT|CRES)\b\.?\s*$',
    caseSensitive: false,
  );
  static final RegExp _masked = RegExp(r'[*x]{3,}', caseSensitive: false);
  static final RegExp _noLetters = RegExp(r'^[^A-Za-zء-ي]*$');
  static final RegExp _arabic = RegExp(r'[ء-ي]');
  static final RegExp _deptHeader =
      RegExp(r"^\d{0,3}\s*[-–—]?\s*[A-Z][A-Z &/.'’-]{2,}$");

  static final RegExp _leadingParenQty = RegExp(r'^\s*\((\d{1,3})\)\s*');
  static final RegExp _leadingCode = RegExp(r'^\s*#?\d{3,}\s+');
  static final RegExp _trailingPrice = RegExp(r'(\d+[.,]\d{2})\s*$');
  static final _price = ReceiptTextTools.pricePattern;
  static final RegExp _weight =
      RegExp(r'(-?\d*\.?\d+)\s*(kg|lbs?|g)\b', caseSensitive: false);
  static final RegExp _netWeight =
      RegExp(r'(-?\d*\.?\d+)\s*(kg|lbs?|g)\s*net\b', caseSensitive: false);
  static final _rate = ReceiptTextTools.ratePattern;
  static final RegExp _nAt = RegExp(r'(?<![\d.,])\(?(\d{1,3})\)?\s*@');

  static final _columnHeading = RegExp(
    r'\b(?:QTY|ITEM|PRICE|DESCRIPTION)\b.*\bTOTAL\b',
    caseSensitive: false,
  );

  // Some stores print the amount saved above the basket. Never skip a
  // payment total just because the same line also advertises savings.
  static final _promotionTotal = RegExp(
    r'^[\s*#-]*(?:(?:YOUR |COUPON )?(?:SAVINGS|DISCOUNTS?|PROMOTIONS?) TOTAL'
    r'|TOTAL (?:(?:NON[- ]?)?COUPON |CARD |STORE )?(?:SAVINGS|DISCOUNTS?|PROMOTIONS?))'
    r'\b(?:\s+OF)?[\s:*#$-]*\d+[.,]\d{2}[\s*-]*$',
    caseSensitive: false,
  );
  static final _checkoutTenths = RegExp(
    r'^(?:SUB\s*-?\s*|GRAND\s+)?TOTAL\s*:?\s+\$?\d{1,6}\.\d$',
    caseSensitive: false,
  );

  static bool _isSavings(String text) => _promotionTotal.hasMatch(text);

  static final _adjustment = RegExp(
    r'\b(?:E?COUPON|DISCOUNT|PROMO(?:TION)?|REG\s*PRICE|CARD\s*SAV|'
    r'BAG REFUND|YOU SAVED|TARE WEIGHT|LOYALTY|SAVINGS)\b',
    caseSensitive: false,
  );
  static final _tillHeader = RegExp(
    r'\b(?:QTY|QUANTITY)\b.*\b(?:DESCRIPTION|PRICE|ITEM)\b|'
    r'\b(?:INVOICE|ORDER|CHECK|STAFF|SERVER|PAX|TABLE|BILL|SERVED BY)\b\s*(?:NO\b|[:#]|\d)',
    caseSensitive: false,
  );
  static final _tenths = RegExp(r'(?:^|\s)\$?(\d{1,6})\.(\d)$');
  static final _hasLabel = RegExp('[A-Za-z]{3,}');

  // A lone decimal may be a size. Require a consistent column and an exact
  // match to a separately printed checkout amount, using integer tenths.
  static void _normalizeMoneyColumn(List<String> lines) {
    final end = lines.indexWhere((line) => _footer.hasMatch(line) &&
        !_isSavings(line) && _digit.hasMatch(line));
    if (end < 2 || !_checkoutTenths.hasMatch(lines[end])) return;
    final total = _tenths.firstMatch(lines[end]);
    if (total == null) return;
    int value(Match m) => int.parse(m[1]!) * 10 + int.parse(m[2]!);
    final amounts = <int>[];
    var sum = 0;
    for (var i = 0; i < end; i++) {
      final line = lines[i];
      if (_price.hasMatch(line) || line.contains('@')) return;
      final amount = _tenths.firstMatch(line);
      if (amount == null) continue;
      if (!_hasLabel.hasMatch(line) || _adjustment.hasMatch(line) ||
          _weight.hasMatch(line) || _tillHeader.hasMatch(line)) {
        return;
      }
      amounts.add(i);
      sum += value(amount);
    }
    if (amounts.length < 2 || sum == 0 || sum != value(total)) return;
    for (final i in amounts) {
      lines[i] += '0';
    }
  }

  ReceiptParseResult parse(String rawOcr, {ReceiptLineModel? model}) {
    final printedCurrency = _detectCurrency(rawOcr);
    final text = ReceiptTextTools.preprocessOcr(rawOcr.replaceAll(_currencyMark, ' '));
    final lines = text.split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .map(_normalizeDateHeader)
        .toList();

    final merchant = _detectMerchant(lines);
    final columns = ReceiptColumns(merchant, lines);
    final currency = printedCurrency ??
        (columns.isCanadian(rawOcr.split(RegExp(r'[\r\n]+')).take(15)) ? 'CAD' : 'USD');
    final date = _detectDate(lines);
    // Keep unusually large documents and other scripts on the original path.
    if (lines.length > 512 || rawOcr.length > 32000 || _arabic.hasMatch(rawOcr)) {
      model = null;
    }
    if (model != null) _normalizeMoneyColumn(lines);
    final layout = model == null ? null : ReceiptLayout(lines);

    // 1. End of the item list = first totals/footer line.
    bool footer(String line) =>
        columns.checkoutTotal(line) ||
        (_footer.hasMatch(line) && (layout == null || !_isSavings(line)));
    var end = lines.indexWhere(footer);
    if (end < 0) end = lines.length;

    // 2. Start of the item list = the line after the first department header,
    //    or the first line that looks like a priced product.
    var start = 0;
    final deptIdx = lines.take(end).toList().indexWhere(_isDepartmentHeader);
    final firstItem = lines.take(end).toList().indexWhere(
      (l) => columns.hasLeadingItem(l) || _looksLikeItem(l, columns),
    );
    if (deptIdx >= 0) {
      start = deptIdx + 1;
      // A later department heading must not discard earlier priced items.
      if (firstItem >= 0 && firstItem < deptIdx &&
          (columns.hasLeadingItem(lines[firstItem]) ||
              (layout != null && _namedAmount.hasMatch(lines[firstItem]) &&
                  model!.score(layout, firstItem) > 0))) {
        start = firstItem;
      }
    } else if (firstItem > 0) {
      start = firstItem;
    }

    // A price column named "Total" can look like a footer. Only look beyond
    // that header for strongly supported priced rows. Never cross a real total.
    var limit = end;
    if (layout != null && end < lines.length &&
        _columnHeading.hasMatch(lines[end]) && !_digit.hasMatch(lines[end])) {
      limit = lines.indexWhere(footer, end + 1);
      if (limit < 0) limit = lines.length;
    }
    final items = <ReceiptItem>[];
    final check = <String>{};
    final adjustments = <String>{};
    for (var i = 0; i < start; i++) {
      columns.section(lines[i]);
    }
    var canContinue = false;
    for (var i = start; i < limit; i++) {
      if (columns.section(lines[i])) {
        canContinue = false;
        continue;
      }
      if (columns.priceNote(lines[i])) continue;
      final line = columns.clean(lines[i]);
      if (i == end || (layout != null && _isSavings(line))) {
        canContinue = false;
        continue;
      }
      if (i > end) {
        if (_damagedTotal.hasMatch(line)) break;
        if (_price.allMatches(line).length != 1 ||
            !_namedAmount.hasMatch(line) || _rate.hasMatch(line) ||
            _isContinuation(line) || model!.score(layout!, i) < 384) {
          continue;
        }
      }
      if (i < 6 && _storeTitle(line)) continue;
      // Continuation first — a weight / "N @ price" line has no letters and
      // would otherwise be dropped as "junk".
      final scale = columns.scale(line, i > 0 ? lines[i - 1] : null);
      if (scale != null) {
        if (canContinue && items.last.price == null) {
          if (scale.measured != null) {
            _applyContinuation(items, scale.measured!);
            final item = items.last;
            if (item.isFood && item.isLowConfidence && item.quantityKnown) {
              final produce = FoodKnowledgeBase.weighedProduce(item.rawName);
              if (produce != null) {
                // Keep the confidence and printed text for shopper review.
                items[items.length - 1] = item.copyWith(
                  normalizedName: produce.name,
                  category: produce.category,
                  storageLocation: produce.storage,
                );
              }
            }
          } else if (scale.total != null) {
            items[items.length - 1] = items.last.copyWith(price: scale.total);
          }
        }
        canContinue = false;
        continue;
      }
      final rate = columns.verifiedRate(line);
      if (rate != null && canContinue && i + 1 < limit) {
        // A limited offer can split the same purchase across two rates.
        // Require an explicit item count that agrees with both rows.
        final second = columns.verifiedRate(lines[i + 1]);
        if (second != null) {
          final item = items.last;
          if (item.quantityKnown && item.price == null &&
              !_massUnits.contains(item.unit) &&
              item.quantity == rate.count + second.count) {
            items[items.length - 1] = item.copyWith(
              price: (rate.cents + second.cents) / 100,
            );
          }
          canContinue = false;
          i++;
          continue;
        }
      }
      if (rate != null || _isContinuation(line)) {
        if (debugTrace) debugPrint('CONT         $line');
        if (canContinue || (!columns.superstore && !columns.walmart)) {
          _applyContinuation(items, rate?.line ?? line);
        }
        continue;
      }
      canContinue = false;
      if (_isDepartmentHeader(lines[i]) || _isJunk(line) || _isTaxCodeOnly(line)) {
        if (debugTrace) debugPrint('SKIP(junk)   $line');
        continue;
      }
      final item = _parseItem(line, keepShortLabels: columns.superstore ||
          columns.walmart || ReceiptColumns.hasProductCode(lines[i]));
      if (debugTrace) debugPrint('ITEM(${item?.normalizedName ?? "null"})  $line');
      if (item == null) continue;
      if (columns.review(lines[i], i > 0 ? lines[i - 1] : null)) {
        adjustments.add(item.id);
      } else if (layout != null && item.isFood) {
        if (ReceiptReview.needsReview(line) ||
            (item.isLowConfidence &&
                (_adjustment.hasMatch(line) || _tillHeader.hasMatch(line)))) {
          adjustments.add(item.id);
        } else if (item.isLowConfidence && item.price == null && !item.quantityKnown &&
            ((limit > end && i < end) ||
                model!.score(layout, i) < model.reviewCutoff)) {
          check.add(item.id);
        }
      }

      // Each printed row owns its price, package date and any following
      // weight or quantity lines, even when an earlier item has the same name.
      items.add(item);
      canContinue = !adjustments.contains(item.id);
    }

    // 3. Final sanity filter — drop rows that are only units / noise words.
    // Continuation lines may have supplied a price or a weight since scoring.
    // Leave uncertain rows editable. The model never sets names or amounts.
    final cleaned = [
      for (final item in items.where(_isPlausibleItem))
        if (adjustments.contains(item.id) ||
            (check.contains(item.id) && item.price == null && !item.quantityKnown))
          item.copyWith(included: false)
        else
          item,
    ];

    return ReceiptParseResult(
      merchant: merchant, date: date, currency: currency, items: cleaned,
    );
  }

  static final _digit = RegExp(r'\d');
  static final _damagedTotal = RegExp(
    r'^\s*(?:sub\s*)?[ti1]ot[a4]\s*[li1]\b',
    caseSensitive: false,
  );
  static final _namedAmount = RegExp(r'[A-Za-z]{3,}.*\d+[.,]\d{2}');

  // ---------------------------------------------------------------------------
  // line classification
  // ---------------------------------------------------------------------------
  bool _isDepartmentHeader(String line) {
    final u = line.toUpperCase().trim();
    if (!_deptHeader.hasMatch(u)) return false;
    final words = u
        .replaceAll(RegExp(r'[^A-Z ]'), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.length > 1)
        .toSet();
    return words.any(_departments.contains);
  }

  bool _isJunk(String line) {
    final u = line.toUpperCase();
    if (ReceiptTextTools.isChromeLine(u)) return true;
    if (_junkKeywords.any(u.contains)) return true;
    if (_masked.hasMatch(line)) return true;
    if (_noLetters.hasMatch(line) || RegExp(r'^CODE\s*:').hasMatch(u)) return true;
    if (_addressLine.hasMatch(u) && RegExp(r'\d').hasMatch(u)) return true;
    // EMV / auth data: a single long alphanumeric token, digit-heavy, no price.
    if (!line.contains(' ') &&
        RegExp(r'^[A-Z0-9]{12,}$').hasMatch(line) &&
        RegExp(r'\d').allMatches(line).length >= line.length * 0.4) {
      return true;
    }
    return false;
  }

  /// A line with a real product name (letters) and either a price or an
  /// item code — used only to locate where the list begins.
  bool _looksLikeItem(String line, ReceiptColumns columns) {
    if (_isJunk(line) || _isDepartmentHeader(line)) return false;
    if (!RegExp(r'[A-Za-z]{3,}|[ء-ي]').hasMatch(line)) return false;
    final hasPrice = RegExp(r'\d+[.,]\d{2}').hasMatch(line);
    final hasCode = _leadingCode.hasMatch(line) || _leadingParenQty.hasMatch(line);
    return hasPrice || hasCode ||
        (columns.walmart && ReceiptColumns.hasProductCode(line));
  }

  /// True when the line carries no product name, only weight / price math that
  /// belongs to the item above it.
  bool _isContinuation(String line) {
    final u = line.toUpperCase();
    if (_arabic.hasMatch(line)) return false;
    final hasWeight = RegExp(r'\d\s*(KG|LBS?|G)\b').hasMatch(u);
    final hasAtPrice = RegExp(r'@\s*\$?\d').hasMatch(line);
    final hasGrossTareNet = RegExp(r'\b(GROSS|TARE|NET)\b').hasMatch(u);
    if (!hasWeight && !hasAtPrice && !hasGrossTareNet) return false;

    var s = u.replaceAll(_weight, ' ');
    for (final w in ['KG', 'LB', 'LBS', 'ML', 'EA', 'NET', 'GROSS', 'TARE']) {
      s = s.replaceAll(RegExp('\\b$w\\b'), ' ');
    }
    // No real word left → it's just math for the item above.
    return s.replaceAll(RegExp(r'[^A-Z]'), '').length < 3;
  }

  bool _isTaxCodeOnly(String line) {
    final tokens = line
        .toUpperCase()
        .replaceAll(_trailingPrice, '')
        .split(RegExp(r'\s+'))
        .where((t) => RegExp(r'[A-Z]').hasMatch(t))
        .toList();
    return tokens.isNotEmpty && tokens.every(_taxCodes.contains);
  }

  bool _isPlausibleItem(ReceiptItem i) {
    final n = i.normalizedName.trim();
    if (n.length < 2) return false;
    final words = n
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((w) => w.length > 1 && !_taxCodes.contains(w.toUpperCase()))
        .toList();
    if (words.isEmpty) return false;
    const noise = {
      'kg', 'lb', 'net', 'gross', 'tare', 'each', 'ea', 'item', 'items',
      'card', 'number', 'ref', 'auth', 'cad', 'usd', 'validation', 'copy',
      'total', 'change', 'balance', 'subtotal',
    };
    return words.any((w) => !noise.contains(w));
  }

  // ---------------------------------------------------------------------------
  // item building
  // ---------------------------------------------------------------------------
  ReceiptItem? _parseItem(String rawLine, {required bool keepShortLabels}) {
    final upper = rawLine.toUpperCase();

    double? parenQty;
    var work = rawLine;

    final pq = _leadingParenQty.firstMatch(work);
    if (pq != null) {
      parenQty = double.tryParse(pq.group(1)!);
      work = work.substring(pq.end);
    }
    work = work.replaceFirst(_leadingCode, '');

    final price = _priceOf(rawLine);
    // Drop every price token and the "@ 1.29" unit-price clause, then any
    // trailing tax-code flags ("F", "MRJ").
    work = work
        .replaceAll(_rate, ' ')
        .replaceAll(_price, ' ')
        .replaceAll(r'$', ' ')
        .replaceAll(RegExp(r'\s{2,}'), ' ')
        .trim();
    work = _stripTrailingTaxCodes(work, keepShortLabels);

    // Match translated products before tokenization can split accented
    // words. Only use a whole label, without its package size or count.
    final label = work
        .replaceFirst(RegExp(r'^\d{1,2}\s+'), '')
        .replaceFirst(RegExp(
            r'\s+\d+(?:\.\d+)?\s*(?:kg|g|ml|l|ct|pk|lbs?|oz)\s*$',
            caseSensitive: false), '')
        .trim();
    final key = receiptLookupName(label);
    final translated = key != kitchenSearchKey(label);
    final arabic = _arabic.hasMatch(label);
    if (arabic && _arabic.hasMatch(key) && !RegExp(r'[A-Za-z]{3,}').hasMatch(work)) {
      return null;
    }
    final lookup = translated ? key : work;
    if (!RegExp(r'[A-Za-z]{2,}').hasMatch(lookup)) return null;
    final brand = ReceiptTextTools.extractBrand(work.toLowerCase());
    var tokens = ReceiptTextTools.tokenize(ReceiptTextTools.withoutBrands(lookup));
    if (tokens.isNotEmpty && RegExp(r'^\d+$').hasMatch(tokens.first)) {
      tokens = tokens.sublist(1);
    }
    tokens = tokens
        .where((t) => t != '%' && t.length > 1)
        .toList();
    if (tokens.isEmpty) return null;

    // Read the plant source before brand filtering can strip "almond".
    final drink = plantDrink(label);
    final canned = needsCanLabel(key);
    final recognized = drink ?? freshProteinKey(key) ?? (canned ? key : null);
    final expanded = recognized?.split(' ') ?? ReceiptTextTools.expand(tokens);
    final nonFoodHint = ReceiptTextTools.looksNonFood(upper);
    // A flavour is not the product. Preserve the printed prepared food
    // instead of fuzzy matching beet to beef or garlic hummus to garlic.
    final prepared = expanded.any(const {'borscht', 'hummus'}.contains);
    final match = nonFoodHint || prepared ? null : FoodKnowledgeBase.recognise(expanded);

    final parsedQuantity = ReceiptTextTools.quantity(rawLine);
    final qtyGuess = parsedQuantity.quantity > 0
        ? parsedQuantity
        : const QuantityGuess(1, 'piece');
    final measured = qtyGuess.explicit && qtyGuess.unit != 'piece';
    final baseQty = measured
        ? qtyGuess.quantity * (parenQty ?? 1.0)
        : parenQty ?? qtyGuess.quantity;

    if (match != null) {
      final entry = match.entry;
      // Without a printed weight or volume, keep the count in packages.
      final unit = measured
          ? qtyGuess.unit
          : _massUnits.contains(entry.unit) ? 'package' : entry.unit;
      return ReceiptItem(
        id: _uuid.v4(),
        rawName: work.isEmpty ? rawLine.trim() : work,
        normalizedName: arabic || (translated && recognized == null)
            ? label[0].toUpperCase() + label.substring(1).toLowerCase()
            : entry.name,
        brand: brand,
        category: entry.category,
        quantity: baseQty,
        quantityKnown: qtyGuess.explicit || parenQty != null,
        unit: unit,
        isFood: true,
        confidence: match.confidence,
        price: price,
        storageLocation: keepRefrigerated(rawLine) ? StorageLocation.fridge : entry.storage,
      );
    }

    if (arabic) return null;
    final meaningful = expanded
        .where((t) => !kStopwords.contains(t) && !RegExp(r'^\d').hasMatch(t))
        .toList();
    final displayName = ReceiptTextTools.titleCase(
        (meaningful.isEmpty ? expanded : meaningful).take(4).join(' '));
    if (displayName.trim().isEmpty) return null;

    if (nonFoodHint) {
      return ReceiptItem(
        id: _uuid.v4(),
        rawName: work,
        normalizedName: displayName,
        brand: brand,
        category: FoodCategory.other,
        quantity: baseQty,
        quantityKnown: qtyGuess.explicit || parenQty != null,
        unit: qtyGuess.explicit ? qtyGuess.unit : 'piece',
        isFood: false,
        confidence: 0.9,
        price: price,
        storageLocation: StorageLocation.pantry,
      );
    }

    final category = FoodKnowledgeBase.guessCategory(expanded);
    return ReceiptItem(
      id: _uuid.v4(),
      rawName: work,
      normalizedName: displayName,
      brand: brand,
      category: category,
      quantity: baseQty,
      quantityKnown: qtyGuess.explicit || parenQty != null,
      unit: qtyGuess.explicit ? qtyGuess.unit : _defaultUnitFor(category),
      isFood: true,
      confidence: 0.55,
      price: price,
      storageLocation: _storageFor(category),
    );
  }

  void _applyContinuation(List<ReceiptItem> items, String line) {
    if (items.isEmpty) return;
    final u = line.toUpperCase();
    // Gross / Tare lines are intermediate — the Net line has the real number.
    if ((u.contains('GROSS') || u.contains('TARE')) && !u.contains('NET')) {
      return;
    }

    final last = items.last;
    double? qty;
    String? unit;
    final count = _nAt.firstMatch(line);
    if (count != null) {
      final copies = double.parse(count[1]!);
      qty = _massUnits.contains(last.unit) ? last.quantity * copies : copies;
    } else {
      final weight = _netWeight.firstMatch(line) ?? _weight.firstMatch(line);
      if (weight != null) {
        final value = double.tryParse(weight[1]!) ?? 0;
        if (value > 0) {
          final mass = ReceiptTextTools.metricMass(value, weight[2]!.toLowerCase());
          qty = mass.quantity;
          unit = mass.unit;
        }
      }
    }

    items[items.length - 1] = last.copyWith(
      quantity: qty,
      unit: unit ?? last.unit,
      price: _priceOf(line, previous: last.price) ?? last.price,
    );
  }

  String _stripTrailingTaxCodes(String s, bool keepShortLabels) {
    // Short labels such as PB can be part of a coded grocery name.
    // Other layouts use two-letter flags at the end of arithmetic rows.
    final flag = keepShortLabels ? RegExp(r'^[A-Z]$') : RegExp(r'^[A-Z]{1,2}$');
    var parts = s.trim().split(RegExp(r'\s+'));
    while (parts.length > 1) {
      final last = parts.last.toUpperCase();
      final isCode = _taxCodes.contains(last) || flag.hasMatch(last);
      if (!isCode) break;
      parts = parts.sublist(0, parts.length - 1);
    }
    return parts.join(' ');
  }

  // ---------------------------------------------------------------------------
  // merchant + date
  // ---------------------------------------------------------------------------
  static final RegExp _currencyMark = RegExp(
    r'(?<![A-Za-z])(?:USD|CAD|AUD|NZD|EUR|GBP|MXN|SAR|AED|EGP)(?![A-Za-z])'
    r'|€|£|ر\.س\.?|د\.إ\.?|ج\.م\.?',
    caseSensitive: false,
  );

  // Prefer the checkout total to a secondary currency on a payment slip.
  // A bare dollar sign or the language of a receipt is ambiguous.
  String? _detectCurrency(String raw) {
    String? first;
    for (final line in raw.split(RegExp(r'[\r\n]'))) {
      if (!RegExp(r'[0-9٠-٩۰-۹]').hasMatch(line)) continue;
      final mark = _currencyMark.firstMatch(line)?[0]?.toUpperCase();
      if (mark == null) continue;
      final code = switch (mark) {
        '€' => 'EUR',
        '£' => 'GBP',
        'ر.س' || 'ر.س.' => 'SAR',
        'د.إ' || 'د.إ.' => 'AED',
        'ج.م' || 'ج.م.' => 'EGP',
        _ => mark,
      };
      if (_footer.hasMatch(line.trim())) return code;
      first ??= code;
    }
    return first;
  }

  static const Map<String, String> _merchants = {
    'REAL CANADIAN SUPERSTORE': 'Real Canadian Superstore',
    'REAL CANADIAN': 'Real Canadian Superstore',
    'SUPERSTORE': 'Real Canadian Superstore',
    'RCSS': 'Real Canadian Superstore',
    'SAVE-ON-FOODS': 'Save-On-Foods',
    'SAVE ON FOODS': 'Save-On-Foods',
    'WHOLE FOODS': 'Whole Foods Market',
    'TRADER JOE': "Trader Joe's",
    'NO FRILLS': 'No Frills',
    'WAL-MART': 'Walmart',
    'WAL MART': 'Walmart',
    'WALMART': 'Walmart',
    'COSTCO': 'Costco',
    'SAFEWAY': 'Safeway',
    'FRESHCO': 'FreshCo',
    'LOBLAWS': 'Loblaws',
    'SOBEYS': 'Sobeys',
    'T&T': 'T&T Supermarket',
    'H MART': 'H Mart',
    'ALDI': 'Aldi',
    'KROGER': 'Kroger',
    'TARGET': 'Target',
    'PUBLIX': 'Publix',
    'WEGMANS': 'Wegmans',
    'TRADER': "Trader Joe's",
    'IGA': 'IGA',
    'METRO': 'Metro',
  };

  static final _storeName = RegExp(
    r"^(?:[A-Z .&'-]+ (?:SUPERMARKET|MARKET|MART)|(?:SUPER)?MERCADO [A-ZÁÉÍÓÚÑ .&'-]+)$",
  );

  bool _storeTitle(String line) {
    final upper = line.toUpperCase();
    return _merchants.containsKey(upper) || _storeName.hasMatch(upper);
  }

  // Gallery OCR can place a date between product names. Only convert
  // complete date lines so labels like MAY PEAS remain intact.
  static final _namedDate = RegExp(
    r'^(?:([a-z]+)\.? (\d{1,2})|(\d{1,2}) (?:de )?([a-z]+)\.?),? (?:de )?(\d{4})$',
  );
  static const _months = [
    'jan january ene enero', 'feb february febrero', 'mar march marzo',
    'apr april abr abril', 'may mayo', 'jun june junio', 'jul july julio',
    'aug august ago agosto', 'sep sept september septiembre',
    'oct october octubre', 'nov november noviembre', 'dec december dic diciembre',
  ];

  String _normalizeDateHeader(String line) {
    final match = _namedDate.firstMatch(line.toLowerCase());
    if (match == null) return line;
    final name = match[1] ?? match[4]!;
    final month = _months.indexWhere((names) => names.split(' ').contains(name)) + 1;
    if (month == 0) return line;
    final day = (match[2] ?? match[3]!).padLeft(2, '0');
    return '${match[5]}-$month-$day';
  }

  String _detectMerchant(List<String> lines) {
    if (RegExp(r'\bREAL CANA\w*\s+SU[PD]ERSTORE\b', caseSensitive: false)
        .hasMatch(lines.take(4).join(' '))) {
      return 'Real Canadian Superstore';
    }
    final keys = _merchants.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    for (final line in lines.take(12)) {
      final u = line.toUpperCase();
      for (final k in keys) {
        if (RegExp(r'(^|\b)' + RegExp.escape(k) + r'(\b|$)').hasMatch(u)) {
          return _merchants[k]!;
        }
      }
    }
    for (final line in lines.take(6)) {
      if (_storeTitle(line)) return ReceiptTextTools.titleCase(line);
    }
    for (final line in lines.take(6)) {
      if (line.length > 3 &&
          RegExp(r'^[A-Za-z][A-Za-z .&\-]+$').hasMatch(line) &&
          !ReceiptTextTools.isChromeLine(line.toUpperCase()) &&
          !_isDepartmentHeader(line)) {
        return ReceiptTextTools.titleCase(line);
      }
    }
    return 'Grocery store';
  }

  DateTime? _detectDate(List<String> lines) {
    final now = DateTime.now();
    final candidates = <DateTime>[];
    final re = RegExp(r'(\d{2,4})[-/.](\d{1,2})[-/.](\d{2,4})');
    for (final line in lines) {
      for (final m in re.allMatches(line)) {
        final a = int.tryParse(m.group(1)!) ?? 0;
        final b = int.tryParse(m.group(2)!) ?? 0;
        final c = int.tryParse(m.group(3)!) ?? 0;
        for (final d in _interpretations(a, b, c)) {
          if (d != null &&
              d.isBefore(now.add(const Duration(days: 2))) &&
              d.isAfter(now.subtract(const Duration(days: 730)))) {
            candidates.add(d);
          }
        }
      }
    }
    if (candidates.isEmpty) return null;
    candidates.sort((x, y) =>
        (now.difference(x)).abs().compareTo((now.difference(y)).abs()));
    return candidates.first;
  }

  List<DateTime?> _interpretations(int a, int b, int c) {
    DateTime? make(int y, int mo, int d) {
      if (y < 100) y += 2000;
      if (mo < 1 || mo > 12 || d < 1 || d > 31) return null;
      try {
        final dt = DateTime(y, mo, d);
        return (dt.month == mo && dt.day == d) ? dt : null;
      } catch (_) {
        return null;
      }
    }

    return [
      make(a, b, c), // YYYY/MM/DD or YY/MM/DD
      make(c, b, a), // DD/MM/YYYY
      make(c, a, b), // MM/DD/YYYY
    ];
  }

  // ---------------------------------------------------------------------------
  // small shared bits
  // ---------------------------------------------------------------------------
  static const _massUnits = {'g', 'kg', 'mL', 'L'};

  double? _priceOf(String line, {double? previous}) {
    // A printed total includes any store discounts. Only calculate a
    // missing total when both a quantity and its rate are available.
    final rate = _rate.firstMatch(line);
    final prices = _price.allMatches(line.replaceAll(_rate, ' '));
    if (prices.isNotEmpty) {
      return double.tryParse(prices.last[0]!.replaceAll(',', '.'));
    }
    if (rate == null) return null;

    final each = double.parse(rate[1]!.replaceAll(',', '.'));
    // Some stores print the discounted total beside the item, then the
    // calculation below it. A repeated unit price is not a separate total.
    if (previous != null && previous != each) return previous;
    final basis = rate[2]?.toLowerCase();
    final count = _nAt.firstMatch(line);
    double units;
    if (count != null && (basis == null || basis == 'ea')) {
      units = double.parse(count[1]!);
    } else {
      final before = line.substring(0, rate.start);
      final weight = _netWeight.firstMatch(before) ?? _weight.firstMatch(before);
      if (weight == null || basis == 'ea') return null;
      units = double.parse(weight[1]!);
      final printed = weight[2]!.toLowerCase();
      if (basis != null && printed != basis) {
        units *= ReceiptTextTools.gramsPerUnit(printed) /
            ReceiptTextTools.gramsPerUnit(basis);
      }
    }
    final cents = (each * 100).round();
    return (units * cents).round() / 100;
  }

  String _defaultUnitFor(FoodCategory c) => switch (c) {
        FoodCategory.meat => 'package',
        FoodCategory.dairy => 'piece',
        FoodCategory.produce => 'piece',
        FoodCategory.grains => 'package',
        FoodCategory.bakery => 'loaf',
        FoodCategory.frozen => 'bag',
        _ => 'piece',
      };

  StorageLocation _storageFor(FoodCategory c) => switch (c) {
        FoodCategory.meat || FoodCategory.dairy => StorageLocation.fridge,
        FoodCategory.produce => StorageLocation.fridge,
        FoodCategory.frozen => StorageLocation.freezer,
        FoodCategory.bakery => StorageLocation.counter,
        _ => StorageLocation.pantry,
      };
}
