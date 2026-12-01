import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/providers.dart';
import '../transactions/models/category.dart';
import 'pay_models.dart';
import 'pay_repository.dart';

/// Opens the editor; pre-fills from a suggestion or an existing payee.
Future<void> showPayeeEditor(BuildContext context, {Payee? payee, PayeeSuggestion? suggestion, Bill? bill}) =>
    showRFSheet<void>(context, builder: (_) => PayeeEditor(payee: payee, suggestion: suggestion, bill: bill));

class PayeeEditor extends ConsumerStatefulWidget {
  final Payee? payee;
  final PayeeSuggestion? suggestion;
  final Bill? bill;
  const PayeeEditor({super.key, this.payee, this.suggestion, this.bill});

  @override
  ConsumerState<PayeeEditor> createState() => _PayeeEditorState();
}

class _PayeeEditorState extends ConsumerState<PayeeEditor> {
  final _form = GlobalKey<FormState>();
  late PayeeKind _kind = widget.payee?.kind ?? (widget.suggestion?.reference != null ? PayeeKind.paybill : PayeeKind.till);
  late final _name = TextEditingController(text: widget.payee?.name ?? _titleCase(widget.suggestion?.name));
  late final _number = TextEditingController(text: widget.payee?.number ?? '');
  late final _account = TextEditingController(text: widget.payee?.accountRef ?? widget.suggestion?.reference ?? '');
  late final _amount = TextEditingController(
      text: _fmt(widget.bill?.amount ?? widget.payee?.defaultAmount ?? widget.suggestion?.typicalAmount));
  late final _hint = TextEditingController(text: widget.payee?.matchHint ?? widget.suggestion?.name ?? '');
  late String? _category = widget.payee?.category ?? widget.suggestion?.category;
  late bool _isBill = widget.bill != null || (widget.suggestion?.looksMonthly ?? false);
  late int _dueDay = widget.bill?.dueDay ?? widget.suggestion?.typicalDay ?? 1;
  late Bill? _bill = widget.bill;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    // Editing a payee from the list: pick up its bill so toggling
    // "Monthly bill" edits it instead of adding a second one.
    if (_bill == null && widget.payee?.id != null) {
      PayRepository().getBills().then((bills) {
        final existing = bills.where((b) => b.payeeId == widget.payee!.id).firstOrNull;
        if (existing != null && mounted) {
          setState(() {
            _bill = existing;
            _isBill = true;
            _dueDay = existing.dueDay;
            if (_amount.text.isEmpty) _amount.text = _fmt(existing.amount);
          });
        }
      });
    }
  }

  static String _fmt(double? v) => v == null ? '' : v.toStringAsFixed(v % 1 == 0 ? 0 : 2);
  static String _titleCase(String? s) => s == null
      ? ''
      : s.toLowerCase().split(' ').map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1)).join(' ');

  @override
  void dispose() {
    for (final c in [_name, _number, _account, _amount, _hint]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    final repo = PayRepository();
    final amount = double.tryParse(_amount.text.replaceAll(',', ''));
    final payee = await repo.savePayee(Payee(
      id: widget.payee?.id,
      name: _name.text.trim(),
      kind: _kind,
      number: _number.text.trim(),
      accountRef: _kind == PayeeKind.paybill ? _account.text.trim() : null,
      category: _category,
      defaultAmount: amount,
      matchHint: _hint.text.trim().isEmpty ? null : _hint.text.trim(),
      favorite: widget.payee?.favorite ?? false,
      createdAt: widget.payee?.createdAt ?? DateTime.now(),
    ));
    if (_isBill && amount != null) {
      await repo.saveBill(Bill(
        id: _bill?.id,
        payeeId: payee.id!,
        amount: amount,
        dueDay: _dueDay,
        createdAt: _bill?.createdAt ?? DateTime.now(),
      ));
    } else if (!_isBill && _bill?.id != null) {
      await repo.deleteBill(_bill!.id!);
    }
    ref.bumpData();
    if (mounted) {
      Navigator.pop(context);
      showToast(context, widget.payee == null ? 'Payee saved' : 'Payee updated');
    }
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete payee?'),
        content: Text('${widget.payee!.name} and any bill for it will be removed. Past transactions stay.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    await PayRepository().deletePayee(widget.payee!.id!);
    ref.bumpData();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final digits = [FilteringTextInputFormatter.digitsOnly];
    return Form(
      key: _form,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.xxl),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text(widget.payee == null ? 'New payee' : 'Edit payee', style: context.text.titleLarge)),
            if (widget.payee != null)
              IconButton(tooltip: 'Delete payee', onPressed: _delete, icon: const Icon(Icons.delete_outline_rounded)),
          ]),
          const Gap(Space.lg),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SegmentedButton<PayeeKind>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: PayeeKind.paybill, label: Text('Paybill')),
                ButtonSegment(value: PayeeKind.till, label: Text('Till')),
                ButtonSegment(value: PayeeKind.pochi, label: Text('Pochi')),
                ButtonSegment(value: PayeeKind.phone, label: Text('Phone')),
              ],
              selected: {_kind},
              onSelectionChanged: (s) => setState(() => _kind = s.first),
            ),
          ),
          const Gap(Space.lg),
          TextFormField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Name'),
            validator: (v) => (v == null || v.trim().isEmpty) ? 'Give it a name' : null,
          ),
          const Gap(Space.md),
          TextFormField(
            controller: _number,
            keyboardType: TextInputType.phone,
            inputFormatters: digits,
            decoration: InputDecoration(labelText: _kind.numberLabel),
            validator: (v) {
              final s = v?.trim() ?? '';
              if (s.isEmpty) return 'Required';
              if ((_kind == PayeeKind.phone || _kind == PayeeKind.pochi) && !RegExp(r'^(0|254)?[17]\d{8}$').hasMatch(s)) {
                return 'Enter a Safaricom number like 0712345678';
              }
              if ((_kind == PayeeKind.paybill || _kind == PayeeKind.till) && (s.length < 5 || s.length > 7)) {
                return 'Business and till numbers have 5 to 7 digits';
              }
              return null;
            },
          ),
          if (_kind == PayeeKind.paybill) ...[
            const Gap(Space.md),
            TextFormField(controller: _account, decoration: const InputDecoration(labelText: 'Account number')),
          ],
          const Gap(Space.md),
          TextFormField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
            decoration: const InputDecoration(labelText: 'Usual amount (optional)', prefixText: 'KES  '),
          ),
          const Gap(Space.md),
          DropdownButtonFormField<String>(
            value: _category,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'File payments under'),
            items: [
              for (final n in Categories.names) DropdownMenuItem(value: n, child: Text(n)),
            ],
            onChanged: (v) => setState(() => _category = v),
          ),
          const Gap(Space.md),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Monthly bill'),
            subtitle: const Text('Remind me and track whether it\'s paid'),
            value: _isBill,
            onChanged: (v) => setState(() => _isBill = v),
          ),
          if (_isBill)
            Row(children: [
              Expanded(child: Text('Due on day', style: context.text.bodyLarge)),
              DropdownButton<int>(
                value: _dueDay,
                items: [for (var d = 1; d <= 31; d++) DropdownMenuItem(value: d, child: Text('$d'))],
                onChanged: (v) => setState(() => _dueDay = v ?? 1),
              ),
            ]),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text('Matching', style: context.text.titleSmall),
            subtitle: Text('How the confirmation SMS names this payee', style: context.text.bodySmall),
            children: [
              TextFormField(
                controller: _hint,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(labelText: 'Name in M-PESA SMS', hintText: 'e.g. KPLC PREPAID'),
              ),
              const Gap(Space.md),
            ],
          ),
          const Gap(Space.lg),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Save'),
          ),
        ]),
      ),
    );
  }
}
