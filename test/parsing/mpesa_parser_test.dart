import 'package:flutter_test/flutter_test.dart';
import 'package:rigiflow/features/ingestion/models/transaction_model.dart';
import 'package:rigiflow/features/ingestion/parsing/parse_result.dart';
import 'package:rigiflow/features/ingestion/parsing/sms_parser.dart';

/// Sample messages follow the real M-PESA wording; names and numbers are
/// made up.
void main() {
  final at = DateTime(2026, 10, 5, 15, 15);
  ParseResult parse(String body) => SmsParser.parseAll(sender: 'MPESA', body: body, receivedAt: at);

  test('send money: amount, counterparty without phone, fee and balance', () {
    final r = parse('TJ51ABC2DE Confirmed. Ksh1,000.00 sent to JOHN DOE 0712345678 on 5/10/26 at 3:15 PM. '
        'New M-PESA balance is Ksh2,345.67. Transaction cost, Ksh13.00. Amount you can transact within the day is 498,000.00.');
    final tx = r.transaction!;
    expect(tx.amount, 1000);
    expect(tx.direction, TransactionDirection.moneyOut);
    expect(tx.counterparty, 'JOHN DOE');
    expect(tx.reference, '0712345678');
    expect(tx.transactionCode, 'TJ51ABC2DE');
    expect(tx.fee, 13);
    expect(tx.balanceAfter, 2345.67);
    expect(r.balance!.balance, 2345.67);
    expect(r.balance!.accountKey, 'mpesa');
  });

  test('receive money', () {
    final tx = parse('TJ52ABC2DE Confirmed.You have received Ksh500.00 from JANE WANJIKU 0722000000 on 5/10/26 at 9:01 AM  '
            'New M-PESA balance is Ksh2,845.67.')
        .transaction!;
    expect(tx.direction, TransactionDirection.moneyIn);
    expect(tx.amount, 500);
    expect(tx.counterparty, 'JANE WANJIKU');
  });

  test('paybill with "sent to … for account" captures the account number', () {
    final tx = parse('TJ53ABC2DE Confirmed. Ksh1,500.00 sent to KPLC PREPAID for account 54405080323 on 5/10/26 at 7:00 PM '
            'New M-PESA balance is Ksh1,345.67. Transaction cost, Ksh0.00.')
        .transaction!;
    expect(tx.counterparty, 'KPLC PREPAID');
    expect(tx.reference, '54405080323');
    expect(tx.category, 'Bills & Utilities');
  });

  test('paybill with older "paid to … for account" wording', () {
    final tx = parse('TJ54ABC2DE Confirmed. Ksh2,000.00 paid to NAIROBI WATER for account 998877 on 5/10/26 at 7:00 PM').transaction!;
    expect(tx.counterparty, 'NAIROBI WATER');
    expect(tx.reference, '998877');
  });

  test('till payment', () {
    final tx = parse('TJ55ABC2DE Confirmed. Ksh250.00 paid to NAIVAS SUPERMARKET. on 5/10/26 at 6:10 PM.New M-PESA balance is Ksh1,095.67.')
        .transaction!;
    expect(tx.counterparty, 'NAIVAS SUPERMARKET');
    expect(tx.category, 'Food & Groceries');
  });

  test('agent withdrawal (current wording) is a transfer, not spending', () {
    final tx = parse('TJ56ABC2DE Confirmed.on 5/10/26 at 5:41 PMWithdraw Ksh2,000.00 from 076543 - JOE AGENCIES Kahawa '
            'New M-PESA balance is Ksh95.67. Transaction cost, Ksh29.00.')
        .transaction!;
    expect(tx.amount, 2000);
    expect(tx.counterparty, 'Cash withdrawal · JOE AGENCIES Kahawa');
    expect(tx.category, 'Transfers');
    expect(tx.fee, 29);
  });

  test('airtime purchase parses (it used to throw and be dropped)', () {
    final tx = parse('TJ57ABC2DE confirmed.You bought Ksh100.00 of airtime on 5/10/26 at 8:00 AM.New M-PESA balance is Ksh900.00.')
        .transaction!;
    expect(tx.amount, 100);
    expect(tx.category, 'Airtime & Data');
  });

  test('cash deposit at agent is money in, categorised as transfer', () {
    final tx = parse('TJ58ABC2DE Confirmed. On 5/10/26 at 2:00 PM Give Ksh1,000.00 cash to MAMA MBOGA SHOP New M-PESA balance is Ksh1,900.00.')
        .transaction!;
    expect(tx.direction, TransactionDirection.moneyIn);
    expect(tx.category, 'Transfers');
  });

  test('M-Shwari deposit is savings', () {
    final tx = parse('TJ59ABC2DE Confirmed. Ksh500.00 transferred to M-Shwari account on 5/10/26 at 1:00 PM. M-PESA balance is Ksh1,400.00 .')
        .transaction!;
    expect(tx.category, 'Savings');
    expect(tx.direction, TransactionDirection.moneyOut);
  });

  test('Fuliza draw produces a debt event and no transaction', () {
    final r = parse('TJ60ABC2DE Confirmed. Fuliza M-PESA amount is Ksh 150.00. Access Fee charged Ksh 1.50. '
        'Total Fuliza M-PESA outstanding amount is Ksh151.50 due on 05/11/26. To check daily charges, Dial *234*0#OK Select Query Charges');
    expect(r.transaction, isNull);
    expect(r.fuliza!.kind, FulizaEventKind.drawn);
    expect(r.fuliza!.amount, 150);
    expect(r.fuliza!.accessFee, 1.5);
    expect(r.fuliza!.outstanding, 151.5);
    expect(r.fuliza!.dueDate, DateTime(2026, 11, 5));
  });

  test('Fuliza full repayment zeroes the outstanding amount', () {
    final r = parse('TJ61ABC2DE Confirmed. Ksh 151.50 from your M-PESA has been used to fully pay your outstanding Fuliza M-PESA. '
        'Available Fuliza M-PESA limit is Ksh 1,000.00. M-PESA balance is Ksh348.50.');
    expect(r.fuliza!.kind, FulizaEventKind.repaid);
    expect(r.fuliza!.outstanding, 0);
    expect(r.transaction!.category, 'Transfers');
    expect(r.balance!.balance, 348.5);
  });

  test('unrelated M-PESA text yields nothing', () {
    expect(parse('Dear customer, M-PESA will be unavailable tonight.').isEmpty, isTrue);
  });
}
