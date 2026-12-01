import 'package:flutter_test/flutter_test.dart';
import 'package:rigiflow/features/forecasting/forecasting_engine.dart';

void main() {
  test('linear projection with no history scales spend to the month', () {
    final p = ForecastingEngine.backtestAndProject(
      historicalMonths: const [],
      currentMonthDaily: List.filled(10, 100.0),
      daysInMonth: 30,
    );
    expect(p.spentSoFar, 1000);
    expect(p.projectedTotal, closeTo(3000, 0.01));
  });

  test('anomalies only above the threshold and minimum', () {
    final a = ForecastingEngine.detectAnomalies(
      currentMonthByCategory: {'Transport': 3000, 'Food & Groceries': 1000, 'Health': 500},
      historicalAverageByCategory: {'Transport': 1000, 'Food & Groceries': 900, 'Health': 50},
    );
    expect(a.map((e) => e.category), ['Transport']);
  });

  test('orderedDailyList fills missing days with zero', () {
    final list = ForecastingEngine.orderedDailyList(
      dailyTotals: {'2026-10-02': 50},
      start: DateTime(2026, 10, 1),
      days: 3,
    );
    expect(list, [0, 50, 0]);
  });
}
