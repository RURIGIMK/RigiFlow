import '../models/transaction_model.dart';

/// A balance reported inside an SMS ("New M-PESA balance is Ksh…").
class BalanceUpdate {
  final String accountKey;
  final TransactionSource source;
  final double balance;
  final DateTime at;
  const BalanceUpdate({
    required this.accountKey,
    required this.source,
    required this.balance,
    required this.at,
  });
}

enum FulizaEventKind { drawn, repaid }

/// A Fuliza overdraft draw or repayment, used by the loans tracker.
class FulizaEvent {
  final FulizaEventKind kind;
  final double amount;
  final double? accessFee;

  /// Total outstanding after this event, when the SMS states it.
  final double? outstanding;
  final DateTime? dueDate;
  final DateTime at;
  const FulizaEvent({
    required this.kind,
    required this.amount,
    required this.at,
    this.accessFee,
    this.outstanding,
    this.dueDate,
  });
}

/// A share movement reported by a CDSC alert.
class CdscMovement {
  final String security;

  /// Positive when shares were credited, negative when debited.
  final double quantity;
  final String raw;
  final DateTime at;
  const CdscMovement({
    required this.security,
    required this.quantity,
    required this.raw,
    required this.at,
  });

  String get syncId => 'cdsc_${at.millisecondsSinceEpoch}_${security}_$quantity';
}

/// Everything one SMS can tell us. Most messages yield a transaction and
/// a balance; Fuliza and CDSC alerts carry their own extras.
class ParseResult {
  final TransactionModel? transaction;
  final BalanceUpdate? balance;
  final FulizaEvent? fuliza;
  final CdscMovement? cdsc;

  const ParseResult({this.transaction, this.balance, this.fuliza, this.cdsc});

  static const empty = ParseResult();

  bool get isEmpty => transaction == null && balance == null && fuliza == null && cdsc == null;
}
