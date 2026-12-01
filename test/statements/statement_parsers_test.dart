import 'package:flutter_test/flutter_test.dart';
import 'package:rigiflow/features/ingestion/models/transaction_model.dart';
import 'package:rigiflow/features/statements/statement_parsers.dart';

void main() {
  group('M-PESA statement text', () {
    // Text as extracted from the PDF: rows wrap, columns are space-separated.
    const text = '''
Receipt No. Completion Time Details Transaction Status Paid In Withdrawn Balance
TJ12ABC3DE 2026-10-01 12:30:11 Pay Bill to 888880 - KPLC PREPAID
Acc. 54405080323 Completed 0.00 -1,500.00 2,345.00
TJ12ABC3DE 2026-10-01 12:30:11 Pay Bill Charges Completed 0.00 -15.00 2,330.00
TJ13ABC3DE 2026-10-02 09:01:00 Funds received from - 0722***000 JANE DOE Completed 500.00 0.00 2,830.00
TJ14ABC3DE 2026-10-03 18:00:00 Merchant Payment to 123456 - NAIVAS WESTLANDS Completed 0.00 -820.00 2,010.00
TJ15ABC3DE 2026-10-03 19:00:00 Customer Transfer to - 0712***678 JOHN DOE Failed 0.00 -100.00 2,010.00
''';

    test('reads completed rows with direction, balance and counterparty', () {
      final r = StatementParsers.mpesaStatementText(text);
      expect(r, hasLength(4));

      final kplc = r[0].transaction!;
      expect(kplc.transactionCode, 'TJ12ABC3DE');
      expect(kplc.amount, 1500);
      expect(kplc.direction, TransactionDirection.moneyOut);
      expect(kplc.counterparty, 'KPLC PREPAID');
      expect(kplc.reference, '54405080323');
      expect(kplc.category, 'Bills & Utilities');
      expect(kplc.balanceAfter, 2345);

      final fee = r[1].transaction!;
      expect(fee.category, 'Fees & Charges');
      expect(fee.transactionCode, 'TJ12ABC3DE-FEE');

      final received = r[2].transaction!;
      expect(received.direction, TransactionDirection.moneyIn);
      expect(received.counterparty, 'JANE DOE');

      expect(r[3].transaction!.counterparty, 'NAIVAS WESTLANDS');
      expect(r[3].transaction!.timestamp, DateTime(2026, 10, 3, 18));
    });
  });

  group('bank CSV', () {
    test('debit and credit columns, dd/MM/yyyy dates, quoted commas', () {
      const csv = 'Account statement\n'
          'Transaction Date,Value Date,Narrative,Reference,Debit,Credit,Balance\n'
          '05/10/2026,05/10/2026,"NAIVAS, WESTLANDS",REF001,"2,500.00",,"10,250.50"\n'
          '06/10/2026,06/10/2026,SALARY ACME LTD,REF002,,"45,000.00","55,250.50"\n';
      final r = StatementParsers.bankCsv(csv, source: TransactionSource.equity);
      expect(r, hasLength(2));
      expect(r[0].transaction!.direction, TransactionDirection.moneyOut);
      expect(r[0].transaction!.amount, 2500);
      expect(r[0].transaction!.counterparty, 'NAIVAS, WESTLANDS');
      expect(r[0].transaction!.transactionCode, 'EQUITY-REF001');
      expect(r[1].transaction!.direction, TransactionDirection.moneyIn);
      expect(r[1].balance!.balance, 55250.5);
    });

    test('single signed amount column and ISO / dd-MMM dates', () {
      const csv = 'Date,Description,Amount\n'
          '2026-10-05,UBER TRIP,-650.00\n'
          '06-Oct-2026,REFUND,200\n';
      final r = StatementParsers.bankCsv(csv, source: TransactionSource.kcb);
      expect(r.map((e) => e.transaction!.direction),
          [TransactionDirection.moneyOut, TransactionDirection.moneyIn]);
      expect(r[1].transaction!.timestamp.month, 10);
      expect(r[0].transaction!.category, 'Transport');
    });

    test('files without a recognisable header give nothing', () {
      expect(StatementParsers.bankCsv('a,b\n1,2', source: TransactionSource.kcb), isEmpty);
    });
  });
}
