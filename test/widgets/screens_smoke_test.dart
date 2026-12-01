import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rigiflow/core/database/app_database.dart';
import 'package:rigiflow/core/design/design.dart';
import 'package:rigiflow/core/settings/app_settings.dart';
import 'package:rigiflow/features/activity/activity_screen.dart';
import 'package:rigiflow/features/ai_agent/ask_screen.dart';
import 'package:rigiflow/features/budgets/budgets_repository.dart';
import 'package:rigiflow/features/budgets/budgets_screen.dart';
import 'package:rigiflow/features/home/home_screen.dart';
import 'package:rigiflow/features/auth/auth_gate.dart';
import 'package:rigiflow/features/ingestion/ingestion_pipeline.dart';
import 'package:rigiflow/features/insights/insights_screen.dart';
import 'package:rigiflow/features/settings/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/test_db.dart';

/// Renders each screen against a seeded database in light and dark, and
/// fails on any layout overflow or exception.
void main() {
  RFTheme.useGoogleFonts = false;

  setUp(useFreshDatabase);
  tearDown(() => AppDatabase().close());

  Future<void> seed() async {
    final p = IngestionPipeline();
    final now = DateTime.now();
    final day = DateTime(now.year, now.month, 1, 9);
    await p.ingestSms(
      sender: 'MPESA',
      body: 'TK11AAA111 Confirmed. Ksh1,250.00 paid to NAIVAS SUPERMARKET. on 1/1/26 at 9:00 AM. '
          'New M-PESA balance is Ksh8,750.00. Transaction cost, Ksh0.00.',
      receivedAt: day,
    );
    await p.ingestSms(
      sender: 'MPESA',
      body: 'TK11AAA112 Confirmed.You have received Ksh20,000.00 from JANE DOE 0712345678 on 1/1/26 at 9:05 AM '
          'New M-PESA balance is Ksh28,750.00.',
      receivedAt: day.add(const Duration(minutes: 5)),
    );
    await BudgetsRepository().save(const Budget(category: 'Food & Groceries', monthlyLimit: 10000));
  }

  Future<void> pumpScreen(WidgetTester tester, Widget screen, Brightness b) async {
    SharedPreferences.setMockInitialValues({'device_role': 'host'});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        authStateProvider.overrideWith((ref) => Stream.value(null)),
      ],
      child: MaterialApp(theme: RFTheme.build(b), home: screen),
    ));
    // sqflite_ffi runs on a real isolate; give each chained query a turn.
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pump(const Duration(seconds: 2));
  }

  final screens = <String, Widget Function()>{
    'Home': () => const HomeScreen(),
    'Activity': () => const ActivityScreen(),
    'Insights': () => const InsightsScreen(),
    'Budgets': () => const BudgetsScreen(),
    'Ask': () => const AskScreen(),
  };

  for (final b in Brightness.values) {
    for (final e in screens.entries) {
      testWidgets('${e.key} renders (${b.name})', (tester) async {
        await tester.runAsync(seed);
        await pumpScreen(tester, e.value(), b);
        expect(tester.takeException(), isNull);
        expect(find.byType(Scaffold), findsWidgets);
      });
    }
  }

  testWidgets('Budgets shows seeded data, not a skeleton', (tester) async {
    await tester.runAsync(seed);
    await pumpScreen(tester, const BudgetsScreen(), Brightness.dark);
    expect(find.text('Food & Groceries'), findsOneWidget);
  });

  testWidgets('Activity lists seeded transactions', (tester) async {
    await tester.runAsync(seed);
    await pumpScreen(tester, const ActivityScreen(), Brightness.dark);
    expect(find.textContaining(RegExp('naivas', caseSensitive: false)), findsWidgets);
  });

  testWidgets('Home shows this month, the forecast and spending by month', (tester) async {
    await tester.runAsync(seed);
    await pumpScreen(tester, const HomeScreen(), Brightness.dark);
    expect(find.byType(Skeleton), findsNothing);
    expect(find.textContaining('SPENT IN'), findsOneWidget);
    expect(find.text('Forecast for the month'), findsOneWidget);
    expect(find.text('Spending by month'), findsOneWidget);
  });

  test('CSV export has a header row', () {
    expect(transactionsToCsv(const []).split('\r\n').first, startsWith('date,time,direction,amount'));
  });

  test('plainText strips model Markdown', () {
    expect(plainText('## Hi\n**Food** was *high*\n- one'), 'Hi\nFood was high\n• one');
  });
}
