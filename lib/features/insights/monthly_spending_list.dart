import 'package:flutter/material.dart';

import '../../core/design/design.dart';
import '../forecasting/models/forecast_result.dart';

/// Rows of month, spent (with a bar scaled to the biggest month) and
/// received. Shared by Home and Insights.
class MonthlySpendingList extends StatelessWidget {
  final List<MonthlySummary> months;
  const MonthlySpendingList({super.key, required this.months});

  @override
  Widget build(BuildContext context) {
    final c = context.rf;
    final maxOut = months.fold<double>(0, (m, s) => s.totalOut > m ? s.totalOut : m);
    final now = DateTime.now();
    return Column(children: [
      for (final m in months)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.sm),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Text(
                  m.monthStart.year == now.year && m.monthStart.month == now.month
                      ? '${Fmt.month(m.monthStart)} (so far)'
                      : Fmt.month(m.monthStart),
                  style: context.text.titleSmall,
                ),
              ),
              MoneyText(m.totalOut, size: 15),
            ]),
            const Gap(Space.xs),
            Meter(fraction: maxOut <= 0 ? 0 : m.totalOut / maxOut, color: c.expense, height: 6),
            const Gap(Space.xxs),
            Row(children: [
              Text('Received ', style: context.text.bodySmall),
              MoneyText(m.totalIn, size: 12, color: c.income),
            ]),
          ]),
        ),
    ]);
  }
}
