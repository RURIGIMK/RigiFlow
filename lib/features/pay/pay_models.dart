/// How a payee is paid on M-PESA.
enum PayeeKind { paybill, till, pochi, phone }

extension PayeeKindLabel on PayeeKind {
  String get label {
    switch (this) {
      case PayeeKind.paybill:
        return 'Paybill';
      case PayeeKind.till:
        return 'Buy Goods (Till)';
      case PayeeKind.pochi:
        return 'Pochi la Biashara';
      case PayeeKind.phone:
        return 'Send Money';
    }
  }

  String get numberLabel {
    switch (this) {
      case PayeeKind.paybill:
        return 'Business number';
      case PayeeKind.till:
        return 'Till number';
      case PayeeKind.pochi:
      case PayeeKind.phone:
        return 'Phone number';
    }
  }

  /// The steps to follow in the M-PESA app or *334#.
  List<String> steps(String number, String? account, String amount) {
    switch (this) {
      case PayeeKind.paybill:
        return ['Lipa na M-PESA → Pay Bill', 'Business no. $number', 'Account no. ${account ?? '-'}', 'Amount $amount'];
      case PayeeKind.till:
        return ['Lipa na M-PESA → Buy Goods', 'Till no. $number', 'Amount $amount'];
      case PayeeKind.pochi:
        return ['Lipa na M-PESA → Pochi la Biashara', 'Phone no. $number', 'Amount $amount'];
      case PayeeKind.phone:
        return ['Send Money', 'Phone no. $number', 'Amount $amount'];
    }
  }
}

class Payee {
  final int? id;
  final String name;
  final PayeeKind kind;
  final String number;
  final String? accountRef;
  final String? category;
  final double? defaultAmount;

  /// Text expected in the confirmation SMS's counterparty, used to match
  /// the payment back. Defaults to the name.
  final String? matchHint;
  final bool favorite;
  final DateTime createdAt;

  const Payee({
    this.id,
    required this.name,
    required this.kind,
    required this.number,
    this.accountRef,
    this.category,
    this.defaultAmount,
    this.matchHint,
    this.favorite = false,
    required this.createdAt,
  });

  String get effectiveMatchHint => (matchHint == null || matchHint!.trim().isEmpty ? name : matchHint!).toUpperCase().trim();

  Payee copyWith({
    int? id,
    String? name,
    PayeeKind? kind,
    String? number,
    String? accountRef,
    String? category,
    double? defaultAmount,
    String? matchHint,
    bool? favorite,
  }) =>
      Payee(
        id: id ?? this.id,
        name: name ?? this.name,
        kind: kind ?? this.kind,
        number: number ?? this.number,
        accountRef: accountRef ?? this.accountRef,
        category: category ?? this.category,
        defaultAmount: defaultAmount ?? this.defaultAmount,
        matchHint: matchHint ?? this.matchHint,
        favorite: favorite ?? this.favorite,
        createdAt: createdAt,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'kind': kind.name,
        'number': number,
        'account_ref': accountRef,
        'category': category,
        'default_amount': defaultAmount,
        'match_hint': matchHint,
        'favorite': favorite ? 1 : 0,
        'created_at': createdAt.millisecondsSinceEpoch,
      };

  factory Payee.fromMap(Map<String, dynamic> m) => Payee(
        id: m['id'] as int?,
        name: m['name'] as String,
        kind: PayeeKind.values.firstWhere((k) => k.name == m['kind'], orElse: () => PayeeKind.phone),
        number: m['number'] as String,
        accountRef: m['account_ref'] as String?,
        category: m['category'] as String?,
        defaultAmount: (m['default_amount'] as num?)?.toDouble(),
        matchHint: m['match_hint'] as String?,
        favorite: (m['favorite'] as num? ?? 0) == 1,
        createdAt: DateTime.fromMillisecondsSinceEpoch((m['created_at'] as num).toInt()),
      );
}

/// A monthly bill tied to a payee, e.g. rent on the 5th.
class Bill {
  final int? id;
  final int payeeId;
  final double amount;
  final int dueDay;
  final bool active;
  final DateTime createdAt;

  const Bill({
    this.id,
    required this.payeeId,
    required this.amount,
    required this.dueDay,
    this.active = true,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'payee_id': payeeId,
        'amount': amount,
        'due_day': dueDay,
        'active': active ? 1 : 0,
        'created_at': createdAt.millisecondsSinceEpoch,
      };

  factory Bill.fromMap(Map<String, dynamic> m) => Bill(
        id: m['id'] as int?,
        payeeId: m['payee_id'] as int,
        amount: (m['amount'] as num).toDouble(),
        dueDay: m['due_day'] as int,
        active: (m['active'] as num? ?? 1) == 1,
        createdAt: DateTime.fromMillisecondsSinceEpoch((m['created_at'] as num).toInt()),
      );

  /// The due date in the cycle containing [now]: this month's due day,
  /// clamped to the month's length (a "31st" bill is due on 30 Nov).
  DateTime dueDateFor(DateTime now) {
    final daysInMonth = DateTime(now.year, now.month + 1, 0).day;
    return DateTime(now.year, now.month, dueDay.clamp(1, daysInMonth));
  }

  /// When the current cycle began: the previous month's due date.
  DateTime cycleStart(DateTime now) {
    final prev = DateTime(now.year, now.month - 1, 1);
    final daysInPrev = DateTime(prev.year, prev.month + 1, 0).day;
    return DateTime(prev.year, prev.month, dueDay.clamp(1, daysInPrev)).add(const Duration(days: 1));
  }
}

enum BillState { paid, dueSoon, overdue, upcoming }

/// A bill with its payee and where it stands this month.
class BillStatus {
  final Bill bill;
  final Payee payee;
  final BillState state;
  final DateTime dueDate;
  final DateTime? paidAt;
  final double? paidAmount;

  const BillStatus({
    required this.bill,
    required this.payee,
    required this.state,
    required this.dueDate,
    this.paidAt,
    this.paidAmount,
  });

  int daysUntilDue(DateTime now) =>
      DateTime(dueDate.year, dueDate.month, dueDate.day).difference(DateTime(now.year, now.month, now.day)).inDays;
}

enum IntentStatus { pending, confirmed, expired }

/// "I'm about to pay X" — recorded when you tap Pay, matched against the
/// confirmation SMS that follows.
class PaymentIntent {
  final int? id;
  final int payeeId;
  final int? billId;
  final double amount;
  final DateTime createdAt;
  final IntentStatus status;
  final int? transactionId;

  const PaymentIntent({
    this.id,
    required this.payeeId,
    this.billId,
    required this.amount,
    required this.createdAt,
    this.status = IntentStatus.pending,
    this.transactionId,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'payee_id': payeeId,
        'bill_id': billId,
        'amount': amount,
        'created_at': createdAt.millisecondsSinceEpoch,
        'status': status.name,
        'transaction_id': transactionId,
      };

  factory PaymentIntent.fromMap(Map<String, dynamic> m) => PaymentIntent(
        id: m['id'] as int?,
        payeeId: m['payee_id'] as int,
        billId: m['bill_id'] as int?,
        amount: (m['amount'] as num).toDouble(),
        createdAt: DateTime.fromMillisecondsSinceEpoch((m['created_at'] as num).toInt()),
        status: IntentStatus.values.firstWhere((s) => s.name == m['status'], orElse: () => IntentStatus.pending),
        transactionId: m['transaction_id'] as int?,
      );
}

/// A counterparty you pay often enough that it could be a saved payee
/// or a monthly bill.
class PayeeSuggestion {
  final String name;
  final int count;
  final double typicalAmount;
  final int? typicalDay;
  final String category;
  final String? reference;
  final bool looksMonthly;

  const PayeeSuggestion({
    required this.name,
    required this.count,
    required this.typicalAmount,
    required this.category,
    this.typicalDay,
    this.reference,
    this.looksMonthly = false,
  });
}
