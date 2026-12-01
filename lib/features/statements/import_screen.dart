import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

import '../../core/design/design.dart';
import '../../core/providers.dart';
import '../../core/settings/app_settings.dart';
import '../ingestion/ingestion_pipeline.dart';
import '../ingestion/models/transaction_model.dart';
import '../ingestion/parsing/parse_result.dart';
import '../ingestion/sms_listener_service.dart';
import 'statement_parsers.dart';

/// Backfills history the SMS listener never saw: an M-PESA statement PDF,
/// a bank CSV export, or a fresh scan of this phone's inbox. Everything
/// is de-duplicated against what's already there.
class ImportScreen extends ConsumerStatefulWidget {
  const ImportScreen({super.key});

  @override
  ConsumerState<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends ConsumerState<ImportScreen> {
  bool _busy = false;
  String? _status;

  Future<void> _run(Future<List<ParseResult>> Function() parse, String label) async {
    setState(() {
      _busy = true;
      _status = 'Reading $label…';
    });
    try {
      final results = await parse();
      final found = results.where((r) => r.transaction != null).length;
      if (found == 0) {
        setState(() => _status = 'No transactions found in that file. Check it\'s the right format.');
        return;
      }
      setState(() => _status = 'Saving $found transactions…');
      final added = await IngestionPipeline().ingestBatch(results);
      ref.bumpData();
      setState(() => _status = 'Done: $added new, ${found - added} already in RigiFlow.');
    } catch (e) {
      setState(() => _status = 'Import failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<Uint8List?> _pick(List<String> extensions) async {
    final res = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: extensions, withData: true);
    return res?.files.single.bytes;
  }

  Future<void> _importMpesaPdf() async {
    final bytes = await _pick(['pdf']);
    if (bytes == null || !mounted) return;
    final password = await _askPassword();
    if (password == null) return;
    await _run(() async {
      final PdfDocument doc;
      try {
        doc = PdfDocument(inputBytes: bytes, password: password.isEmpty ? null : password);
      } catch (_) {
        throw 'Couldn\'t open the PDF. M-PESA statements are locked with the code sent to you by SMS.';
      }
      try {
        return StatementParsers.mpesaStatementText(PdfTextExtractor(doc).extractText());
      } finally {
        doc.dispose();
      }
    }, 'M-PESA statement');
  }

  Future<void> _importBankCsv() async {
    final source = await showRFSheet<TransactionSource>(
      context,
      builder: (ctx) => ListView(shrinkWrap: true, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.md),
          child: Text('Which bank is this from?', style: ctx.text.titleLarge),
        ),
        for (final s in TransactionSource.values.where((s) => s.isBank))
          ListTile(title: Text(s.label), onTap: () => Navigator.pop(ctx, s)),
      ]),
    );
    if (source == null) return;
    final bytes = await _pick(['csv', 'txt']);
    if (bytes == null) return;
    await _run(() async => StatementParsers.bankCsv(utf8.decode(bytes, allowMalformed: true), source: source),
        '${source.label} statement');
  }

  Future<void> _rescanInbox() async {
    setState(() {
      _busy = true;
      _status = 'Scanning your SMS inbox…';
    });
    try {
      final perm = await SmsListenerService().requestPermissions();
      if (perm != SmsPermissionState.granted) {
        setState(() => _status = 'SMS permission is needed to scan the inbox.');
        return;
      }
      final added = await SmsListenerService().importExistingInbox(onProgress: (p) {
        if (mounted) setState(() => _status = 'Scanned ${p.scanned} of ${p.total} messages, ${p.matched} financial…');
      });
      ref.read(settingsProvider.notifier).markInboxImported();
      ref.bumpData();
      setState(() => _status = 'Done: $added new transactions.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _askPassword() {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Statement password'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Safaricom sends the PDF password by SMS when you request a statement. Leave empty if it isn\'t locked.',
              style: ctx.text.bodyMedium),
          const Gap(Space.md),
          TextField(controller: controller, obscureText: true, autofocus: true, decoration: const InputDecoration(labelText: 'Password')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, controller.text), child: const Text('Open')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.rf;
    final isHost = ref.watch(settingsProvider.select((s) => s.isHost));
    return Scaffold(
      appBar: AppBar(title: const Text('Import')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: Space.xxxl),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.md),
            child: Text('Fill in history from before RigiFlow was installed, or from accounts that don\'t send SMS. '
                'Files are read on this phone and never uploaded.', style: context.text.bodyMedium),
          ),
          _ImportOption(
            icon: Icons.picture_as_pdf_rounded,
            color: c.income,
            title: 'M-PESA statement (PDF)',
            body: 'In the M-PESA app: Statements → Request full statement. Up to 12 months at a time.',
            onTap: _busy ? null : _importMpesaPdf,
          ),
          _ImportOption(
            icon: Icons.table_chart_rounded,
            color: c.info,
            title: 'Bank statement (CSV)',
            body: 'Export as CSV from Equity, KCB, Co-op, NCBA, Stanbic or any bank\'s internet banking.',
            onTap: _busy ? null : _importBankCsv,
          ),
          if (isHost)
            _ImportOption(
              icon: Icons.sms_rounded,
              color: c.warning,
              title: 'Rescan SMS inbox',
              body: 'Picks up messages from banks RigiFlow has learned to read since your first scan.',
              onTap: _busy ? null : _rescanInbox,
            ),
          if (_status != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.page, Space.lg, Space.page, 0),
              child: RFCard(
                color: c.surfaceHigh,
                child: Row(children: [
                  if (_busy)
                    const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  else
                    Icon(Icons.info_outline_rounded, color: c.brand),
                  const Gap(Space.md),
                  Expanded(child: Text(_status!, style: context.text.bodyMedium)),
                ]),
              ),
            ),
        ],
      ),
    );
  }
}

class _ImportOption extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String body;
  final VoidCallback? onTap;
  const _ImportOption({required this.icon, required this.color, required this.title, required this.body, this.onTap});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.page, Space.md, Space.page, 0),
      child: RFCard(
        onTap: onTap,
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          IconBadge(icon, color: color, size: 44),
          const Gap(Space.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: context.text.titleSmall),
              const Gap(Space.xxs),
              Text(body, style: context.text.bodySmall),
            ]),
          ),
          Icon(Icons.chevron_right_rounded, color: context.rf.textTertiary),
        ]),
      ),
    );
  }
}
