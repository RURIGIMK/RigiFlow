import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/providers.dart';
import '../ingestion/ingestion_pipeline.dart';
import '../ingestion/models/transaction_model.dart';
import '../ingestion/parsing/parse_result.dart';
import '../transactions/models/category.dart';

Future<void> showAddTransactionSheet(BuildContext context) =>
    showRFSheet<void>(context, builder: (_) => const AddTransactionSheet());

/// Records cash spending or income that never produces an SMS.
class AddTransactionSheet extends ConsumerStatefulWidget {
  const AddTransactionSheet({super.key});

  @override
  ConsumerState<AddTransactionSheet> createState() => _AddTransactionSheetState();
}

class _AddTransactionSheetState extends ConsumerState<AddTransactionSheet> {
  final _amount = TextEditingController();
  final _what = TextEditingController();
  bool _income = false;
  String _category = 'Food & Groceries';
  DateTime _when = DateTime.now();
  bool _saving = false;

  @override
  void dispose() {
    _amount.dispose();
    _what.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final amount = double.tryParse(_amount.text.replaceAll(',', ''));
    if (amount == null || amount <= 0) return;
    setState(() => _saving = true);
    final now = DateTime.now();
    final tx = TransactionModel(
      rawSms: '',
      amount: amount,
      direction: _income ? TransactionDirection.moneyIn : TransactionDirection.moneyOut,
      source: TransactionSource.manual,
      counterparty: _what.text.trim().isEmpty ? null : _what.text.trim(),
      category: _category,
      timestamp: DateTime(_when.year, _when.month, _when.day, now.hour, now.minute, now.second),
      origin: TransactionOrigin.manual,
      syncId: 'manual_${now.microsecondsSinceEpoch}',
    );
    await IngestionPipeline().ingest(ParseResult(transaction: tx), matchPayments: false);
    ref.bumpData();
    if (mounted) {
      Navigator.pop(context);
      showToast(context, 'Saved');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.rf;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.xxl),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Add a cash transaction', style: context.text.titleLarge),
        const Gap(Space.lg),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('Spent'), icon: Icon(Icons.north_east_rounded)),
            ButtonSegment(value: true, label: Text('Received'), icon: Icon(Icons.south_west_rounded)),
          ],
          selected: {_income},
          onSelectionChanged: (s) => setState(() {
            _income = s.first;
            _category = _income ? 'Salary & Income' : 'Food & Groceries';
          }),
        ),
        const Gap(Space.lg),
        TextField(
          controller: _amount,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
          style: RFTheme.money(28, color: c.textPrimary),
          decoration: const InputDecoration(prefixText: 'KES  ', hintText: '0'),
        ),
        const Gap(Space.md),
        TextField(
          controller: _what,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'What was it? (optional)'),
        ),
        const Gap(Space.md),
        Wrap(spacing: Space.sm, runSpacing: Space.sm, children: [
          for (final name in Categories.names.where((n) => n != Categories.uncategorized && n != Categories.transfers))
            ChoiceChip(
              avatar: Icon(CategoryVisual.of(name).icon, size: 16, color: CategoryVisual.of(name).color),
              label: Text(name),
              selected: _category == name,
              onSelected: (_) => setState(() => _category = name),
            ),
        ]),
        const Gap(Space.md),
        OutlinedButton.icon(
          onPressed: () async {
            final d = await showDatePicker(
              context: context,
              initialDate: _when,
              firstDate: DateTime(2015),
              lastDate: DateTime.now(),
            );
            if (d != null) setState(() => _when = d);
          },
          icon: const Icon(Icons.calendar_today_rounded, size: 18),
          label: Text(Fmt.dayLabel(_when)),
        ),
        const Gap(Space.xl),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Save'),
        ),
      ]),
    );
  }
}
