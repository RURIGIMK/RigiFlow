import 'dart:async';

import '../accounts/accounts_repository.dart';
import '../loans/loans_repository.dart';
import '../pay/pay_models.dart';
import '../pay/pay_repository.dart';
import '../portfolio/database/cdsc_repository.dart';
import '../transactions/categorization/category_overrides.dart';
import '../transactions/categorization/category_rules.dart';
import '../transactions/database/transaction_db.dart';
import '../transactions/models/category.dart';
import 'models/transaction_model.dart';
import 'parsing/parse_result.dart';
import 'parsing/sms_parser.dart';

/// Pushes saved transactions to the cloud. Set at startup on host
/// devices; left null in tests and on viewer devices.
typedef CloudSink = Future<void> Function(List<TransactionModel> transactions);

class IngestOutcome {
  final TransactionModel? transaction;
  final bool isNew;
  final PaymentIntent? confirmedIntent;
  const IngestOutcome({this.transaction, this.isNew = false, this.confirmedIntent});
  static const none = IngestOutcome();
}

/// Recognises money moving between two accounts you hold, so it isn't
/// counted as spending or income.
class TransferDetector {
  static const Map<String, List<String>> _bankNames = {
    'equity': ['EQUITY'],
    'kcb': ['KCB BANK', 'KCB PAYBILL', 'KCB AC', 'KCB A/C', 'KCB BANK KENYA'],
    'coop': ['CO-OP', 'COOP BANK', 'COOPERATIVE', 'CO-OPERATIVE'],
    'ncba': ['NCBA'],
    'stanbic': ['STANBIC'],
    'absa': ['ABSA'],
    'imbank': ['I&M', 'I AND M'],
    'dtb': ['DTB', 'DIAMOND TRUST'],
    'family': ['FAMILY BANK'],
    'stanchart': ['STANDARD CHARTERED', 'STANCHART'],
  };

  static bool isTransfer(TransactionModel tx, Set<String> heldAccountKeys) {
    if (Categories.nonSpending.contains(tx.category)) return false;
    final cp = (tx.counterparty ?? '').toUpperCase();
    if (cp.isEmpty) return false;
    if (tx.source == TransactionSource.mpesa) {
      for (final entry in _bankNames.entries) {
        if (heldAccountKeys.contains(entry.key) && entry.value.any(cp.contains)) return true;
      }
      return false;
    }
    if (tx.source.isBank) {
      return heldAccountKeys.contains('mpesa') && (cp.contains('MPESA') || cp.contains('M-PESA'));
    }
    return false;
  }

  static TransactionModel apply(TransactionModel tx, Set<String> held) =>
      isTransfer(tx, held) ? tx.copyWith(category: Categories.transfers) : tx;
}

/// The one path every transaction takes into RigiFlow, whether it came
/// from a live SMS, an inbox import, a statement file or a manual entry:
///
///   learned category → transfer check → save (de-duplicated) → account
///   balance → Fuliza/loans → CDSC → match a pending payment → cloud.
///
/// Uses no Flutter or Riverpod APIs so the background SMS isolate can run
/// it unchanged.
class IngestionPipeline {
  static CloudSink? cloudSink;

  static final _events = StreamController<IngestOutcome>.broadcast();

  /// New transactions saved by this isolate, for live UI updates.
  static Stream<IngestOutcome> get events => _events.stream;

  final TransactionDatabase _tx = TransactionDatabase();
  final AccountsRepository _accounts = AccountsRepository();
  final LoansRepository _loans = LoansRepository();
  final CdscRepository _cdsc = CdscRepository();
  final CategoryOverrides _overrides = CategoryOverrides();
  final PayRepository _pay = PayRepository();

  Future<IngestOutcome> ingestSms({
    required String sender,
    required String body,
    required DateTime receivedAt,
  }) =>
      ingest(SmsParser.parseAll(sender: sender, body: body, receivedAt: receivedAt));

  Future<IngestOutcome> ingest(ParseResult result, {bool matchPayments = true}) async {
    if (result.isEmpty) return IngestOutcome.none;
    if (result.balance != null) await _accounts.applyBalance(result.balance!);
    if (result.fuliza != null) await _loans.applyFuliza(result.fuliza!);
    if (result.cdsc != null) await _cdsc.insert(result.cdsc!);

    final raw = result.transaction;
    if (raw == null) return IngestOutcome.none;

    await _accounts.ensureForSource(raw.source);
    final prepared = await _prepare(raw, await _accounts.heldInstitutionKeys());
    final saved = await _tx.insertTransaction(prepared);
    if (saved.id == null) return IngestOutcome(transaction: saved, isNew: false);

    PaymentIntent? confirmed;
    if (matchPayments) {
      confirmed = await _pay.tryConfirm(saved);
    }
    final finalTx = confirmed == null ? saved : (await _tx.getById(saved.id!)) ?? saved;

    final outcome = IngestOutcome(transaction: finalTx, isNew: true, confirmedIntent: confirmed);
    _events.add(outcome);
    final sink = cloudSink;
    if (sink != null) {
      unawaited(sink([finalTx]).catchError((_) {}));
    }
    return outcome;
  }

  /// Bulk path for inbox and statement imports. Applies results oldest
  /// first so balances and Fuliza end on the latest message, and skips
  /// payment matching (those payments are history). Returns how many
  /// transactions were new.
  Future<int> ingestBatch(List<ParseResult> results) async {
    if (results.isEmpty) return 0;
    final ordered = [...results]..sort((a, b) => _timeOf(a).compareTo(_timeOf(b)));

    final latestBalance = <String, BalanceUpdate>{};
    final txs = <TransactionModel>[];
    for (final r in ordered) {
      if (r.balance != null) latestBalance[r.balance!.accountKey] = r.balance!;
      if (r.fuliza != null) await _loans.applyFuliza(r.fuliza!);
      if (r.cdsc != null) await _cdsc.insert(r.cdsc!);
      if (r.transaction != null) {
        txs.add(r.transaction!);
        await _accounts.ensureForSource(r.transaction!.source);
      }
    }
    for (final b in latestBalance.values) {
      await _accounts.applyBalance(b);
    }

    final held = await _accounts.heldInstitutionKeys();
    final prepared = <TransactionModel>[];
    for (final t in txs) {
      prepared.add(await _prepare(t, held));
    }
    final added = await _tx.insertTransactionsBatch(prepared);
    final sink = cloudSink;
    if (sink != null && prepared.isNotEmpty) {
      unawaited(sink(prepared).catchError((_) {}));
    }
    if (added > 0) _events.add(const IngestOutcome(isNew: true));
    return added;
  }

  Future<TransactionModel> _prepare(TransactionModel tx, Set<String> held) async {
    var out = tx;
    final learned = await _overrides.lookup(tx.counterparty);
    if (learned != null) {
      out = out.copyWith(category: learned);
    } else if (out.category == Categories.uncategorized) {
      out = out.copyWith(category: CategoryRules.categorize(out.counterparty));
    }
    return TransferDetector.apply(out, held);
  }

  static DateTime _timeOf(ParseResult r) =>
      r.transaction?.timestamp ?? r.balance?.at ?? r.fuliza?.at ?? r.cdsc?.at ?? DateTime(0);
}
