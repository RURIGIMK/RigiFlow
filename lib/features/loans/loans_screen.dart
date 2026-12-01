import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/providers.dart';
import '../wealth/editors.dart';
import 'loans_repository.dart';

/// Everything you owe. Fuliza updates itself from M-PESA SMS; HELB,
/// SACCO, bank and app loans are added by hand.
class LoansScreen extends ConsumerWidget {
  const LoansScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.rf;
    final loans = ref.watch(loansProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Debts')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showLoanEditor(context),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add loan'),
      ),
      body: AsyncView<List<Loan>>(
        value: loans,
        onRetry: ref.bumpData,
        data: (list) {
          if (list.isEmpty) {
            return const EmptyState(
              icon: Icons.verified_rounded,
              title: 'Debt free',
              message: 'Fuliza shows up here automatically when you use it. Add HELB, SACCO or app loans to see the full picture.',
            );
          }
          final total = list.fold<double>(0, (s, l) => s + l.outstanding);
          final fees = list.fold<double>(0, (s, l) => s + l.feesPaid);
          return ListView(padding: const EdgeInsets.only(bottom: Space.xxxl * 2), children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.page, Space.sm, Space.page, 0),
              child: RFCard(
                padding: const EdgeInsets.all(Space.xl),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('TOTAL OWED', style: context.text.labelSmall),
                      const Gap(Space.xs),
                      AnimatedMoney(total, size: 30, color: total > 0 ? c.expense : null),
                    ]),
                  ),
                  if (fees > 0)
                    Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Text('Fees paid', style: context.text.bodySmall),
                      MoneyText(fees, size: 15, color: c.warning),
                    ]),
                ]),
              ),
            ),
            const SectionHeader('Loans'),
            RFGroup(children: [for (final l in list) _LoanRow(loan: l)]),
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.page, Space.lg, Space.page, 0),
              child: Text(
                'Fuliza access fees are counted from your M-PESA messages. Paying it off early is the cheapest way to borrow less.',
                style: context.text.bodySmall,
              ),
            ),
          ]);
        },
      ),
    );
  }
}

class _LoanRow extends StatelessWidget {
  final Loan loan;
  const _LoanRow({required this.loan});

  @override
  Widget build(BuildContext context) {
    final c = context.rf;
    final due = loan.dueDate;
    final daysLeft = due == null ? null : DateTime(due.year, due.month, due.day).difference(DateUtils.dateOnly(DateTime.now())).inDays;
    final parts = <String>[
      if (loan.isFuliza) 'Auto-tracked',
      if (due != null) 'Due ${Fmt.shortDate(due)} (${Fmt.relativeDays(daysLeft!)})',
      if (loan.principal != null && loan.principal! > 0) '${Fmt.percent(1 - loan.outstanding / loan.principal!)} repaid',
    ];
    return ListTile(
      onTap: () => showLoanEditor(context, loan: loan),
      leading: IconBadge(loan.isFuliza ? Icons.bolt_rounded : Icons.account_balance_rounded,
          color: (daysLeft != null && daysLeft < 3 && loan.outstanding > 0) ? c.danger : c.expense, size: 36),
      title: Text(loan.lender),
      subtitle: parts.isEmpty ? null : Text(parts.join(' · ')),
      trailing: MoneyText(loan.outstanding, size: 15),
    );
  }
}
