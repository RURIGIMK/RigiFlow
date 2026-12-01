import '../ingestion/models/transaction_model.dart';
import '../ingestion/parsing/parse_result.dart';
import '../ingestion/parsing/parser_patterns.dart';
import '../transactions/categorization/category_rules.dart';
import '../transactions/models/category.dart';

/// Turns statement exports into transactions. Pure Dart, no file I/O, so
/// every format is unit-tested.
class StatementParsers {
  // ---------------- M-PESA full statement (PDF text) ----------------

  static final _receipt = RegExp(r'\b([A-Z0-9]{10})\s+(\d{4}-\d{2}-\d{2})\s+(\d{2}:\d{2}:\d{2})\s+');
  static final _statusAndAmounts = RegExp(
      r'\b(Completed|COMPLETED|Failed|FAILED|Cancelled|CANCELLED)\b\s+(-?[\d,]+\.\d{2})?\s*(-?[\d,]+\.\d{2})?\s*(-?[\d,]+\.\d{2})?');

  /// Parses the text extracted from Safaricom's M-PESA statement PDF.
  /// Rows look like:
  ///   `TJ12ABC3DE 2026-10-01 12:30:11 Pay Bill to 888880 - KPLC PREPAID Acc. 123 Completed -1,500.00 2,345.00`
  /// Details often wrap across lines, so rows are split on receipt codes
  /// rather than line breaks. Withdrawn amounts are negative.
  static List<ParseResult> mpesaStatementText(String text) {
    final flat = text.replaceAll(RegExp(r'\s+'), ' ');
    final starts = _receipt.allMatches(flat).toList();
    final out = <ParseResult>[];
    for (var i = 0; i < starts.length; i++) {
      final m = starts[i];
      final end = i + 1 < starts.length ? starts[i + 1].start : flat.length;
      final row = flat.substring(m.end, end);
      final status = _statusAndAmounts.firstMatch(row);
      if (status == null || !status.group(1)!.toLowerCase().startsWith('completed')) continue;

      final details = row.substring(0, status.start).trim();
      final nums = [status.group(2), status.group(3), status.group(4)]
          .whereType<String>()
          .map((s) => double.parse(s.replaceAll(',', '')))
          .toList();
      if (nums.isEmpty) continue;

      // Two shapes: [paidIn, withdrawn, balance] or [signedAmount, balance].
      double amount;
      TransactionDirection direction;
      double? balance;
      if (nums.length >= 3) {
        final paidIn = nums[0], withdrawn = nums[1];
        balance = nums[2];
        if (paidIn.abs() > 0) {
          amount = paidIn.abs();
          direction = TransactionDirection.moneyIn;
        } else {
          amount = withdrawn.abs();
          direction = TransactionDirection.moneyOut;
        }
      } else {
        amount = nums[0].abs();
        direction = nums[0] < 0 ? TransactionDirection.moneyOut : TransactionDirection.moneyIn;
        balance = nums.length > 1 ? nums[1] : null;
      }
      if (amount == 0) continue;

      final timestamp = DateTime.parse('${m.group(2)}T${m.group(3)}');
      final code = m.group(1)!;
      final (counterparty, category, reference) = _describeMpesa(details, direction);
      out.add(ParseResult(
        transaction: TransactionModel(
          rawSms: '',
          amount: amount,
          direction: direction,
          source: TransactionSource.mpesa,
          counterparty: counterparty,
          // Charges share the receipt code of the payment they belong to.
          transactionCode: category == Categories.fees ? '$code-FEE' : code,
          category: category,
          timestamp: timestamp,
          balanceAfter: balance,
          reference: reference,
          origin: TransactionOrigin.statement,
        ),
        balance: balance == null
            ? null
            : BalanceUpdate(accountKey: 'mpesa', source: TransactionSource.mpesa, balance: balance, at: timestamp),
      ));
    }
    return out;
  }

  static (String?, String, String?) _describeMpesa(String details, TransactionDirection dir) {
    final d = details.trim();
    final lower = d.toLowerCase();
    if (lower.contains('charge')) return ('M-PESA charges', Categories.fees, null);
    if (lower.contains('od loan') || lower.contains('overdraft') || lower.contains('fuliza')) {
      return ('Fuliza M-PESA', Categories.transfers, null);
    }
    if (lower.contains('airtime')) return ('Airtime', 'Airtime & Data', null);
    if (lower.contains('m-shwari') || lower.contains('mshwari')) return ('M-Shwari', Categories.savings, null);
    if (lower.contains('withdrawal')) return ('Cash withdrawal', Categories.transfers, null);
    if (lower.contains('deposit of funds at agent') || lower.contains('cash deposit')) {
      return ('Cash deposit', Categories.transfers, null);
    }

    String? reference;
    final acc = RegExp(r'\bAcc(?:ount|\.)?\s*(?:No\.?)?\s*([A-Za-z0-9-]+)', caseSensitive: false).firstMatch(d);
    if (acc != null) reference = acc.group(1);

    var name = d;
    final dash = d.lastIndexOf(' - ');
    if (dash >= 0) name = d.substring(dash + 3);
    name = name.replaceAll(RegExp(r'\s+Acc(?:ount|\.)?\s*(?:No\.?)?\s*[A-Za-z0-9-]+.*$', caseSensitive: false), '');
    name = name.replaceAll(RegExp(r'^\d{2,}\*+\d+\s*'), '').replaceAll(RegExp(r'^[\d*]+\s+'), '').trim();
    if (name.isEmpty) name = d;
    final cleaned = ParserPatterns.cleanCounterparty(name);
    return (cleaned, CategoryRules.categorize(cleaned), reference);
  }

  // ---------------- generic bank CSV ----------------

  /// Minimal RFC 4180 CSV reader (quotes, escaped quotes, commas and
  /// newlines inside quotes).
  static List<List<String>> readCsv(String text) {
    final rows = <List<String>>[];
    var row = <String>[];
    final field = StringBuffer();
    var inQuotes = false;
    for (var i = 0; i < text.length; i++) {
      final ch = text[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < text.length && text[i + 1] == '"') {
            field.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          field.write(ch);
        }
      } else if (ch == '"') {
        inQuotes = true;
      } else if (ch == ',') {
        row.add(field.toString().trim());
        field.clear();
      } else if (ch == '\n' || ch == '\r') {
        if (ch == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
        row.add(field.toString().trim());
        field.clear();
        if (row.any((c) => c.isNotEmpty)) rows.add(row);
        row = <String>[];
      } else {
        field.write(ch);
      }
    }
    row.add(field.toString().trim());
    if (row.any((c) => c.isNotEmpty)) rows.add(row);
    return rows;
  }

  /// Parses a bank CSV export by recognising its header row. Handles a
  /// single signed "Amount" column or separate debit/credit columns, and
  /// dates as dd/MM/yyyy, yyyy-MM-dd or dd-MMM-yyyy.
  static List<ParseResult> bankCsv(String text, {required TransactionSource source}) {
    final rows = readCsv(text);
    // The header is the first row that names a date and some amount.
    var headerIndex = -1;
    for (var i = 0; i < rows.length && i < 30; i++) {
      final lower = rows[i].map((c) => c.toLowerCase()).toList();
      final hasDate = lower.any((c) => c.contains('date'));
      final hasAmount = lower.any((c) => c.contains('amount') || c.contains('debit') || c.contains('credit') || c.contains('withdraw') || c.contains('paid in'));
      if (hasDate && hasAmount) {
        headerIndex = i;
        break;
      }
    }
    if (headerIndex < 0) return const [];
    final header = rows[headerIndex].map((c) => c.toLowerCase()).toList();

    int find(List<String> keys, {List<String> avoid = const []}) {
      for (var i = 0; i < header.length; i++) {
        if (keys.any(header[i].contains) && !avoid.any(header[i].contains)) return i;
      }
      return -1;
    }

    final dateCol = find(['transaction date', 'trans date', 'posting date', 'date'], avoid: ['value']);
    final dateColFallback = dateCol >= 0 ? dateCol : find(['date']);
    final descCol = find(['description', 'narrative', 'details', 'particulars', 'narration', 'remarks']);
    final debitCol = find(['debit', 'withdraw', 'money out', 'paid out']);
    final creditCol = find(['credit', 'deposit', 'money in', 'paid in']);
    final amountCol = find(['amount'], avoid: ['debit', 'credit']);
    final balanceCol = find(['balance']);
    final refCol = find(['reference', 'ref', 'cheque', 'transaction id', 'receipt']);

    final out = <ParseResult>[];
    for (final r in rows.skip(headerIndex + 1)) {
      String cell(int i) => i >= 0 && i < r.length ? r[i] : '';
      final date = _parseDate(cell(dateColFallback));
      if (date == null) continue;

      double? parse(String s) {
        final cleaned = s.replaceAll(RegExp(r'[^0-9.\-()]'), '');
        if (cleaned.isEmpty) return null;
        final negative = cleaned.startsWith('(') || cleaned.startsWith('-');
        final v = double.tryParse(cleaned.replaceAll(RegExp(r'[()\-]'), ''));
        if (v == null) return null;
        return negative ? -v : v;
      }

      double? signed;
      if (debitCol >= 0 || creditCol >= 0) {
        final debit = parse(cell(debitCol))?.abs() ?? 0;
        final credit = parse(cell(creditCol))?.abs() ?? 0;
        signed = credit > 0 ? credit : (debit > 0 ? -debit : null);
      } else if (amountCol >= 0) {
        signed = parse(cell(amountCol));
        final lowerRow = r.join(' ').toLowerCase();
        if (signed != null && signed > 0 && RegExp(r'\b(dr|debit)\b').hasMatch(lowerRow)) signed = -signed;
      }
      if (signed == null || signed == 0) continue;

      final description = cell(descCol);
      final cp = description.isEmpty ? null : ParserPatterns.cleanCounterparty(description);
      final balance = parse(cell(balanceCol));
      final ref = cell(refCol);
      final amount = signed.abs();
      out.add(ParseResult(
        transaction: TransactionModel(
          rawSms: '',
          amount: amount,
          direction: signed > 0 ? TransactionDirection.moneyIn : TransactionDirection.moneyOut,
          source: source,
          counterparty: cp,
          transactionCode: ref.isEmpty ? null : '${source.name.toUpperCase()}-$ref',
          category: CategoryRules.categorize(cp),
          timestamp: date,
          balanceAfter: balance,
          reference: ref.isEmpty ? null : ref,
          origin: TransactionOrigin.statement,
          syncId: ref.isEmpty
              ? '${source.name}_stmt_${date.millisecondsSinceEpoch}_${amount.toStringAsFixed(2)}_${description.hashCode.toUnsigned(32)}'
              : null,
        ),
        balance: balance == null
            ? null
            : BalanceUpdate(accountKey: source.accountKey, source: source, balance: balance, at: date),
      ));
    }
    return out;
  }

  static const _months = {
    'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6,
    'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
  };

  static DateTime? _parseDate(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return null;
    var m = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})(?:[ T](\d{1,2}):(\d{2})(?::(\d{2}))?)?').firstMatch(s);
    if (m != null) {
      return DateTime(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!),
          int.tryParse(m.group(4) ?? '') ?? 12, int.tryParse(m.group(5) ?? '') ?? 0, int.tryParse(m.group(6) ?? '') ?? 0);
    }
    m = RegExp(r'^(\d{1,2})[/.-](\d{1,2})[/.-](\d{2,4})').firstMatch(s);
    if (m != null) {
      var y = int.parse(m.group(3)!);
      if (y < 100) y += 2000;
      final day = int.parse(m.group(1)!), month = int.parse(m.group(2)!);
      if (month > 12) return null;
      return DateTime(y, month, day, 12);
    }
    m = RegExp(r'^(\d{1,2})[\s/-]([A-Za-z]{3})[A-Za-z]*[\s/-](\d{2,4})').firstMatch(s);
    if (m != null) {
      final month = _months[m.group(2)!.toLowerCase()];
      if (month == null) return null;
      var y = int.parse(m.group(3)!);
      if (y < 100) y += 2000;
      return DateTime(y, month, int.parse(m.group(1)!), 12);
    }
    return null;
  }
}
