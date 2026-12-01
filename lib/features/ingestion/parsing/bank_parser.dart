import '../../transactions/categorization/category_rules.dart';
import '../models/transaction_model.dart';
import 'parse_result.dart';
import 'parser_patterns.dart';

/// One tolerant parser for Kenyan bank alerts (Equity, KCB, Co-op, NCBA,
/// Stanbic, Absa, I&M, DTB, Family, StanChart and unknown senders that
/// look like banks).
///
/// Banks word their alerts differently and change them often, so rather
/// than one brittle regex per bank this reads the parts every alert has:
/// a direction verb, an amount, usually a balance, often a counterparty
/// and a reference. The earliest direction verb wins, so "debited … and
/// credited to X" is a debit.
class BankParser {
  static const _a = ParserPatterns.amount;
  static const _c = ParserPatterns.currency;

  static final _amount = RegExp('$_c$_a', caseSensitive: false);
  static final _balance = RegExp(
    '(?:avail(?:able)?\\.?\\s*bal(?:ance)?|actual\\s*bal(?:ance)?|a/c\\s*bal(?:ance)?|\\bbal(?:ance)?)'
    '\\s*(?:is|:|-|of)?\\s*$_c$_a',
    caseSensitive: false,
  );
  static final _inVerb = RegExp(
      r'\b(credited|received|deposited|deposit of|incoming|has been paid into|reversal)\b',
      caseSensitive: false);
  static final _outVerb = RegExp(
      r'\b(debited|withdrawn|withdrawal|paid|sent|purchase|spent|transferred|payment of|charged)\b',
      caseSensitive: false);
  static final _noise = RegExp(
      r'\b(OTP|one[- ]time|verification code|PIN|loan limit|qualify|offer|promo|win)\b',
      caseSensitive: false);
  static final _counterparty = RegExp(
      r"\b(?:to|from|at|by)\s+([A-Za-z0-9][A-Za-z0-9 &.'/-]{2,40}?)(?=\s+(?:on|ref|via|at|for|Bal|Avail|is|was|has|in)\b|[.,;]|$)",
      caseSensitive: false);
  static final _reference = RegExp(
      r'\b(?:ref(?:erence)?(?:\s*no)?|txn(?:\s*id)?|trans(?:action)?\s*(?:id|ref)|receipt)[:.\s#-]*([A-Z0-9]{6,})',
      caseSensitive: false);
  static final _maskedAccount = RegExp(r'\b(?:a/?c|account)\s*(?:no\.?\s*)?[:#]?\s*([*Xx\d]{4,})', caseSensitive: false);

  static ParseResult parse(TransactionSource source, String body, DateTime receivedAt) {
    if (_noise.hasMatch(body) && !RegExp('debited|credited', caseSensitive: false).hasMatch(body)) {
      return ParseResult.empty;
    }

    final balanceMatch = _balance.firstMatch(body);
    final balance = balanceMatch == null
        ? null
        : BalanceUpdate(
            accountKey: source.accountKey,
            source: source,
            balance: ParserPatterns.parseAmount(balanceMatch.group(1)!),
            at: receivedAt,
          );

    final inMatch = _inVerb.firstMatch(body);
    final outMatch = _outVerb.firstMatch(body);
    TransactionDirection? direction;
    if (inMatch != null && outMatch != null) {
      direction = inMatch.start < outMatch.start ? TransactionDirection.moneyIn : TransactionDirection.moneyOut;
    } else if (inMatch != null) {
      direction = TransactionDirection.moneyIn;
    } else if (outMatch != null) {
      direction = TransactionDirection.moneyOut;
    }
    if (direction == null) return ParseResult(balance: balance);

    // First amount that is not the balance figure.
    RegExpMatch? amountMatch;
    for (final m in _amount.allMatches(body)) {
      final insideBalance = balanceMatch != null && m.start >= balanceMatch.start && m.end <= balanceMatch.end;
      if (!insideBalance) {
        amountMatch = m;
        break;
      }
    }
    if (amountMatch == null) return ParseResult(balance: balance);
    final amount = ParserPatterns.parseAmount(amountMatch.group(1)!);
    if (amount <= 0) return ParseResult(balance: balance);

    final verbEnd = (direction == TransactionDirection.moneyIn ? inMatch : outMatch)!.start;
    String? counterparty;
    for (final m in _counterparty.allMatches(body)) {
      if (m.start < verbEnd) continue;
      final candidate = m.group(1)!.trim();
      if (RegExp(r'^(your|you|the|a/?c|account)\b', caseSensitive: false).hasMatch(candidate)) continue;
      if (RegExp(r'^[\d*Xx/ -]+$').hasMatch(candidate)) continue;
      counterparty = ParserPatterns.cleanCounterparty(candidate);
      break;
    }

    final reference = _reference.firstMatch(body)?.group(1) ?? _maskedAccount.firstMatch(body)?.group(1);
    final code = _reference.firstMatch(body)?.group(1);

    return ParseResult(
      balance: balance,
      transaction: TransactionModel(
        rawSms: body,
        amount: amount,
        direction: direction,
        source: source,
        counterparty: counterparty,
        transactionCode: code == null ? null : '${source.name.toUpperCase()}-$code',
        category: CategoryRules.categorize(counterparty),
        timestamp: receivedAt,
        balanceAfter: balance?.balance,
        reference: reference,
      ),
    );
  }
}
