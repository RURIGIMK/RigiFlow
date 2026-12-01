import '../models/transaction_model.dart';
import 'bank_parser.dart';
import 'cdsc_parser.dart';
import 'mpesa_parser.dart';
import 'parse_result.dart';
import 'parser_patterns.dart';

/// Routes an SMS to the parser for its sender. Runs on the main isolate
/// and in the background SMS isolate, so it stays pure Dart.
class SmsParser {
  /// Everything the message tells us: transaction, balance, Fuliza, CDSC.
  static ParseResult parseAll({
    required String sender,
    required String body,
    required DateTime receivedAt,
  }) {
    try {
      final normalized = ParserPatterns.normalizeSender(sender);
      if (normalized.contains('MPESA')) {
        return MpesaParser.parse(body, receivedAt);
      }
      if (normalized.contains('CDSC')) {
        final movement = CdscParser.parse(body, receivedAt);
        return movement == null ? ParseResult.empty : ParseResult(cdsc: movement);
      }
      final bank = ParserPatterns.bankSourceFromSender(sender);
      if (bank != null) {
        return BankParser.parse(bank, body, receivedAt);
      }
    } catch (_) {
      return ParseResult.empty;
    }
    return ParseResult.empty;
  }

  /// Just the transaction, for callers that only need that.
  static TransactionModel? parse({
    required String sender,
    required String body,
    required DateTime receivedAt,
  }) =>
      parseAll(sender: sender, body: body, receivedAt: receivedAt).transaction;
}
