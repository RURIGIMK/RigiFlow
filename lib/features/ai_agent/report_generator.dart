import '../ingestion/models/transaction_model.dart';
import '../transactions/database/transaction_db.dart';
import '../forecasting/forecasting_engine.dart';
import 'ai_client.dart';

enum ReportPeriod { thisWeek, thisMonth }

class ReportGenerator {
  final TransactionDatabase _db = TransactionDatabase();
  final AiClient _ai;
  ReportGenerator({AiClient? client}) : _ai = client ?? AiClient();

  Future<String> generateReport(ReportPeriod period) async {
    final now = DateTime.now();
    late DateTime start;
    late DateTime previousStart;
    late DateTime previousEnd;
    late String periodLabel;

    if (period == ReportPeriod.thisWeek) {
      final weekday = now.weekday; // 1=Mon..7=Sun
      start = DateTime(now.year, now.month, now.day).subtract(Duration(days: weekday - 1));
      previousEnd = start.subtract(const Duration(seconds: 1));
      previousStart = previousEnd.subtract(const Duration(days: 7));
      periodLabel = 'this week';
    } else {
      start = DateTime(now.year, now.month, 1);
      previousEnd = start.subtract(const Duration(seconds: 1));
      previousStart = DateTime(previousEnd.year, previousEnd.month, 1);
      periodLabel = 'this month';
    }

    final categoryTotals = await _db.getCategoryTotals(start: start, end: now);
    final incomeTotals = await _db.getCategoryTotals(
        start: start, end: now, direction: TransactionDirection.moneyIn);
    final previousCategoryTotals =
    await _db.getCategoryTotals(start: previousStart, end: previousEnd);

    final totalSpend = categoryTotals.values.fold(0.0, (s, v) => s + v);
    final totalIncome = incomeTotals.values.fold(0.0, (s, v) => s + v);
    final previousTotalSpend = previousCategoryTotals.values.fold(0.0, (s, v) => s + v);

    final anomalies = ForecastingEngine.detectAnomalies(
      currentMonthByCategory: categoryTotals,
      historicalAverageByCategory: previousCategoryTotals,
      thresholdMultiplier: 1.3,
      minimumHistoricalAmount: 50,
    );

    // Only aggregated numbers ever get built into this summary — no
    // counterparty names, no raw SMS text, no individual transaction
    // line items. This is the entire privacy boundary for this feature:
    // nothing more specific than this ever leaves the device.
    final summary = StringBuffer();
    summary.writeln('Period: $periodLabel');
    summary.writeln('Total income: KES ${totalIncome.toStringAsFixed(0)}');
    summary.writeln('Total spend: KES ${totalSpend.toStringAsFixed(0)}');
    summary.writeln('Previous period spend: KES ${previousTotalSpend.toStringAsFixed(0)}');
    summary.writeln('Spend by category:');
    final sortedCategories = categoryTotals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    for (final entry in sortedCategories) {
      summary.writeln('- ${entry.key}: KES ${entry.value.toStringAsFixed(0)}');
    }
    if (anomalies.isNotEmpty) {
      summary.writeln('Categories spending notably more than usual:');
      for (final a in anomalies.take(3)) {
        summary.writeln('- ${a.category}: KES ${a.currentAmount.toStringAsFixed(0)} '
            '(usually about KES ${a.historicalAverage.toStringAsFixed(0)})');
      }
    }

    final prompt = '''
You are a friendly, concise personal finance assistant writing a short spending report for someone in Kenya. Use only the data below — never invent numbers that aren't given. Write 2-4 short paragraphs in plain, warm language, leading with the most notable pattern. Use "KES" for currency. No markdown headers, just plain paragraphs.

$summary
''';

    return _ai.complete(prompt);
  }
}