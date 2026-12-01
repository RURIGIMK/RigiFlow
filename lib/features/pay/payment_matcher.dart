import '../ingestion/models/transaction_model.dart';
import 'pay_models.dart';

/// Pure logic that ties M-PESA confirmations back to what you meant to
/// pay. Kept free of I/O so it can be unit-tested exhaustively.
class PaymentMatcher {
  /// How long after tapping Pay a confirmation still counts.
  static const window = Duration(minutes: 30);

  /// Allowed clock skew between the phone and the SMS timestamp.
  static const skew = Duration(minutes: 2);

  static bool counterpartyMatches(String? counterparty, Payee payee) {
    if (counterparty == null || counterparty.isEmpty) return false;
    final cp = counterparty.toUpperCase();
    final hint = payee.effectiveMatchHint;
    if (hint.isNotEmpty && cp.contains(hint)) return true;
    // Phone payees: the SMS shows the registered name, the number may
    // appear in the reference instead.
    final digits = payee.number.replaceAll(RegExp(r'\D'), '');
    if (digits.length >= 9 && cp.replaceAll(RegExp(r'\D'), '').endsWith(digits.substring(digits.length - 9))) {
      return true;
    }
    // Partial: every word of the hint appears.
    final words = hint.split(RegExp(r'\s+')).where((w) => w.length > 2).toList();
    return words.isNotEmpty && words.every(cp.contains);
  }

  /// Finds the pending intent a transaction confirms, if any.
  ///
  /// The amount must match to the shilling and the SMS must land within
  /// [window] after the intent. If several intents qualify, one whose
  /// payee matches the counterparty wins; otherwise a lone candidate is
  /// accepted (the SMS name often differs from what you saved).
  static PaymentIntent? match({
    required TransactionModel tx,
    required List<PaymentIntent> pending,
    required Map<int, Payee> payeesById,
  }) {
    if (tx.direction != TransactionDirection.moneyOut) return null;
    final candidates = pending.where((i) {
      if (i.status != IntentStatus.pending) return false;
      if ((i.amount - tx.amount).abs() > 1) return false;
      final earliest = i.createdAt.subtract(skew);
      final latest = i.createdAt.add(window);
      return !tx.timestamp.isBefore(earliest) && !tx.timestamp.isAfter(latest);
    }).toList();
    if (candidates.isEmpty) return null;

    final byName = candidates.where((i) {
      final payee = payeesById[i.payeeId];
      return payee != null && counterpartyMatches(tx.counterparty, payee);
    }).toList();
    if (byName.isNotEmpty) {
      byName.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return byName.first;
    }
    return candidates.length == 1 ? candidates.first : null;
  }

  /// Where a bill stands at [now], given payments to its payee made
  /// since the start of the previous cycle.
  static BillStatus billStatus({
    required Bill bill,
    required Payee payee,
    required DateTime now,
    required List<TransactionModel> paymentsToPayee,
    int dueSoonDays = 5,
  }) {
    final due = bill.dueDateFor(now);
    final windowStart = bill.cycleStart(now);
    final endOfDue = DateTime(due.year, due.month, due.day, 23, 59, 59);

    final inCycle = paymentsToPayee.where((t) => !t.timestamp.isBefore(windowStart)).toList()
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));

    if (now.isAfter(endOfDue)) {
      final next = bill.dueDateFor(DateTime(now.year, now.month + 1, 1));
      final paidForNext = inCycle.where((t) => t.timestamp.isAfter(endOfDue)).toList();
      final paidThis = inCycle.where((t) => !t.timestamp.isAfter(endOfDue)).toList();
      if (paidThis.isEmpty && paidForNext.isEmpty) {
        return BillStatus(bill: bill, payee: payee, state: BillState.overdue, dueDate: due);
      }
      if (paidThis.isEmpty) {
        // Paid late: this cycle is settled, the next one is upcoming.
        final p = paidForNext.first;
        return BillStatus(
            bill: bill, payee: payee, state: BillState.paid, dueDate: due, paidAt: p.timestamp, paidAmount: p.amount);
      }
      if (paidForNext.isNotEmpty) {
        final p = paidForNext.first;
        return BillStatus(
            bill: bill, payee: payee, state: BillState.paid, dueDate: next, paidAt: p.timestamp, paidAmount: p.amount);
      }
      final days = next.difference(now).inDays;
      return BillStatus(
        bill: bill,
        payee: payee,
        state: days <= dueSoonDays ? BillState.dueSoon : BillState.upcoming,
        dueDate: next,
      );
    }

    if (inCycle.isNotEmpty) {
      final p = inCycle.first;
      return BillStatus(
          bill: bill, payee: payee, state: BillState.paid, dueDate: due, paidAt: p.timestamp, paidAmount: p.amount);
    }
    final days = DateTime(due.year, due.month, due.day).difference(DateTime(now.year, now.month, now.day)).inDays;
    return BillStatus(
      bill: bill,
      payee: payee,
      state: days <= dueSoonDays ? BillState.dueSoon : BillState.upcoming,
      dueDate: due,
    );
  }

  /// Spots counterparties paid in at least 3 of the last 4 months on a
  /// similar day: likely bills worth saving.
  static List<PayeeSuggestion> detectRecurring(List<TransactionModel> history, {required DateTime now}) {
    final byName = <String, List<TransactionModel>>{};
    for (final t in history) {
      if (t.direction != TransactionDirection.moneyOut) continue;
      final cp = t.counterparty;
      if (cp == null || cp.isEmpty || cp.startsWith('Cash ') || cp == 'Airtime') continue;
      byName.putIfAbsent(cp, () => []).add(t);
    }

    final out = <PayeeSuggestion>[];
    byName.forEach((name, txs) {
      final months = txs.map((t) => '${t.timestamp.year}-${t.timestamp.month}').toSet();
      if (txs.length < 2) return;
      final amounts = txs.map((t) => t.amount).toList()..sort();
      final median = amounts[amounts.length ~/ 2];
      final days = txs.map((t) => t.timestamp.day).toList()..sort();
      final medianDay = days[days.length ~/ 2];
      final daySpread = days.map((d) => (d - medianDay).abs()).fold<int>(0, (a, b) => a > b ? a : b);
      final looksMonthly = months.length >= 3 && daySpread <= 6 && txs.length <= months.length + 2;
      out.add(PayeeSuggestion(
        name: name,
        count: txs.length,
        typicalAmount: median,
        typicalDay: looksMonthly ? medianDay : null,
        category: txs.first.category,
        reference: txs.firstWhere((t) => t.reference != null, orElse: () => txs.first).reference,
        looksMonthly: looksMonthly,
      ));
    });
    out.sort((a, b) {
      if (a.looksMonthly != b.looksMonthly) return a.looksMonthly ? -1 : 1;
      return b.count.compareTo(a.count);
    });
    return out;
  }
}
