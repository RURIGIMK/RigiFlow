import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/providers.dart';
import '../../core/settings/app_settings.dart';
import '../ingestion/models/transaction_model.dart';
import '../sync/firestore_sync_service.dart';
import '../transactions/categorization/category_overrides.dart';
import '../transactions/database/transaction_db.dart';
import '../transactions/models/category.dart';

Future<void> showTransactionDetail(BuildContext context, TransactionModel tx) =>
    showRFSheet<void>(context, builder: (_) => TransactionDetailSheet(tx: tx));

/// Full detail for one transaction, with re-categorisation that can be
/// remembered for that counterparty.
class TransactionDetailSheet extends ConsumerStatefulWidget {
  final TransactionModel tx;
  const TransactionDetailSheet({super.key, required this.tx});

  @override
  ConsumerState<TransactionDetailSheet> createState() => _TransactionDetailSheetState();
}

class _TransactionDetailSheetState extends ConsumerState<TransactionDetailSheet> {
  late String _category = widget.tx.category;
  bool _showRaw = false;

  Future<void> _changeCategory() async {
    final c = context.rf;
    final picked = await showRFSheet<String>(
      context,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        builder: (ctx, scroll) => ListView(controller: scroll, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.md),
            child: Text('Category', style: ctx.text.titleLarge),
          ),
          for (final name in Categories.names)
            ListTile(
              leading: IconBadge(CategoryVisual.of(name).icon, color: CategoryVisual.of(name).color, size: 34),
              title: Text(name),
              trailing: name == _category ? Icon(Icons.check_rounded, color: c.brand) : null,
              onTap: () => Navigator.pop(ctx, name),
            ),
        ]),
      ),
    );
    if (picked == null || picked == _category || widget.tx.id == null) return;

    await TransactionDatabase().updateCategory(widget.tx.id!, picked);
    if (ref.read(settingsProvider).isHost) {
      FirestoreSyncService().updateCategory(widget.tx, picked);
    }
    setState(() => _category = picked);
    ref.bumpData();

    final cp = widget.tx.counterparty;
    if (cp == null || cp.isEmpty || !mounted) return;
    final always = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Always use this category?'),
        content: Text('Put past and future payments with "$cp" under $picked.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Just this one')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Always')),
        ],
      ),
    );
    if (always == true) {
      await CategoryOverrides().remember(cp, picked);
      final n = await CategoryOverrides().applyToHistory(cp, picked);
      ref.bumpData();
      if (mounted) showToast(context, 'Updated $n transactions');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.rf;
    final tx = widget.tx;
    final visual = CategoryVisual.of(_category);

    Widget row(String label, String value, {bool copy = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.sm),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 110, child: Text(label, style: context.text.bodyMedium)),
            Expanded(child: SelectableText(value, style: context.text.bodyLarge)),
            if (copy)
              IconButton(
                tooltip: 'Copy',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.copy_rounded, size: 18),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: value));
                  showToast(context, 'Copied');
                },
              ),
          ]),
        );

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.xxl),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Center(child: IconBadge(visual.icon, color: visual.color, size: 56)),
        const Gap(Space.md),
        Center(
          child: Text(
            tx.counterparty ?? (tx.isIncome ? 'Money in' : 'Money out'),
            style: context.text.titleLarge,
            textAlign: TextAlign.center,
          ),
        ),
        const Gap(Space.xs),
        Center(
          child: MoneyText(tx.signedAmount,
              signed: true, cents: true, size: 32, weight: FontWeight.w700, tone: tx.isIncome ? MoneyTone.income : MoneyTone.neutral),
        ),
        const Gap(Space.xs),
        Center(child: Text('${Fmt.dayLabel(tx.timestamp)}, ${Fmt.time(tx.timestamp)}', style: context.text.bodyMedium)),
        const Gap(Space.xl),
        RFCard(
          padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.sm),
          child: Column(children: [
            InkWell(
              onTap: _changeCategory,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.sm),
                child: Row(children: [
                  SizedBox(width: 110, child: Text('Category', style: context.text.bodyMedium)),
                  Expanded(child: Text(_category, style: context.text.bodyLarge?.copyWith(color: c.brand))),
                  Icon(Icons.edit_rounded, size: 18, color: c.brand),
                ]),
              ),
            ),
            row('Account', tx.source.label),
            if (tx.transactionCode != null) row('Code', tx.transactionCode!, copy: true),
            if (tx.reference != null) row('Reference', tx.reference!, copy: true),
            if (tx.fee != null) row('Fee', Fmt.kes(tx.fee!, cents: true)),
            if (tx.balanceAfter != null) row('Balance after', Fmt.kes(tx.balanceAfter!, cents: true)),
            row('Added from', switch (tx.origin) {
              TransactionOrigin.sms => 'SMS',
              TransactionOrigin.statement => 'Statement import',
              TransactionOrigin.sync => 'Synced from your phone',
              TransactionOrigin.manual => 'Added by you',
            }),
          ]),
        ),
        if (tx.rawSms.isNotEmpty) ...[
          const Gap(Space.md),
          TextButton.icon(
            onPressed: () => setState(() => _showRaw = !_showRaw),
            icon: Icon(_showRaw ? Icons.expand_less_rounded : Icons.expand_more_rounded),
            label: Text(_showRaw ? 'Hide original message' : 'Show original message'),
          ),
          if (_showRaw)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(Space.lg),
              decoration: BoxDecoration(color: c.surfaceHigh, borderRadius: BorderRadius.circular(Radii.md)),
              child: SelectableText(tx.rawSms, style: context.text.bodySmall?.copyWith(height: 1.5)),
            ),
        ],
      ]),
    );
  }
}
