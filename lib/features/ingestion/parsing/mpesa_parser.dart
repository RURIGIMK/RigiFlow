import '../../transactions/categorization/category_rules.dart';
import '../../transactions/models/category.dart';
import '../models/transaction_model.dart';
import 'parse_result.dart';
import 'parser_patterns.dart';

/// Parses Safaricom M-PESA confirmation messages.
///
/// Covers both the older wording ("withdrawn from", "paid to … for
/// account") and the current one ("Withdraw Ksh… from", "sent to … for
/// account"), plus Fuliza draws and repayments, cash deposits, airtime,
/// M-Shwari moves, transaction cost and the closing balance.
class MpesaParser {
  static const _a = ParserPatterns.amount;
  static const _c = ParserPatterns.currency;

  static final _code = RegExp(r'\b([A-Z0-9]{10})\s+[Cc]onfirmed');
  static final _balance = RegExp('M-PESA balance is $_c$_a', caseSensitive: false);
  static final _fee = RegExp('Transaction cost,?\\s*$_c$_a', caseSensitive: false);

  static final _fulizaDraw = RegExp(
      'Fuliza M-PESA amount is $_c$_a', caseSensitive: false);
  static final _fulizaAccessFee = RegExp('Access Fee charged $_c$_a', caseSensitive: false);
  static final _fulizaOutstanding = RegExp(
      'outstanding amount is $_c$_a', caseSensitive: false);
  static final _fulizaDue = RegExp(r'due on (\d{1,2})/(\d{1,2})/(\d{2,4})', caseSensitive: false);
  static final _fulizaRepay = RegExp(
      '$_c$_a from your M-PESA has been used to (fully|partially) pay your outstanding Fuliza',
      caseSensitive: false);
  static final _fulizaRemaining = RegExp(
      r'(?:Your )?(?:outstanding|remaining) (?:Fuliza M-PESA )?(?:amount |balance )?is '
      '$_c$_a',
      caseSensitive: false);

  static final _received = RegExp(
      'You have received $_c$_a from (.+?) on \\d', caseSensitive: false);
  static final _fromSavings = RegExp(
      'You have transferred $_c$_a from your (.+?) account', caseSensitive: false);
  static final _toSavings = RegExp(
      '$_c$_a transferred to (.+?) account', caseSensitive: false);
  static final _paybill = RegExp(
      '$_c$_a (?:sent|paid) to (.+?) for account (.+?) on \\d', caseSensitive: false);
  static final _sent = RegExp('$_c$_a sent to (.+?) on \\d', caseSensitive: false);
  static final _till = RegExp('$_c$_a paid to (.+?)\\.?\\s+on \\d', caseSensitive: false);
  static final _withdrawNew = RegExp(
      'Withdraw $_c$_a from (.+?)\\s+New M-PESA', caseSensitive: false);
  static final _withdrawOld = RegExp(
      '$_c$_a withdrawn from (.+?) on \\d', caseSensitive: false);
  static final _airtime = RegExp('You bought $_c$_a of airtime', caseSensitive: false);
  static final _deposit = RegExp(
      'Give $_c$_a cash to (.+?)\\s+New M-PESA', caseSensitive: false);

  static ParseResult parse(String body, DateTime receivedAt) {
    final code = _code.firstMatch(body)?.group(1);
    final balanceMatch = _balance.firstMatch(body);
    final balance = balanceMatch == null
        ? null
        : BalanceUpdate(
            accountKey: TransactionSource.mpesa.accountKey,
            source: TransactionSource.mpesa,
            balance: ParserPatterns.parseAmount(balanceMatch.group(1)!),
            at: receivedAt,
          );
    final feeMatch = _fee.firstMatch(body);
    final fee = feeMatch == null ? null : ParserPatterns.parseAmount(feeMatch.group(1)!);

    TransactionModel tx({
      required String amount,
      required TransactionDirection direction,
      String? counterparty,
      String? category,
      String? reference,
    }) {
      final cleaned = counterparty == null ? null : ParserPatterns.cleanCounterparty(counterparty);
      return TransactionModel(
        rawSms: body,
        amount: ParserPatterns.parseAmount(amount),
        direction: direction,
        source: TransactionSource.mpesa,
        counterparty: cleaned,
        transactionCode: code,
        category: category ?? CategoryRules.categorize(cleaned),
        timestamp: receivedAt,
        fee: fee,
        balanceAfter: balance?.balance,
        reference: reference ?? (counterparty == null ? null : ParserPatterns.extractPhone(counterparty)),
      );
    }

    // Fuliza draw: the purchase it funded arrives as its own SMS, so the
    // draw itself is tracked as debt, not as a transaction.
    final draw = _fulizaDraw.firstMatch(body);
    if (draw != null) {
      final fee = _fulizaAccessFee.firstMatch(body);
      final outstanding = _fulizaOutstanding.firstMatch(body);
      return ParseResult(
        balance: balance,
        fuliza: FulizaEvent(
          kind: FulizaEventKind.drawn,
          amount: ParserPatterns.parseAmount(draw.group(1)!),
          accessFee: fee == null ? null : ParserPatterns.parseAmount(fee.group(1)!),
          outstanding: outstanding == null ? null : ParserPatterns.parseAmount(outstanding.group(1)!),
          dueDate: _parseDueDate(body),
          at: receivedAt,
        ),
      );
    }

    final repay = _fulizaRepay.firstMatch(body);
    if (repay != null) {
      final fully = repay.group(2)!.toLowerCase() == 'fully';
      final remaining = _fulizaRemaining.firstMatch(body);
      final amount = repay.group(1)!;
      return ParseResult(
        balance: balance,
        fuliza: FulizaEvent(
          kind: FulizaEventKind.repaid,
          amount: ParserPatterns.parseAmount(amount),
          outstanding: fully ? 0 : (remaining == null ? null : ParserPatterns.parseAmount(remaining.group(1)!)),
          at: receivedAt,
        ),
        // Repaying an overdraft moves money; the spending it funded was
        // already counted when it happened.
        transaction: tx(
          amount: amount,
          direction: TransactionDirection.moneyOut,
          counterparty: 'Fuliza M-PESA',
          category: Categories.transfers,
        ),
      );
    }

    RegExpMatch? m;

    if ((m = _received.firstMatch(body)) != null) {
      return ParseResult(
        balance: balance,
        transaction: tx(amount: m!.group(1)!, direction: TransactionDirection.moneyIn, counterparty: m.group(2)),
      );
    }
    if ((m = _fromSavings.firstMatch(body)) != null) {
      return ParseResult(
        balance: balance,
        transaction: tx(
          amount: m!.group(1)!,
          direction: TransactionDirection.moneyIn,
          counterparty: m.group(2),
          category: Categories.savings,
        ),
      );
    }
    if ((m = _toSavings.firstMatch(body)) != null) {
      return ParseResult(
        balance: balance,
        transaction: tx(
          amount: m!.group(1)!,
          direction: TransactionDirection.moneyOut,
          counterparty: m.group(2),
          category: Categories.savings,
        ),
      );
    }
    if ((m = _paybill.firstMatch(body)) != null) {
      return ParseResult(
        balance: balance,
        transaction: tx(
          amount: m!.group(1)!,
          direction: TransactionDirection.moneyOut,
          counterparty: m.group(2),
          reference: m.group(3)!.trim(),
        ),
      );
    }
    if ((m = _sent.firstMatch(body)) != null) {
      return ParseResult(
        balance: balance,
        transaction: tx(amount: m!.group(1)!, direction: TransactionDirection.moneyOut, counterparty: m.group(2)),
      );
    }
    if ((m = _withdrawNew.firstMatch(body) ?? _withdrawOld.firstMatch(body)) != null) {
      final agent = m!.group(2)!.replaceFirst(RegExp(r'^\d+\s*-\s*'), '');
      return ParseResult(
        balance: balance,
        transaction: tx(
          amount: m.group(1)!,
          direction: TransactionDirection.moneyOut,
          counterparty: 'Cash withdrawal · $agent',
          category: Categories.transfers,
        ),
      );
    }
    if ((m = _deposit.firstMatch(body)) != null) {
      return ParseResult(
        balance: balance,
        transaction: tx(
          amount: m!.group(1)!,
          direction: TransactionDirection.moneyIn,
          counterparty: 'Cash deposit · ${m.group(2)!.trim()}',
          category: Categories.transfers,
        ),
      );
    }
    if ((m = _airtime.firstMatch(body)) != null) {
      return ParseResult(
        balance: balance,
        transaction: tx(
          amount: m!.group(1)!,
          direction: TransactionDirection.moneyOut,
          counterparty: 'Airtime',
          category: 'Airtime & Data',
        ),
      );
    }
    if ((m = _till.firstMatch(body)) != null) {
      return ParseResult(
        balance: balance,
        transaction: tx(amount: m!.group(1)!, direction: TransactionDirection.moneyOut, counterparty: m.group(2)),
      );
    }

    return ParseResult(balance: balance);
  }

  static DateTime? _parseDueDate(String body) {
    final m = _fulizaDue.firstMatch(body);
    if (m == null) return null;
    final day = int.parse(m.group(1)!);
    final month = int.parse(m.group(2)!);
    var year = int.parse(m.group(3)!);
    if (year < 100) year += 2000;
    if (month < 1 || month > 12 || day < 1 || day > 31) return null;
    return DateTime(year, month, day);
  }
}
