/// Standalone charges and offers can repeat an actual product name. Keep
/// them editable even if the food dictionary recognizes that name.
abstract final class ReceiptReview {
  static final _offer = RegExp(
    r'^(?:\d+\s*@\s*)?\d+\s*FOR\s*\$?\d+[.,]\d{2}'
    r'(?:\s+\$?\d+[.,]\d{2})?(?:\s*[A-Z]{1,2})?\s*[*X]?$'
    r'|^\$?\d+[.,]\d{2}\s+LESS\s+\d+\s*(?:PERCENT|%)$'
    r'|\b(?:DEAL REACHED|PROMOTION SAVING)\b'
    r'|^(?:REDUCED PRICE|SAVINGS?|MARKDOWN|SALE DISCOUNT)\s*:?\s*[-$]?\d+[.,]\d{2}$'
    r'|^REG(?:ULAR)?\s*PRICE\s*:?\s*\$?\d'
    r'|^REG:\s*\$?\d+[.,]\d{2}.*\d+[.,]\d{2}',
  );

  // A return or a discount can include a real product name. An earlier
  // negative discount followed by the paid amount is still a purchase.
  static final _credit = RegExp(
    r'(?:^|\s|:)(?:-\s*\$?|\$-)\d+[.,]\d{2}(?:\s*[A-Z]{1,2})?\s*\*?$',
  );
  static final _identifier = RegExp(
    r'^(?:(?:ITEM |PRODUCT )?CODE|SKU|BAR\s*CODE|UPC|EAN)\s*[:#]?\s*'
    r'[A-Z\d-]{0,8}\d{4,20}[A-Z\d-]{0,4}$',
  );

  static final _service = RegExp(
    r'^(?:\d+\s+)?(?:QTY|QUANTITY|ITEM)\s+DESCRIPTION\b'
    r'|^(?:\d+\s+ITEMS?\W+)?(?:AMOUNT PAID|CASH PAID|PAID|CHANGE DUE)\s*:?\s*\$?\d'
    r'|^\+?(?:NET SALES|BOTTLE SALES|SOLD ITEMS|TARE (?:CODE|WEIGHT)|(?:DP )?CRV)\b'
    r'|\b(?:BAG (?:FEE|CHARGE|REFUND)|PAPER BAG|BAG PAPER|'
    r'(?:REUSABLE|CARRIER|SHOPPING|VEST|PLASTIC) BAG)\b'
    r'|\bP/?BAG\s*\([SML]\)',
  );

  static final _household = RegExp(
    r'\b(?:UNLEADED|DIESEL|GASOLINE|FUEL SURCHARGE|LAUNDRY|'
    r'LIP BALM|HAND WASH|DISH WASH|MOSQUITO COIL|NAPPIES|COTTON WOOL)\b',
  );

  static bool needsReview(String line) {
    final text = line.toUpperCase();
    return _credit.hasMatch(text) ||
        _identifier.hasMatch(text) ||
        _offer.hasMatch(text) ||
        _service.hasMatch(text) ||
        _household.hasMatch(text);
  }
}
