import '../models/transaction_model.dart';

/// Shared regex building blocks and sender routing for every parser.
class ParserPatterns {
  /// Sender IDs worth parsing during an inbox import. Everything else is
  /// skipped before any regex runs, which keeps a 20k-message scan fast.
  static const List<String> knownSenders = [
    'MPESA',
    'M-PESA',
    'EQUITY',
    'KCB',
    'COOP',
    'CO-OP',
    'COOPBANK',
    'ABSA',
    'NCBA',
    'DTB',
    'FAMILY BANK',
    'FAMILYBANK',
    'STANBIC',
    'I&M',
    'IANDM',
    'IMBANK',
    'STANCHART',
    'STANDARD CHARTERED',
    'SCBANK',
    'GTBANK',
    'CDSC',
    'BANK',
  ];

  /// Amount with optional thousands separators and optional decimals.
  static const String amount = r'([\d,]+(?:\.\d{1,2})?)';

  /// "Ksh", "KSh", "KES", "Kshs." followed by an optional space.
  static const String currency = r'(?:K[Ss][Hh][Ss]?\.?|KES)\s?';

  static double parseAmount(String raw) =>
      double.tryParse(raw.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0.0;

  static String normalizeSender(String sender) =>
      sender.toUpperCase().replaceAll(RegExp(r'[\s\-_]'), '');

  static bool isKnownSender(String sender) {
    final normalized = normalizeSender(sender);
    for (final k in knownSenders) {
      if (normalized.contains(normalizeSender(k))) return true;
    }
    return false;
  }

  /// Maps a bank sender ID to its source, or null if it isn't a bank.
  static TransactionSource? bankSourceFromSender(String sender) {
    final s = normalizeSender(sender);
    if (s.contains('EQUITY')) return TransactionSource.equity;
    if (s.contains('KCB')) return TransactionSource.kcb;
    if (s.contains('COOP')) return TransactionSource.coop;
    if (s.contains('NCBA')) return TransactionSource.ncba;
    if (s.contains('STANBIC')) return TransactionSource.stanbic;
    if (s.contains('ABSA')) return TransactionSource.absa;
    if (s.contains('I&M') || s.contains('IANDM') || s.contains('IMBANK')) {
      return TransactionSource.imbank;
    }
    if (s.contains('DTB')) return TransactionSource.dtb;
    if (s.contains('FAMILY')) return TransactionSource.family;
    if (s.contains('STANCHART') || s.contains('STANDARDCHARTERED') || s.contains('SCBANK')) {
      return TransactionSource.stanchart;
    }
    if (s.contains('BANK') || s.contains('GTBANK')) return TransactionSource.bank;
    return null;
  }

  /// Trims trailing punctuation and a trailing phone number from a name:
  /// "JOHN DOE 0712345678." → "JOHN DOE".
  static String cleanCounterparty(String raw) {
    var s = raw.trim();
    s = s.replaceAll(RegExp(r'[.\s]+$'), '');
    s = s.replaceAll(RegExp(r'\s+(?:\+?254|0)[17]\d{8}$'), '');
    s = s.replaceAll(RegExp(r'\s+(?:\+?254|0)[17]\d{2}\*{3}\d{3}$'), '');
    return s.trim();
  }

  /// Phone number embedded in a counterparty, if any.
  static String? extractPhone(String raw) {
    final m = RegExp(r'((?:\+?254|0)[17]\d{8})').firstMatch(raw);
    return m?.group(1);
  }
}
