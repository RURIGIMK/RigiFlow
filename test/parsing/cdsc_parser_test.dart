import 'package:flutter_test/flutter_test.dart';
import 'package:rigiflow/features/ingestion/parsing/sms_parser.dart';

void main() {
  final at = DateTime(2026, 10, 5);

  test('credit with ticker before "shares"', () {
    final m = SmsParser.parseAll(
      sender: 'CDSC',
      body: 'Your CDS account has been credited with 1,000 SCOM shares on 05/10/2026.',
      receivedAt: at,
    ).cdsc!;
    expect(m.security, 'SCOM');
    expect(m.quantity, 1000);
  });

  test('debit with "shares of" company', () {
    final m = SmsParser.parseAll(
      sender: 'CDSC',
      body: 'CDSC: 200 shares of EQUITY GROUP have been debited from your account.',
      receivedAt: at,
    ).cdsc!;
    expect(m.security, 'EQUITY GROUP');
    expect(m.quantity, -200);
  });

  test('non-movement CDSC messages are ignored', () {
    final r = SmsParser.parseAll(sender: 'CDSC', body: 'Your statement is ready.', receivedAt: at);
    expect(r.cdsc, isNull);
  });
}
