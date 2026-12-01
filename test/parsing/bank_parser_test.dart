import 'package:flutter_test/flutter_test.dart';
import 'package:rigiflow/features/ingestion/models/transaction_model.dart';
import 'package:rigiflow/features/ingestion/parsing/sms_parser.dart';

/// Representative bank alert shapes. Real wording varies by bank and
/// changes over time, so these lock in behaviour rather than exact
/// templates.
void main() {
  final at = DateTime(2026, 10, 5, 12);

  test('debit with available balance (Equity style)', () {
    final r = SmsParser.parseAll(
      sender: 'Equity Bank',
      body: 'Your A/C ****1234 has been DEBITED with KES 2,500.00 on 05-10-2026 to NAIVAS WESTLANDS. '
          'Ref: EQ12345678. Avail Bal KES 10,250.50',
      receivedAt: at,
    );
    final tx = r.transaction!;
    expect(tx.source, TransactionSource.equity);
    expect(tx.amount, 2500);
    expect(tx.direction, TransactionDirection.moneyOut);
    expect(tx.counterparty, 'NAIVAS WESTLANDS');
    expect(tx.category, 'Food & Groceries');
    expect(tx.transactionCode, 'EQUITY-EQ12345678');
    expect(r.balance!.balance, 10250.5);
    expect(r.balance!.accountKey, 'equity');
  });

  test('credit (KCB style) picks the amount, not the balance', () {
    final r = SmsParser.parseAll(
      sender: 'KCB',
      body: 'Dear Customer, your account has been credited with KES 45,000.00 from ACME LTD on 05/10/2026. Balance: KES 46,100.00',
      receivedAt: at,
    );
    expect(r.transaction!.direction, TransactionDirection.moneyIn);
    expect(r.transaction!.amount, 45000);
    expect(r.transaction!.counterparty, 'ACME LTD');
    expect(r.balance!.balance, 46100);
  });

  test('first verb wins when an alert says debited and credited', () {
    final tx = SmsParser.parse(
      sender: 'Co-opBank',
      body: 'Your account has been debited KES 1,000.00 and credited to 0712345678 via M-PESA. Txn ID ABC123456',
      receivedAt: at,
    )!;
    expect(tx.direction, TransactionDirection.moneyOut);
    expect(tx.source, TransactionSource.coop);
  });

  test('OTP and promos are ignored', () {
    final r = SmsParser.parseAll(
      sender: 'NCBA',
      body: 'Your OTP is 123456. Do not share it with anyone.',
      receivedAt: at,
    );
    expect(r.isEmpty, isTrue);
  });

  test('unknown non-bank senders are ignored', () {
    expect(SmsParser.parse(sender: 'JUMIA', body: 'Paid KES 500', receivedAt: at), isNull);
  });
}
