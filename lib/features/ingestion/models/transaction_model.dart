enum TransactionDirection { moneyIn, moneyOut }

/// Where a transaction was reported from. New values are appended so the
/// names already stored locally and in Firestore keep resolving.
enum TransactionSource {
  mpesa,
  equity,
  kcb,
  unknown,
  coop,
  ncba,
  stanbic,
  absa,
  imbank,
  dtb,
  family,
  stanchart,
  bank,
  manual,
}

extension TransactionSourceLabel on TransactionSource {
  String get label {
    switch (this) {
      case TransactionSource.mpesa:
        return 'M-PESA';
      case TransactionSource.equity:
        return 'Equity';
      case TransactionSource.kcb:
        return 'KCB';
      case TransactionSource.coop:
        return 'Co-op Bank';
      case TransactionSource.ncba:
        return 'NCBA';
      case TransactionSource.stanbic:
        return 'Stanbic';
      case TransactionSource.absa:
        return 'Absa';
      case TransactionSource.imbank:
        return 'I&M';
      case TransactionSource.dtb:
        return 'DTB';
      case TransactionSource.family:
        return 'Family Bank';
      case TransactionSource.stanchart:
        return 'Standard Chartered';
      case TransactionSource.bank:
        return 'Bank';
      case TransactionSource.manual:
        return 'Manual';
      case TransactionSource.unknown:
        return 'Other';
    }
  }

  /// The account this source's balance updates land on.
  String get accountKey => name;

  bool get isBank =>
      this != TransactionSource.mpesa &&
      this != TransactionSource.unknown &&
      this != TransactionSource.manual;
}

/// How a transaction reached this device.
enum TransactionOrigin { sms, statement, sync, manual }

class TransactionModel {
  final int? id;
  final String rawSms;
  final double amount;
  final TransactionDirection direction;
  final TransactionSource source;
  final String? counterparty;
  final String? transactionCode;
  final String category;
  final DateTime timestamp;
  final DateTime createdAt;

  /// Transaction cost charged on top of [amount] (M-PESA "Transaction cost").
  final double? fee;

  /// Account balance reported right after this transaction, when known.
  final double? balanceAfter;

  /// Paybill account number or bank reference.
  final String? reference;
  final TransactionOrigin origin;
  final String? _syncId;

  TransactionModel({
    this.id,
    required this.rawSms,
    required this.amount,
    required this.direction,
    required this.source,
    this.counterparty,
    this.transactionCode,
    this.category = 'Uncategorized',
    required this.timestamp,
    DateTime? createdAt,
    this.fee,
    this.balanceAfter,
    this.reference,
    this.origin = TransactionOrigin.sms,
    String? syncId,
  })  : createdAt = createdAt ?? DateTime.now(),
        _syncId = syncId;

  /// Stable identity shared by the local DB and Firestore. Prefers the
  /// provider's receipt code; otherwise source + time + amount, which is
  /// the same fallback the first Firestore sync used.
  String get syncId =>
      _syncId ??
      transactionCode ??
      '${source.name}_${timestamp.millisecondsSinceEpoch}_${amount.toStringAsFixed(2)}';

  bool get isIncome => direction == TransactionDirection.moneyIn;

  double get signedAmount => isIncome ? amount : -amount;

  TransactionModel copyWith({
    int? id,
    String? rawSms,
    double? amount,
    TransactionDirection? direction,
    TransactionSource? source,
    String? counterparty,
    String? transactionCode,
    String? category,
    DateTime? timestamp,
    DateTime? createdAt,
    double? fee,
    double? balanceAfter,
    String? reference,
    TransactionOrigin? origin,
    String? syncId,
  }) {
    return TransactionModel(
      id: id ?? this.id,
      rawSms: rawSms ?? this.rawSms,
      amount: amount ?? this.amount,
      direction: direction ?? this.direction,
      source: source ?? this.source,
      counterparty: counterparty ?? this.counterparty,
      transactionCode: transactionCode ?? this.transactionCode,
      category: category ?? this.category,
      timestamp: timestamp ?? this.timestamp,
      createdAt: createdAt ?? this.createdAt,
      fee: fee ?? this.fee,
      balanceAfter: balanceAfter ?? this.balanceAfter,
      reference: reference ?? this.reference,
      origin: origin ?? this.origin,
      syncId: syncId ?? _syncId,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'raw_sms': rawSms,
      'amount': amount,
      'direction': direction.name,
      'source': source.name,
      'counterparty': counterparty,
      'transaction_code': transactionCode,
      'category': category,
      'timestamp': timestamp.millisecondsSinceEpoch,
      'created_at': createdAt.millisecondsSinceEpoch,
      'sync_id': syncId,
      'fee': fee,
      'balance_after': balanceAfter,
      'reference': reference,
      'account_key': source.accountKey,
      'origin': origin.name,
    };
  }

  /// The cloud copy never carries the raw SMS text or local row id.
  Map<String, dynamic> toCloudMap() => toMap()
    ..remove('id')
    ..remove('raw_sms');

  factory TransactionModel.fromMap(Map<String, dynamic> map) {
    try {
      return TransactionModel(
        id: map['id'] as int?,
        rawSms: map['raw_sms'] as String? ?? '',
        amount: (map['amount'] as num?)?.toDouble() ?? 0.0,
        direction: TransactionDirection.values.firstWhere(
          (e) => e.name == map['direction'],
          orElse: () => TransactionDirection.moneyOut,
        ),
        source: TransactionSource.values.firstWhere(
          (e) => e.name == map['source'],
          orElse: () => TransactionSource.unknown,
        ),
        counterparty: map['counterparty'] as String?,
        transactionCode: map['transaction_code'] as String?,
        category: map['category'] as String? ?? 'Uncategorized',
        timestamp: DateTime.fromMillisecondsSinceEpoch((map['timestamp'] as num?)?.toInt() ?? 0),
        createdAt: DateTime.fromMillisecondsSinceEpoch((map['created_at'] as num?)?.toInt() ?? 0),
        fee: (map['fee'] as num?)?.toDouble(),
        balanceAfter: (map['balance_after'] as num?)?.toDouble(),
        reference: map['reference'] as String?,
        origin: TransactionOrigin.values.firstWhere(
          (e) => e.name == map['origin'],
          orElse: () => TransactionOrigin.sms,
        ),
        syncId: map['sync_id'] as String?,
      );
    } catch (e) {
      return TransactionModel(
        rawSms: 'Data error',
        amount: 0.0,
        direction: TransactionDirection.moneyOut,
        source: TransactionSource.unknown,
        timestamp: DateTime.now(),
      );
    }
  }
}
