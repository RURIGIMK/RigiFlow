import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/providers.dart';
import '../accounts/accounts_repository.dart';
import '../goals/goals_repository.dart';
import '../loans/loans_repository.dart';
import '../portfolio/database/portfolio_db.dart';
import '../portfolio/models/holding.dart';

final _money = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))];
double? _num(String s) => double.tryParse(s.replaceAll(',', '').trim());
String _fmt(double? v) => v == null ? '' : v.toStringAsFixed(v % 1 == 0 ? 0 : 2);

/// Shared frame for the small editors on the Wealth tab.
class _EditorFrame extends StatelessWidget {
  final String title;
  final List<Widget> children;
  final VoidCallback onSave;
  final VoidCallback? onDelete;
  const _EditorFrame({required this.title, required this.children, required this.onSave, this.onDelete});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.xxl),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(title, style: context.text.titleLarge)),
          if (onDelete != null) IconButton(tooltip: 'Delete', onPressed: onDelete, icon: const Icon(Icons.delete_outline_rounded)),
        ]),
        const Gap(Space.lg),
        ...children,
        const Gap(Space.xl),
        FilledButton(onPressed: onSave, child: const Text('Save')),
      ]),
    );
  }
}

Future<bool> _confirmDelete(BuildContext context, String what) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete $what?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    ) ??
    false;

// ---------------- accounts ----------------

Future<void> showAccountEditor(BuildContext context, {Account? account}) =>
    showRFSheet<void>(context, builder: (_) => AccountEditor(account: account));

class AccountEditor extends ConsumerStatefulWidget {
  final Account? account;
  const AccountEditor({super.key, this.account});
  @override
  ConsumerState<AccountEditor> createState() => _AccountEditorState();
}

class _AccountEditorState extends ConsumerState<AccountEditor> {
  late final _name = TextEditingController(text: widget.account?.name ?? '');
  late final _balance = TextEditingController(text: _fmt(widget.account?.balance));
  late AccountType _type = widget.account?.type ?? AccountType.sacco;
  late bool _include = widget.account?.includeInNetWorth ?? true;

  @override
  void dispose() {
    _name.dispose();
    _balance.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) return;
    final a = widget.account;
    final balance = _num(_balance.text);
    await AccountsRepository().upsert(Account(
      key: a?.key ?? 'manual_${DateTime.now().microsecondsSinceEpoch}',
      name: _name.text.trim(),
      type: _type,
      institution: a?.institution,
      balance: balance,
      balanceUpdatedAt: balance != a?.balance ? DateTime.now() : a?.balanceUpdatedAt,
      includeInNetWorth: _include,
      isManual: a?.isManual ?? true,
      createdAt: a?.createdAt ?? DateTime.now(),
    ));
    ref.bumpData();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.account;
    final smsBacked = a != null && !a.isManual;
    return _EditorFrame(
      title: a == null ? 'Add account' : 'Edit account',
      onSave: _save,
      onDelete: a == null
          ? null
          : () async {
              if (!await _confirmDelete(context, a.name)) return;
              await AccountsRepository().delete(a.key);
              ref.bumpData();
              if (context.mounted) Navigator.pop(context);
            },
      children: [
        TextField(controller: _name, decoration: const InputDecoration(labelText: 'Name'), textCapitalization: TextCapitalization.words),
        const Gap(Space.md),
        if (!smsBacked) ...[
          DropdownButtonFormField<AccountType>(
            value: _type,
            decoration: const InputDecoration(labelText: 'Type'),
            items: [for (final t in AccountType.values) DropdownMenuItem(value: t, child: Text(t.label))],
            onChanged: (v) => setState(() => _type = v ?? _type),
          ),
          const Gap(Space.md),
        ],
        TextField(
          controller: _balance,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: _money,
          decoration: InputDecoration(
            labelText: 'Balance',
            prefixText: 'KES  ',
            helperText: smsBacked ? 'Updates automatically from SMS. Set it here to correct it.' : null,
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Count in net worth'),
          value: _include,
          onChanged: (v) => setState(() => _include = v),
        ),
      ],
    );
  }
}

// ---------------- holdings ----------------

Future<void> showHoldingEditor(BuildContext context, {Holding? holding, String? ticker, double? shares}) =>
    showRFSheet<void>(context, builder: (_) => HoldingEditor(holding: holding, ticker: ticker, shares: shares));

class HoldingEditor extends ConsumerStatefulWidget {
  final Holding? holding;
  final String? ticker;
  final double? shares;
  const HoldingEditor({super.key, this.holding, this.ticker, this.shares});
  @override
  ConsumerState<HoldingEditor> createState() => _HoldingEditorState();
}

class _HoldingEditorState extends ConsumerState<HoldingEditor> {
  late final _ticker = TextEditingController(text: widget.holding?.tickerSymbol ?? widget.ticker ?? '');
  late final _company = TextEditingController(text: widget.holding?.companyName ?? '');
  late final _shares = TextEditingController(text: _fmt(widget.holding?.sharesOwned ?? widget.shares));
  late final _price = TextEditingController(text: _fmt(widget.holding?.purchasePricePerShare));

  @override
  void dispose() {
    for (final c in [_ticker, _company, _shares, _price]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final shares = _num(_shares.text);
    if (_ticker.text.trim().isEmpty || shares == null) return;
    final db = PortfolioDatabase();
    final h = widget.holding;
    if (h?.id != null) await db.deleteHolding(h!.id!);
    await db.addHolding(Holding(
      tickerSymbol: _ticker.text.trim().toUpperCase(),
      companyName: _company.text.trim().isEmpty ? _ticker.text.trim().toUpperCase() : _company.text.trim(),
      sharesOwned: shares,
      purchasePricePerShare: _num(_price.text),
      addedAt: h?.addedAt ?? DateTime.now(),
    ));
    ref.bumpData();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final h = widget.holding;
    return _EditorFrame(
      title: h == null ? 'Add NSE holding' : 'Edit holding',
      onSave: _save,
      onDelete: h == null
          ? null
          : () async {
              if (!await _confirmDelete(context, h.tickerSymbol)) return;
              await PortfolioDatabase().deleteHolding(h.id!);
              ref.bumpData();
              if (context.mounted) Navigator.pop(context);
            },
      children: [
        TextField(
          controller: _ticker,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(labelText: 'Ticker', hintText: 'SCOM, EQTY, KCB, EABL'),
        ),
        const Gap(Space.md),
        TextField(controller: _company, decoration: const InputDecoration(labelText: 'Company (optional)')),
        const Gap(Space.md),
        TextField(
          controller: _shares,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: _money,
          decoration: const InputDecoration(labelText: 'Shares'),
        ),
        const Gap(Space.md),
        TextField(
          controller: _price,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: _money,
          decoration: const InputDecoration(labelText: 'Average buy price (optional)', prefixText: 'KES  '),
        ),
      ],
    );
  }
}

// ---------------- goals ----------------

Future<void> showGoalEditor(BuildContext context, {Goal? goal}) =>
    showRFSheet<void>(context, builder: (_) => GoalEditor(goal: goal));

class GoalEditor extends ConsumerStatefulWidget {
  final Goal? goal;
  const GoalEditor({super.key, this.goal});
  @override
  ConsumerState<GoalEditor> createState() => _GoalEditorState();
}

class _GoalEditorState extends ConsumerState<GoalEditor> {
  late final _name = TextEditingController(text: widget.goal?.name ?? '');
  late final _target = TextEditingController(text: _fmt(widget.goal?.target));
  late final _saved = TextEditingController(text: _fmt(widget.goal?.saved));
  late DateTime? _date = widget.goal?.targetDate;
  late String? _account = widget.goal?.accountKey;

  @override
  void dispose() {
    _name.dispose();
    _target.dispose();
    _saved.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final target = _num(_target.text);
    if (_name.text.trim().isEmpty || target == null || target <= 0) return;
    final g = widget.goal;
    await GoalsRepository().save(Goal(
      id: g?.id,
      name: _name.text.trim(),
      target: target,
      saved: _num(_saved.text) ?? 0,
      targetDate: _date,
      accountKey: _account,
      createdAt: g?.createdAt ?? DateTime.now(),
    ));
    ref.bumpData();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(accountsProvider).valueOrNull ?? const <Account>[];
    final g = widget.goal;
    return _EditorFrame(
      title: g == null ? 'New goal' : 'Edit goal',
      onSave: _save,
      onDelete: g == null
          ? null
          : () async {
              if (!await _confirmDelete(context, g.name)) return;
              await GoalsRepository().delete(g.id!);
              ref.bumpData();
              if (context.mounted) Navigator.pop(context);
            },
      children: [
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Goal', hintText: 'Emergency fund, School fees January'),
        ),
        const Gap(Space.md),
        TextField(
          controller: _target,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: _money,
          decoration: const InputDecoration(labelText: 'Target', prefixText: 'KES  '),
        ),
        const Gap(Space.md),
        DropdownButtonFormField<String?>(
          value: accounts.any((a) => a.key == _account) ? _account : null,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Track with', helperText: 'Link an account (e.g. an MMF) to follow its balance'),
          items: [
            const DropdownMenuItem<String?>(value: null, child: Text('Manual top-ups')),
            for (final a in accounts) DropdownMenuItem<String?>(value: a.key, child: Text(a.name)),
          ],
          onChanged: (v) => setState(() => _account = v),
        ),
        if (_account == null) ...[
          const Gap(Space.md),
          TextField(
            controller: _saved,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: _money,
            decoration: const InputDecoration(labelText: 'Saved so far', prefixText: 'KES  '),
          ),
        ],
        const Gap(Space.md),
        OutlinedButton.icon(
          onPressed: () async {
            final now = DateTime.now();
            final d = await showDatePicker(
              context: context,
              initialDate: _date ?? DateTime(now.year, now.month + 6, now.day),
              firstDate: now,
              lastDate: DateTime(now.year + 30),
            );
            if (d != null) setState(() => _date = d);
          },
          icon: const Icon(Icons.flag_rounded, size: 18),
          label: Text(_date == null ? 'Add a target date' : 'By ${Fmt.shortDate(_date!)} ${_date!.year}'),
        ),
      ],
    );
  }
}

// ---------------- loans ----------------

Future<void> showLoanEditor(BuildContext context, {Loan? loan}) =>
    showRFSheet<void>(context, builder: (_) => LoanEditor(loan: loan));

class LoanEditor extends ConsumerStatefulWidget {
  final Loan? loan;
  const LoanEditor({super.key, this.loan});
  @override
  ConsumerState<LoanEditor> createState() => _LoanEditorState();
}

class _LoanEditorState extends ConsumerState<LoanEditor> {
  late final _lender = TextEditingController(text: widget.loan?.lender ?? '');
  late final _principal = TextEditingController(text: _fmt(widget.loan?.principal));
  late final _outstanding = TextEditingController(text: _fmt(widget.loan?.outstanding));
  late final _note = TextEditingController(text: widget.loan?.note ?? '');
  late DateTime? _due = widget.loan?.dueDate;

  @override
  void dispose() {
    for (final c in [_lender, _principal, _outstanding, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final outstanding = _num(_outstanding.text);
    if (_lender.text.trim().isEmpty || outstanding == null) return;
    final l = widget.loan;
    await LoansRepository().save(Loan(
      id: l?.id,
      lenderKey: l?.lenderKey,
      lender: _lender.text.trim(),
      kind: l?.kind ?? 'manual',
      principal: _num(_principal.text),
      outstanding: outstanding,
      dueDate: _due,
      feesPaid: l?.feesPaid ?? 0,
      note: _note.text.trim().isEmpty ? null : _note.text.trim(),
      updatedAt: DateTime.now(),
    ));
    ref.bumpData();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.loan;
    return _EditorFrame(
      title: l == null ? 'Add a loan' : 'Edit loan',
      onSave: _save,
      onDelete: l == null
          ? null
          : () async {
              if (!await _confirmDelete(context, l.lender)) return;
              await LoansRepository().delete(l.id!);
              ref.bumpData();
              if (context.mounted) Navigator.pop(context);
            },
      children: [
        TextField(
          controller: _lender,
          enabled: !(l?.isFuliza ?? false),
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Lender', hintText: 'HELB, SACCO, KCB M-PESA, Tala'),
        ),
        const Gap(Space.md),
        TextField(
          controller: _principal,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: _money,
          decoration: const InputDecoration(labelText: 'Borrowed (optional)', prefixText: 'KES  '),
        ),
        const Gap(Space.md),
        TextField(
          controller: _outstanding,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: _money,
          decoration: const InputDecoration(labelText: 'Still owed', prefixText: 'KES  '),
        ),
        const Gap(Space.md),
        TextField(controller: _note, decoration: const InputDecoration(labelText: 'Note (rate, terms)')),
        const Gap(Space.md),
        OutlinedButton.icon(
          onPressed: () async {
            final now = DateTime.now();
            final d = await showDatePicker(
              context: context,
              initialDate: _due ?? now,
              firstDate: DateTime(now.year - 1),
              lastDate: DateTime(now.year + 30),
            );
            if (d != null) setState(() => _due = d);
          },
          icon: const Icon(Icons.event_rounded, size: 18),
          label: Text(_due == null ? 'Add a due date' : 'Due ${Fmt.shortDate(_due!)} ${_due!.year}'),
        ),
      ],
    );
  }
}
