import 'parse_result.dart';

/// Reads share movements out of CDSC (Central Depository) SMS alerts.
///
/// CDSC has no public API for individual investors, so these alerts are
/// the closest thing to a live feed of your CDS account. The wording
/// below is matched loosely because published samples are scarce: any
/// alert that says some number of shares/units of a security were
/// credited or debited is picked up.
class CdscParser {
  static final _creditedDebited = RegExp(
    r'\b(credited|debited|deposited|transferred|bought|sold|allotted|received)\b',
    caseSensitive: false,
  );

  /// "1,000 SCOM shares", "1000 shares of SAFARICOM PLC", "500 units of KCB".
  static final _qtyThenSecurity = RegExp(
    r'([\d,]+(?:\.\d+)?)\s+(?:([A-Z][A-Z0-9&.-]{1,12})\s+)?(?:shares|units|securities)(?:\s+(?:of|in)\s+([A-Z][A-Za-z0-9&.\- ]{1,40}?))?(?=[.,;]|\s+(?:on|to|from|in|into|at|has|have|were|was)\b|$)',
    caseSensitive: false,
  );

  static CdscMovement? parse(String body, DateTime receivedAt) {
    final verb = _creditedDebited.firstMatch(body);
    final qty = _qtyThenSecurity.firstMatch(body);
    if (verb == null || qty == null) return null;

    final quantity = double.tryParse(qty.group(1)!.replaceAll(',', ''));
    final security = (qty.group(2) ?? qty.group(3))?.trim();
    if (quantity == null || quantity <= 0 || security == null || security.isEmpty) return null;

    final v = verb.group(1)!.toLowerCase();
    final isOut = v == 'debited' || v == 'sold' || (v == 'transferred' && RegExp(r'\bfrom your\b', caseSensitive: false).hasMatch(body));

    return CdscMovement(
      security: security.toUpperCase(),
      quantity: isOut ? -quantity : quantity,
      raw: body,
      at: receivedAt,
    );
  }
}
