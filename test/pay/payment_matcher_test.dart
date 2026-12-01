import 'package:flutter_test/flutter_test.dart';
import 'package:rigiflow/features/ingestion/models/transaction_model.dart';
import 'package:rigiflow/features/pay/pay_models.dart';
import 'package:rigiflow/features/pay/payment_matcher.dart';

TransactionModel out(double amount, DateTime at, String counterparty) => TransactionModel(
      rawSms: '',
      amount: amount,
      direction: TransactionDirection.moneyOut,
      source: TransactionSource.mpesa,
      counterparty: counterparty,
      timestamp: at,
    );

void main() {
  final created = DateTime(2026, 10, 5, 12);
  final rent = Payee(id: 1, name: 'Landlord', kind: PayeeKind.phone, number: '0712345678', createdAt: created, matchHint: 'JANE WAMBUI');
  final kplc = Payee(id: 2, name: 'KPLC PREPAID', kind: PayeeKind.paybill, number: '888880', createdAt: created);
  final payees = {1: rent, 2: kplc};

  group('match', () {
    test('same amount inside the window and matching name', () {
      final intent = PaymentIntent(id: 9, payeeId: 2, amount: 1500, createdAt: created);
      final m = PaymentMatcher.match(
          tx: out(1500, created.add(const Duration(minutes: 4)), 'KPLC PREPAID'), pending: [intent], payeesById: payees);
      expect(m?.id, 9);
    });

    test('a lone candidate is accepted even when the SMS name differs', () {
      final intent = PaymentIntent(id: 9, payeeId: 1, amount: 25000, createdAt: created);
      final m = PaymentMatcher.match(
          tx: out(25000, created.add(const Duration(minutes: 1)), 'J WAMBUI'), pending: [intent], payeesById: payees);
      expect(m?.id, 9);
    });

    test('wrong amount or outside the window does not match', () {
      final intent = PaymentIntent(id: 9, payeeId: 2, amount: 1500, createdAt: created);
      expect(PaymentMatcher.match(tx: out(1400, created, 'KPLC PREPAID'), pending: [intent], payeesById: payees), isNull);
      expect(
          PaymentMatcher.match(
              tx: out(1500, created.add(const Duration(hours: 2)), 'KPLC PREPAID'), pending: [intent], payeesById: payees),
          isNull);
    });

    test('with two same-amount intents, the name decides', () {
      final a = PaymentIntent(id: 1, payeeId: 1, amount: 1000, createdAt: created);
      final b = PaymentIntent(id: 2, payeeId: 2, amount: 1000, createdAt: created);
      final m = PaymentMatcher.match(
          tx: out(1000, created.add(const Duration(minutes: 2)), 'KPLC PREPAID'), pending: [a, b], payeesById: payees);
      expect(m?.id, 2);
    });
  });

  group('billStatus', () {
    final bill = Bill(id: 1, payeeId: 2, amount: 2000, dueDay: 10, createdAt: created);

    test('due soon before the due day with no payment', () {
      final s = PaymentMatcher.billStatus(bill: bill, payee: kplc, now: DateTime(2026, 11, 7), paymentsToPayee: []);
      expect(s.state, BillState.dueSoon);
      expect(s.dueDate, DateTime(2026, 11, 10));
    });

    test('paid when a payment landed this cycle', () {
      final s = PaymentMatcher.billStatus(
          bill: bill, payee: kplc, now: DateTime(2026, 11, 7), paymentsToPayee: [out(2000, DateTime(2026, 11, 2), 'KPLC PREPAID')]);
      expect(s.state, BillState.paid);
    });

    test('overdue after the due day with no payment', () {
      final s = PaymentMatcher.billStatus(bill: bill, payee: kplc, now: DateTime(2026, 11, 12), paymentsToPayee: []);
      expect(s.state, BillState.overdue);
    });

    test('after paying, the next cycle shows as upcoming', () {
      final s = PaymentMatcher.billStatus(
          bill: bill, payee: kplc, now: DateTime(2026, 11, 20), paymentsToPayee: [out(2000, DateTime(2026, 11, 9), 'KPLC PREPAID')]);
      expect(s.state, BillState.upcoming);
      expect(s.dueDate, DateTime(2026, 12, 10));
    });

    test('a 31st due day clamps to short months', () {
      final b31 = Bill(id: 2, payeeId: 2, amount: 1, dueDay: 31, createdAt: created);
      expect(b31.dueDateFor(DateTime(2026, 11, 3)), DateTime(2026, 11, 30));
    });
  });

  test('detectRecurring flags a monthly payee', () {
    final history = [
      for (final m in [7, 8, 9, 10]) out(25000, DateTime(2026, m, 5), 'JANE WAMBUI'),
      out(300, DateTime(2026, 10, 2), 'NAIVAS'),
    ];
    final s = PaymentMatcher.detectRecurring(history, now: DateTime(2026, 10, 20));
    expect(s.first.name, 'JANE WAMBUI');
    expect(s.first.looksMonthly, isTrue);
    expect(s.first.typicalDay, 5);
  });
}
