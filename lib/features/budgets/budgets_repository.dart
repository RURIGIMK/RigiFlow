import 'package:sqflite/sqflite.dart';

import '../../core/database/app_database.dart';
import '../transactions/database/transaction_db.dart';

class Budget {
  final String category;
  final double monthlyLimit;
  const Budget({required this.category, required this.monthlyLimit});
}

enum BudgetLevel { ok, warning, over }

/// A budget with this month's spend and a pace check: are you spending
/// faster than the month is passing?
class BudgetProgress {
  final Budget budget;
  final double spent;
  final DateTime now;
  const BudgetProgress({required this.budget, required this.spent, required this.now});

  double get fraction => budget.monthlyLimit <= 0 ? 0 : spent / budget.monthlyLimit;
  double get remaining => budget.monthlyLimit - spent;

  double get monthFraction {
    final days = DateTime(now.year, now.month + 1, 0).day;
    return now.day / days;
  }

  /// Warning at 80%, or when spend runs more than 15 points ahead of the
  /// calendar after the first week.
  BudgetLevel get level {
    if (fraction >= 1) return BudgetLevel.over;
    if (fraction >= 0.8) return BudgetLevel.warning;
    if (now.day > 7 && fraction - monthFraction > 0.15) return BudgetLevel.warning;
    return BudgetLevel.ok;
  }

  /// What you can spend per remaining day and stay inside the budget.
  double get dailyAllowance {
    final days = DateTime(now.year, now.month + 1, 0).day - now.day + 1;
    return remaining <= 0 ? 0 : remaining / days;
  }
}

class BudgetsRepository {
  Future<Database> get _db => AppDatabase().database;

  Future<List<Budget>> getAll() async {
    final db = await _db;
    final rows = await db.query('budgets', orderBy: 'category ASC');
    return rows
        .map((r) => Budget(category: r['category'] as String, monthlyLimit: (r['monthly_limit'] as num).toDouble()))
        .toList();
  }

  Future<void> save(Budget b) async {
    final db = await _db;
    await db.insert('budgets', {'category': b.category, 'monthly_limit': b.monthlyLimit},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> delete(String category) async {
    final db = await _db;
    await db.delete('budgets', where: 'category = ?', whereArgs: [category]);
  }

  Future<List<BudgetProgress>> progress({DateTime? now}) async {
    final at = now ?? DateTime.now();
    final budgets = await getAll();
    if (budgets.isEmpty) return [];
    final totals = await TransactionDatabase()
        .getCategoryTotals(start: DateTime(at.year, at.month, 1), end: at, includeNonSpending: true);
    final out = budgets.map((b) => BudgetProgress(budget: b, spent: totals[b.category] ?? 0, now: at)).toList()
      ..sort((a, b) => b.fraction.compareTo(a.fraction));
    return out;
  }

  /// Suggested limit for a category: the 3-month average rounded up to
  /// the next 500.
  Future<double?> suggestLimit(String category, {DateTime? now}) async {
    final at = now ?? DateTime.now();
    final start = DateTime(at.year, at.month - 3, 1);
    final end = DateTime(at.year, at.month, 1);
    final avg = await TransactionDatabase()
        .getHistoricalCategoryAverages(historyStart: start, historyEnd: end, monthsSpanned: 3);
    final v = avg[category];
    if (v == null || v <= 0) return null;
    return (v / 500).ceil() * 500.0;
  }
}
