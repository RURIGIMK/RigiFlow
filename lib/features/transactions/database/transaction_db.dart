import 'dart:async';

import 'package:sqflite/sqflite.dart';

import '../../../core/database/app_database.dart';
import '../../forecasting/models/forecast_result.dart';
import '../../ingestion/models/transaction_model.dart';
import '../models/category.dart';

/// Spend excludes money moved between your own pots (savings, transfers).
const _nonSpendingSql = "('Savings', 'Transfers')";

/// Counterparty with how often and how much you've paid it.
class CounterpartyStat {
  final String counterparty;
  final int count;
  final double total;
  final double lastAmount;
  final DateTime lastAt;
  final String category;
  final String? reference;
  const CounterpartyStat({
    required this.counterparty,
    required this.count,
    required this.total,
    required this.lastAmount,
    required this.lastAt,
    required this.category,
    this.reference,
  });
  double get average => count == 0 ? 0 : total / count;
}

class TransactionDatabase {
  static final TransactionDatabase _instance = TransactionDatabase._internal();
  factory TransactionDatabase() => _instance;
  TransactionDatabase._internal();

  Future<Database> get database => AppDatabase().database;

  /// Inserts unless a row with the same sync id exists. Returns the model
  /// with its row id, or with a null id when it was a duplicate.
  Future<TransactionModel> insertTransaction(TransactionModel tx) async {
    final db = await database;
    final id = await db.insert(
      'transactions',
      tx.toMap()..remove('id'),
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    return id > 0 ? tx.copyWith(id: id) : tx;
  }

  /// Inserts many rows, skipping duplicates. Returns how many were new.
  Future<int> insertTransactionsBatch(List<TransactionModel> transactions) async {
    if (transactions.isEmpty) return 0;
    final db = await database;
    final before = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM transactions')) ?? 0;
    await db.transaction((txn) async {
      final batch = txn.batch();
      for (final tx in transactions) {
        batch.insert('transactions', tx.toMap()..remove('id'), conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      await batch.commit(noResult: true);
    });
    final after = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM transactions')) ?? 0;
    return after - before;
  }

  /// Insert-or-update by sync id, used by the cloud mirror on viewer
  /// devices where the owner may have re-categorised a transaction.
  Future<void> upsertBySyncId(List<TransactionModel> transactions) async {
    if (transactions.isEmpty) return;
    final db = await database;
    await db.transaction((txn) async {
      for (final tx in transactions) {
        final map = tx.toMap()..remove('id');
        final updated = await txn.update('transactions', map, where: 'sync_id = ?', whereArgs: [tx.syncId]);
        if (updated == 0) {
          await txn.insert('transactions', map, conflictAlgorithm: ConflictAlgorithm.ignore);
        }
      }
    });
  }

  Future<void> deleteBySyncIds(List<String> syncIds) async {
    if (syncIds.isEmpty) return;
    final db = await database;
    final placeholders = List.filled(syncIds.length, '?').join(',');
    await db.delete('transactions', where: 'sync_id IN ($placeholders)', whereArgs: syncIds);
  }

  Future<TransactionModel?> getById(int id) async {
    final db = await database;
    final rows = await db.query('transactions', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : TransactionModel.fromMap(rows.first);
  }

  Future<List<TransactionModel>> getAll() async {
    final db = await database;
    final maps = await db.query('transactions', orderBy: 'timestamp DESC, id DESC');
    return maps.map(TransactionModel.fromMap).toList();
  }

  Future<int> count() async {
    final db = await database;
    return Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM transactions')) ?? 0;
  }

  Future<List<TransactionModel>> getTransactionsBefore({
    DateTime? beforeTimestamp,
    int? beforeId,
    int limit = 30,
  }) =>
      getFilteredTransactions(beforeTimestamp: beforeTimestamp, beforeId: beforeId, limit: limit);

  Future<List<TransactionModel>> getFilteredTransactions({
    TransactionDirection? direction,
    DateTime? startDate,
    DateTime? endDate,
    String? category,
    TransactionSource? source,
    String? search,
    DateTime? beforeTimestamp,
    int? beforeId,
    int limit = 30,
  }) async {
    final db = await database;
    final conditions = <String>[];
    final args = <Object?>[];

    if (direction != null) {
      conditions.add('direction = ?');
      args.add(direction.name);
    }
    if (startDate != null) {
      conditions.add('timestamp >= ?');
      args.add(startDate.millisecondsSinceEpoch);
    }
    if (endDate != null) {
      conditions.add('timestamp <= ?');
      args.add(endDate.millisecondsSinceEpoch);
    }
    if (category != null) {
      conditions.add('category = ?');
      args.add(category);
    }
    if (source != null) {
      conditions.add('source = ?');
      args.add(source.name);
    }
    if (search != null && search.trim().isNotEmpty) {
      conditions.add('(counterparty LIKE ? OR category LIKE ? OR transaction_code LIKE ? OR reference LIKE ?)');
      final q = '%${search.trim()}%';
      args.addAll([q, q, q, q]);
    }
    if (beforeTimestamp != null && beforeId != null) {
      conditions.add('(timestamp < ? OR (timestamp = ? AND id < ?))');
      args.addAll([
        beforeTimestamp.millisecondsSinceEpoch,
        beforeTimestamp.millisecondsSinceEpoch,
        beforeId,
      ]);
    }

    final maps = await db.query(
      'transactions',
      where: conditions.isEmpty ? null : conditions.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'timestamp DESC, id DESC',
      limit: limit,
    );
    return maps.map(TransactionModel.fromMap).toList();
  }

  Future<void> updateCategory(int transactionId, String category) async {
    final db = await database;
    await db.update('transactions', {'category': category}, where: 'id = ?', whereArgs: [transactionId]);
  }

  /// Re-categorises every past transaction whose counterparty normalises
  /// to [matchKey] — applied when the user says "always use this".
  Future<int> recategorizeByCounterparty(List<int> ids, String category) async {
    if (ids.isEmpty) return 0;
    final db = await database;
    final placeholders = List.filled(ids.length, '?').join(',');
    return db.update('transactions', {'category': category}, where: 'id IN ($placeholders)', whereArgs: ids);
  }

  // ---------------- aggregates ----------------

  /// Daily spend totals keyed 'YYYY-MM-DD' in local time. Savings and
  /// transfers between your own accounts are not spending.
  Future<Map<String, double>> getDailySpendTotals({
    required DateTime start,
    required DateTime end,
    String? category,
  }) async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT strftime('%Y-%m-%d', timestamp/1000, 'unixepoch', 'localtime') as day,
             SUM(amount) as total
      FROM transactions
      WHERE direction = ? AND category NOT IN $_nonSpendingSql AND timestamp >= ? AND timestamp <= ?
        ${category == null ? '' : 'AND category = ?'}
      GROUP BY day
      ORDER BY day ASC
    ''', [
      TransactionDirection.moneyOut.name,
      start.millisecondsSinceEpoch,
      end.millisecondsSinceEpoch,
      if (category != null) category,
    ]);
    return {for (final row in rows) row['day'] as String: (row['total'] as num).toDouble()};
  }

  /// Total per category within a date range. For money out, savings and
  /// transfers are excluded unless [includeNonSpending] is set.
  Future<Map<String, double>> getCategoryTotals({
    required DateTime start,
    required DateTime end,
    TransactionDirection direction = TransactionDirection.moneyOut,
    bool includeNonSpending = false,
  }) async {
    final db = await database;
    final excludeTransfers = !includeNonSpending;
    final rows = await db.rawQuery('''
      SELECT category, SUM(amount) as total
      FROM transactions
      WHERE direction = ? AND timestamp >= ? AND timestamp <= ?
        ${excludeTransfers ? "AND category NOT IN $_nonSpendingSql" : ''}
      GROUP BY category
      ORDER BY total DESC
    ''', [direction.name, start.millisecondsSinceEpoch, end.millisecondsSinceEpoch]);
    return {for (final row in rows) row['category'] as String: (row['total'] as num).toDouble()};
  }

  Future<double> getTotal({
    required DateTime start,
    required DateTime end,
    required TransactionDirection direction,
  }) async {
    final totals = await getCategoryTotals(start: start, end: end, direction: direction);
    return totals.values.fold<double>(0.0, (s, v) => s + v);
  }

  /// Transaction costs (M-PESA fees) plus anything categorised as a fee.
  Future<double> getFeesTotal({required DateTime start, required DateTime end}) async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT COALESCE(SUM(fee), 0) as fees,
             COALESCE(SUM(CASE WHEN category = ? AND direction = 'moneyOut' THEN amount ELSE 0 END), 0) as charged
      FROM transactions WHERE timestamp >= ? AND timestamp <= ?
    ''', [Categories.fees, start.millisecondsSinceEpoch, end.millisecondsSinceEpoch]);
    final r = rows.first;
    return (r['fees'] as num).toDouble() + (r['charged'] as num).toDouble();
  }

  Future<Map<String, double>> getHistoricalCategoryAverages({
    required DateTime historyStart,
    required DateTime historyEnd,
    required int monthsSpanned,
  }) async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT category, SUM(amount) as total
      FROM transactions
      WHERE direction = ? AND category NOT IN $_nonSpendingSql AND timestamp >= ? AND timestamp < ?
      GROUP BY category
    ''', [
      TransactionDirection.moneyOut.name,
      historyStart.millisecondsSinceEpoch,
      historyEnd.millisecondsSinceEpoch,
    ]);
    final divisor = monthsSpanned > 0 ? monthsSpanned : 1;
    return {
      for (final row in rows) row['category'] as String: (row['total'] as num).toDouble() / divisor,
    };
  }

  /// One row per calendar month with activity. Income excludes money
  /// arriving from your own pots; spend excludes savings and transfers.
  Future<List<MonthlySummary>> getMonthlySummaries() async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT
        strftime('%Y-%m', timestamp/1000, 'unixepoch', 'localtime') as month,
        SUM(CASE WHEN direction = 'moneyIn' AND category NOT IN $_nonSpendingSql THEN amount ELSE 0 END) as total_in,
        SUM(CASE WHEN direction = 'moneyOut' AND category NOT IN $_nonSpendingSql THEN amount ELSE 0 END) as total_out
      FROM transactions
      GROUP BY month
      ORDER BY month ASC
    ''');
    return rows.map((row) {
      final monthKey = row['month'] as String;
      final parts = monthKey.split('-');
      return MonthlySummary(
        monthKey: monthKey,
        monthStart: DateTime(int.parse(parts[0]), int.parse(parts[1]), 1),
        totalIn: (row['total_in'] as num).toDouble(),
        totalOut: (row['total_out'] as num).toDouble(),
      );
    }).toList();
  }

  /// Who you pay most, for payee suggestions and recurring-bill detection.
  Future<List<CounterpartyStat>> getTopCounterparties({
    required DateTime since,
    TransactionDirection direction = TransactionDirection.moneyOut,
    int minCount = 2,
    int limit = 20,
  }) async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT counterparty, COUNT(*) as n, SUM(amount) as total, MAX(timestamp) as last_at,
             (SELECT t2.amount FROM transactions t2 WHERE t2.counterparty = t.counterparty ORDER BY t2.timestamp DESC LIMIT 1) as last_amount,
             (SELECT t3.category FROM transactions t3 WHERE t3.counterparty = t.counterparty ORDER BY t3.timestamp DESC LIMIT 1) as category,
             (SELECT t4.reference FROM transactions t4 WHERE t4.counterparty = t.counterparty AND t4.reference IS NOT NULL ORDER BY t4.timestamp DESC LIMIT 1) as reference
      FROM transactions t
      WHERE direction = ? AND timestamp >= ? AND counterparty IS NOT NULL AND counterparty != ''
        AND category NOT IN $_nonSpendingSql
      GROUP BY counterparty
      HAVING n >= ?
      ORDER BY n DESC, total DESC
      LIMIT ?
    ''', [direction.name, since.millisecondsSinceEpoch, minCount, limit]);
    return rows
        .map((r) => CounterpartyStat(
              counterparty: r['counterparty'] as String,
              count: (r['n'] as num).toInt(),
              total: (r['total'] as num).toDouble(),
              lastAmount: (r['last_amount'] as num?)?.toDouble() ?? 0,
              lastAt: DateTime.fromMillisecondsSinceEpoch((r['last_at'] as num).toInt()),
              category: r['category'] as String? ?? Categories.uncategorized,
              reference: r['reference'] as String?,
            ))
        .toList();
  }

  /// Money-out transactions for a counterparty since a date, newest first.
  Future<List<TransactionModel>> getPaymentsTo({
    required String counterpartyContains,
    required DateTime since,
  }) async {
    final db = await database;
    final rows = await db.query(
      'transactions',
      where: 'direction = ? AND timestamp >= ? AND UPPER(counterparty) LIKE ?',
      whereArgs: [TransactionDirection.moneyOut.name, since.millisecondsSinceEpoch, '%${counterpartyContains.toUpperCase()}%'],
      orderBy: 'timestamp DESC',
    );
    return rows.map(TransactionModel.fromMap).toList();
  }

  Future<void> close() => AppDatabase().close();
}
