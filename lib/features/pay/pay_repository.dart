import 'package:sqflite/sqflite.dart';

import '../../core/database/app_database.dart';
import '../ingestion/models/transaction_model.dart';
import '../transactions/database/transaction_db.dart';
import 'pay_models.dart';
import 'payment_matcher.dart';

class PayRepository {
  Future<Database> get _db => AppDatabase().database;

  // ---------------- payees ----------------

  Future<List<Payee>> getPayees() async {
    final db = await _db;
    final rows = await db.query('payees', orderBy: 'favorite DESC, name COLLATE NOCASE ASC');
    return rows.map(Payee.fromMap).toList();
  }

  Future<Payee> savePayee(Payee p) async {
    final db = await _db;
    if (p.id == null) {
      final id = await db.insert('payees', p.toMap()..remove('id'));
      return p.copyWith(id: id);
    }
    await db.update('payees', p.toMap(), where: 'id = ?', whereArgs: [p.id]);
    return p;
  }

  Future<void> deletePayee(int id) async {
    final db = await _db;
    await db.delete('bills', where: 'payee_id = ?', whereArgs: [id]);
    await db.delete('payees', where: 'id = ?', whereArgs: [id]);
  }

  // ---------------- bills ----------------

  Future<List<Bill>> getBills() async {
    final db = await _db;
    final rows = await db.query('bills', where: 'active = 1', orderBy: 'due_day ASC');
    return rows.map(Bill.fromMap).toList();
  }

  Future<Bill> saveBill(Bill b) async {
    final db = await _db;
    if (b.id == null) {
      final id = await db.insert('bills', b.toMap()..remove('id'));
      return Bill(id: id, payeeId: b.payeeId, amount: b.amount, dueDay: b.dueDay, createdAt: b.createdAt);
    }
    await db.update('bills', b.toMap(), where: 'id = ?', whereArgs: [b.id]);
    return b;
  }

  Future<void> deleteBill(int id) async {
    final db = await _db;
    await db.delete('bills', where: 'id = ?', whereArgs: [id]);
  }

  /// Every active bill with its state this month, soonest first.
  Future<List<BillStatus>> billStatuses({DateTime? now}) async {
    final at = now ?? DateTime.now();
    final bills = await getBills();
    if (bills.isEmpty) return [];
    final payees = {for (final p in await getPayees()) p.id!: p};
    final since = DateTime(at.year, at.month - 2, 1);
    final out = <BillStatus>[];
    for (final bill in bills) {
      final payee = payees[bill.payeeId];
      if (payee == null) continue;
      final payments = await TransactionDatabase().getPaymentsTo(counterpartyContains: payee.effectiveMatchHint, since: since);
      out.add(PaymentMatcher.billStatus(bill: bill, payee: payee, now: at, paymentsToPayee: payments));
    }
    int rank(BillState s) => const {BillState.overdue: 0, BillState.dueSoon: 1, BillState.upcoming: 2, BillState.paid: 3}[s]!;
    out.sort((a, b) {
      final r = rank(a.state).compareTo(rank(b.state));
      return r != 0 ? r : a.dueDate.compareTo(b.dueDate);
    });
    return out;
  }

  // ---------------- intents ----------------

  Future<PaymentIntent> createIntent(PaymentIntent intent) async {
    final db = await _db;
    final id = await db.insert('payment_intents', intent.toMap()..remove('id'));
    return PaymentIntent(
        id: id, payeeId: intent.payeeId, billId: intent.billId, amount: intent.amount, createdAt: intent.createdAt);
  }

  Future<List<PaymentIntent>> pendingIntents() async {
    final db = await _db;
    final cutoff = DateTime.now().subtract(const Duration(days: 1)).millisecondsSinceEpoch;
    await db.update('payment_intents', {'status': IntentStatus.expired.name},
        where: 'status = ? AND created_at < ?', whereArgs: [IntentStatus.pending.name, cutoff]);
    final rows = await db.query('payment_intents', where: 'status = ?', whereArgs: [IntentStatus.pending.name]);
    return rows.map(PaymentIntent.fromMap).toList();
  }

  Future<PaymentIntent?> getIntent(int id) async {
    final db = await _db;
    final rows = await db.query('payment_intents', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : PaymentIntent.fromMap(rows.first);
  }

  Future<void> cancelIntent(int id) async {
    final db = await _db;
    await db.update('payment_intents', {'status': IntentStatus.expired.name}, where: 'id = ?', whereArgs: [id]);
  }

  /// Called for every new transaction. If it confirms a pending payment,
  /// marks the intent confirmed and files the transaction under the
  /// payee's category. Returns the confirmed intent.
  Future<PaymentIntent?> tryConfirm(TransactionModel tx) async {
    if (tx.id == null || tx.direction != TransactionDirection.moneyOut) return null;
    final pending = await pendingIntents();
    if (pending.isEmpty) return null;
    final payees = {for (final p in await getPayees()) p.id!: p};
    final match = PaymentMatcher.match(tx: tx, pending: pending, payeesById: payees);
    if (match == null) return null;

    final db = await _db;
    await db.update(
      'payment_intents',
      {'status': IntentStatus.confirmed.name, 'transaction_id': tx.id},
      where: 'id = ?',
      whereArgs: [match.id],
    );
    final category = payees[match.payeeId]?.category;
    if (category != null) {
      await TransactionDatabase().updateCategory(tx.id!, category);
    }
    return PaymentIntent(
      id: match.id,
      payeeId: match.payeeId,
      billId: match.billId,
      amount: match.amount,
      createdAt: match.createdAt,
      status: IntentStatus.confirmed,
      transactionId: tx.id,
    );
  }

  /// Payee and bill ideas from the last 4 months of spending, minus
  /// payees you already saved.
  Future<List<PayeeSuggestion>> suggestions({DateTime? now}) async {
    final at = now ?? DateTime.now();
    final since = DateTime(at.year, at.month - 4, 1);
    final history = await TransactionDatabase().getFilteredTransactions(
      direction: TransactionDirection.moneyOut,
      startDate: since,
      limit: 5000,
    );
    final saved = (await getPayees()).map((p) => p.effectiveMatchHint).toList();
    return PaymentMatcher.detectRecurring(history, now: at)
        .where((s) => s.count >= 3 || s.looksMonthly)
        .where((s) => !saved.any((h) => s.name.toUpperCase().contains(h)))
        .take(8)
        .toList();
  }
}
