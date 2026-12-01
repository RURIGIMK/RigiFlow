import 'package:flutter/material.dart';

import '../../../features/ingestion/models/transaction_model.dart';
import '../format.dart';
import '../tokens.dart';
import 'category_visuals.dart';
import 'money_text.dart';

/// One transaction row: category badge, counterparty, meta line, amount.
/// Newly arrived rows glow briefly.
class TransactionTile extends StatelessWidget {
  final TransactionModel tx;
  final VoidCallback? onTap;
  final bool highlight;
  final bool showDate;

  const TransactionTile({super.key, required this.tx, this.onTap, this.highlight = false, this.showDate = false});

  @override
  Widget build(BuildContext context) {
    final c = context.rf;
    final visual = CategoryVisual.of(tx.category);
    final title = (tx.counterparty == null || tx.counterparty!.isEmpty)
        ? (tx.isIncome ? 'Money in' : 'Money out')
        : _titleCase(tx.counterparty!);
    final meta = [
      tx.category,
      tx.source.label,
      showDate ? Fmt.shortDate(tx.timestamp) : Fmt.time(tx.timestamp),
    ].join(' · ');

    return AnimatedContainer(
      duration: Motion.slow,
      color: highlight ? c.tint(c.brand, 0.08) : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.page, vertical: Space.md),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(color: c.tint(visual.color, 0.16), borderRadius: BorderRadius.circular(13)),
                child: Icon(visual.icon, color: visual.color, size: 21),
              ),
              const Gap(Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: context.text.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                    const Gap(Space.xxs),
                    Text(meta, style: context.text.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              const Gap(Space.md),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  MoneyText(
                    tx.signedAmount,
                    signed: true,
                    size: 15,
                    tone: tx.isIncome ? MoneyTone.income : MoneyTone.neutral,
                  ),
                  if (tx.fee != null && tx.fee! > 0) ...[
                    const Gap(Space.xxs),
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      Text('fee ', style: context.text.bodySmall),
                      MoneyText(tx.fee!, size: 11, weight: FontWeight.w500, color: c.textTertiary),
                    ]),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _titleCase(String s) {
    if (s != s.toUpperCase()) return s;
    return s
        .toLowerCase()
        .split(' ')
        .map((w) => w.isEmpty ? w : (w.length <= 3 && RegExp(r'^[a-z]+$').hasMatch(w) && const {'kcb', 'dtb', 'sha', 'kra', 'mmf', 'ncba', 'kplc'}.contains(w)
            ? w.toUpperCase()
            : w[0].toUpperCase() + w.substring(1)))
        .join(' ');
  }
}

/// Sticky-looking day header with the day's net total.
class DayHeader extends StatelessWidget {
  final DateTime day;
  final double net;
  const DayHeader({super.key, required this.day, required this.net});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.page, Space.lg, Space.page, Space.xs),
      child: Row(
        children: [
          Expanded(child: Text(Fmt.dayLabel(day).toUpperCase(), style: context.text.labelSmall)),
          MoneyText(net, signed: true, size: 12, weight: FontWeight.w600, color: context.rf.textTertiary),
        ],
      ),
    );
  }
}
