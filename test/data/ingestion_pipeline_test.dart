import 'package:flutter_test/flutter_test.dart';
import 'package:rigiflow/features/ingestion/models/transaction_model.dart';
import 'package:rigiflow/core/database/app_database.dart';
import 'package:rigiflow/features/accounts/accounts_repository.dart';
import 'package:rigiflow/features/ingestion/ingestion_pipeline.dart';
import 'package:rigiflow/features/ingestion/parsing/sms_parser.dart';
import 'package:rigiflow/features/loans/loans_repository.dart';
import 'package:rigiflow/features/pay/pay_models.dart';
import 'package:rigiflow/features/pay/pay_repository.dart';
import 'package:rigiflow/features/transactions/categorization/category_overrides.dart';
import 'package:rigiflow/features/transactions/database/transaction_db.dart';

import '../support/test_db.dart';

void main() {
  setUp(useFreshDatabase);
  tearDown(() => AppDatabase().close());

  final pipeline = IngestionPipeline();

  test('saves a transaction once, updates the M-PESA balance', () async {
    const sms = 'TJ51ABC2DE Confirmed. Ksh1,000.00 sent to JOHN DOE 0712345678 on 5/10/26 at 3:15 PM. '
        'New M-PESA balance is Ksh2,345.67. Transaction cost, Ksh13.00.';
    final at = DateTime(2026, 10, 5, 15, 15);
    final first = await pipeline.ingestSms(sender: 'MPESA', body: sms, receivedAt: at);
    final second = await pipeline.ingestSms(sender: 'MPESA', body: sms, receivedAt: at);

    expect(first.isNew, isTrue);
    expect(second.isNew, isFalse);
    expect(await TransactionDatabase().count(), 1);
    final mpesa = await AccountsRepository().get('mpesa');
    expect(mpesa!.balance, 2345.67);
  });

  test('learned category wins over keyword rules', () async {
    await CategoryOverrides().remember('JOHN DOE', 'Family & Friends');
    final out = await pipeline.ingestSms(
      sender: 'MPESA',
      body: 'TJ52ABC2DE Confirmed. Ksh500.00 sent to JOHN DOE 0712345678 on 5/10/26 at 3:15 PM.',
      receivedAt: DateTime(2026, 10, 5),
    );
    expect(out.transaction!.category, 'Family & Friends');
  });

  test('M-PESA to a bank you hold is a transfer, not spending', () async {
    await AccountsRepository().ensureForSource(TransactionSource.equity);
    final out = await pipeline.ingestSms(
      sender: 'MPESA',
      body: 'TJ53ABC2DE Confirmed. Ksh5,000.00 sent to Equity Paybill Account for account 0123456789 on 5/10/26 at 3:15 PM.',
      receivedAt: DateTime(2026, 10, 5),
    );
    expect(out.transaction!.category, 'Transfers');
    final spend = await TransactionDatabase()
        .getTotal(start: DateTime(2026, 10, 1), end: DateTime(2026, 10, 31), direction: TransactionDirection.moneyOut);
    expect(spend, 0);
  });

  test('Fuliza draw then repayment leaves nothing outstanding and keeps fees', () async {
    await pipeline.ingestSms(
      sender: 'MPESA',
      body: 'TJ60ABC2DE Confirmed. Fuliza M-PESA amount is Ksh 150.00. Access Fee charged Ksh 1.50. '
          'Total Fuliza M-PESA outstanding amount is Ksh151.50 due on 05/11/26.',
      receivedAt: DateTime(2026, 10, 5, 10),
    );
    var loans = await LoansRepository().getAll();
    expect(loans.single.outstanding, 151.5);

    await pipeline.ingestSms(
      sender: 'MPESA',
      body: 'TJ61ABC2DE Confirmed. Ksh 151.50 from your M-PESA has been used to fully pay your outstanding Fuliza M-PESA.',
      receivedAt: DateTime(2026, 10, 6, 10),
    );
    loans = await LoansRepository().getAll();
    expect(loans.single.outstanding, 0);
    expect(loans.single.feesPaid, 1.5);
  });

  test('tapping Pay then receiving the SMS confirms the payment and files it', () async {
    final repo = PayRepository();
    final payee = await repo.savePayee(Payee(
      name: 'KPLC PREPAID',
      kind: PayeeKind.paybill,
      number: '888880',
      accountRef: '54405080323',
      category: 'Bills & Utilities',
      createdAt: DateTime.now(),
    ));
    final now = DateTime.now();
    await repo.createIntent(PaymentIntent(payeeId: payee.id!, amount: 1500, createdAt: now));

    final out = await pipeline.ingestSms(
      sender: 'MPESA',
      body: 'TJ70ABC2DE Confirmed. Ksh1,500.00 sent to KPLC PREPAID for account 54405080323 on 5/10/26 at 7:00 PM',
      receivedAt: now.add(const Duration(minutes: 3)),
    );
    expect(out.confirmedIntent, isNotNull);
    expect(out.transaction!.category, 'Bills & Utilities');
    expect(await repo.pendingIntents(), isEmpty);
  });

  test('batch import applies the newest balance and de-duplicates', () async {
    final older = SmsParser.parseAll(
      sender: 'MPESA',
      body: 'TJ80ABC2DE Confirmed. Ksh100.00 sent to A B on 1/10/26 at 1:00 PM. New M-PESA balance is Ksh900.00.',
      receivedAt: DateTime(2026, 10, 1),
    );
    final newer = SmsParser.parseAll(
      sender: 'MPESA',
      body: 'TJ81ABC2DE Confirmed. Ksh100.00 sent to A B on 2/10/26 at 1:00 PM. New M-PESA balance is Ksh800.00.',
      receivedAt: DateTime(2026, 10, 2),
    );
    expect(await pipeline.ingestBatch([newer, older]), 2);
    expect(await pipeline.ingestBatch([newer, older]), 0);
    expect((await AccountsRepository().get('mpesa'))!.balance, 800);
  });
}
