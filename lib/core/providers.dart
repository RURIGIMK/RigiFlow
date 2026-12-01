import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/budgets/budgets_repository.dart';
import '../features/forecasting/forecasting_engine.dart';
import '../features/forecasting/models/forecast_result.dart';
import '../features/ingestion/models/transaction_model.dart';
import '../features/loans/loans_repository.dart';
import '../features/transactions/database/transaction_db.dart';

/// Bumped whenever local data changes (new SMS, edits, imports, cloud
/// mirror). Every data provider watches it, so one bump refreshes every
/// screen without manual plumbing.
final dataVersionProvider = StateProvider<int>((ref) => 0);

extension DataRefresh on WidgetRef {
  void bumpData() => read(dataVersionProvider.notifier).state++;
}

extension DataRefreshRef on Ref {
  void bumpData() => read(dataVersionProvider.notifier).state++;
}

// ---------------- transactions & month ----------------

final recentTransactionsProvider = FutureProvider<List<TransactionModel>>((ref) async {
  ref.watch(dataVersionProvider);
  return TransactionDatabase().getFilteredTransactions(limit: 6);
});

final transactionCountProvider = FutureProvider<int>((ref) async {
  ref.watch(dataVersionProvider);
  return TransactionDatabase().count();
});

/// This month at a glance, compared with the same days last month.
class MonthSnapshot {
  final double spent;
  final double income;
  final double lastMonthSameDay;
  final double fees;
  final List<double> dailySpend;
  final MonthlyProjection projection;
  final List<CategoryAnomaly> anomalies;
  final Map<String, double> byCategory;
  final DateTime now;

  const MonthSnapshot({
    required this.spent,
    required this.income,
    required this.lastMonthSameDay,
    required this.fees,
    required this.dailySpend,
    required this.projection,
    required this.anomalies,
    required this.byCategory,
    required this.now,
  });

  double get net => income - spent;
  int get daysInMonth => DateTime(now.year, now.month + 1, 0).day;

  List<double> get cumulative {
    var run = 0.0;
    return [for (final d in dailySpend) run += d];
  }

  /// +0.12 means 12% more than the same point last month.
  double? get changeVsLastMonth => lastMonthSameDay <= 0 ? null : (spent - lastMonthSameDay) / lastMonthSameDay;
}

final monthSnapshotProvider = FutureProvider<MonthSnapshot>((ref) async {
  ref.watch(dataVersionProvider);
  final db = TransactionDatabase();
  final now = DateTime.now();
  final monthStart = DateTime(now.year, now.month, 1);
  final daysInMonth = DateTime(now.year, now.month + 1, 0).day;

  final daily = ForecastingEngine.orderedDailyList(
    dailyTotals: await db.getDailySpendTotals(start: monthStart, end: now),
    start: monthStart,
    days: now.day,
  );

  final history = <List<double>>[];
  for (var i = 1; i <= 6; i++) {
    final s = DateTime(now.year, now.month - i, 1);
    final days = DateTime(now.year, now.month - i + 1, 0).day;
    final e = DateTime(now.year, now.month - i + 1, 0, 23, 59, 59);
    final list = ForecastingEngine.orderedDailyList(
      dailyTotals: await db.getDailySpendTotals(start: s, end: e),
      start: s,
      days: days,
    );
    if (list.any((v) => v > 0)) history.add(list);
  }
  final projection = ForecastingEngine.backtestAndProject(
    historicalMonths: history,
    currentMonthDaily: daily,
    daysInMonth: daysInMonth,
  );

  final byCategory = await db.getCategoryTotals(start: monthStart, end: now);
  final anomalies = ForecastingEngine.detectAnomalies(
    currentMonthByCategory: byCategory,
    historicalAverageByCategory: await db.getHistoricalCategoryAverages(
      historyStart: DateTime(now.year, now.month - 3, 1),
      historyEnd: monthStart,
      monthsSpanned: 3,
    ),
  );

  final lastStart = DateTime(now.year, now.month - 1, 1);
  final lastDays = DateTime(now.year, now.month, 0).day;
  final lastSameDay = DateTime(lastStart.year, lastStart.month, now.day.clamp(1, lastDays), 23, 59, 59);

  return MonthSnapshot(
    spent: byCategory.values.fold(0.0, (s, v) => s + v),
    income: await db.getTotal(start: monthStart, end: now, direction: TransactionDirection.moneyIn),
    lastMonthSameDay: await db.getTotal(start: lastStart, end: lastSameDay, direction: TransactionDirection.moneyOut),
    fees: await db.getFeesTotal(start: monthStart, end: now),
    dailySpend: daily,
    projection: projection,
    anomalies: anomalies,
    byCategory: byCategory,
    now: now,
  );
});

final monthlySummariesProvider = FutureProvider((ref) async {
  ref.watch(dataVersionProvider);
  return TransactionDatabase().getMonthlySummaries();
});

// ---------------- debts ----------------

final loansProvider = FutureProvider<List<Loan>>((ref) async {
  ref.watch(dataVersionProvider);
  return LoansRepository().getAll();
});

// ---------------- plans ----------------

final budgetProgressProvider = FutureProvider<List<BudgetProgress>>((ref) async {
  ref.watch(dataVersionProvider);
  return BudgetsRepository().progress();
});

