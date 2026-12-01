import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/providers.dart';
import 'pay_models.dart';
import 'pay_repository.dart';
import 'pay_sheet.dart';
import 'payee_editor.dart';

/// Payees, monthly bills and suggestions. Every payment is completed in
/// Safaricom's app; RigiFlow prepares it and records the result.
class PayScreen extends ConsumerWidget {
  const PayScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.rf;
    final payees = ref.watch(payeesProvider);
    final bills = ref.watch(billStatusesProvider).valueOrNull ?? const [];
    final suggestions = ref.watch(payeeSuggestionsProvider).valueOrNull ?? const [];

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showPayeeEditor(context),
        icon: const Icon(Icons.person_add_alt_1_rounded),
        label: const Text('New payee'),
      ),
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () async => ref.bumpData(),
          child: CustomScrollView(slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(Space.page, Space.lg, Space.page, 0),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Pay', style: context.text.headlineMedium),
                  const Gap(Space.xs),
                  Text('Pick who to pay. You confirm in M-PESA and RigiFlow logs it automatically.',
                      style: context.text.bodyMedium),
                ]),
              ),
            ),
            SliverToBoxAdapter(
              child: payees.when(
                loading: () => const SkeletonList(rows: 3),
                error: (e, _) => ErrorState(message: '$e'),
                data: (list) {
                  final favourites = list.where((p) => p.favorite).toList();
                  final top = (favourites.isNotEmpty ? favourites : list).take(8).toList();
                  if (list.isEmpty) return const SizedBox.shrink();
                  return Column(children: [
                    const SectionHeader('Quick pay'),
                    SizedBox(
                      height: 104,
                      child: ListView.separated(
                        padding: const EdgeInsets.symmetric(horizontal: Space.page),
                        scrollDirection: Axis.horizontal,
                        itemCount: top.length,
                        separatorBuilder: (_, __) => const Gap(Space.md),
                        itemBuilder: (_, i) => _PayeeBubble(payee: top[i]),
                      ),
                    ),
                  ]);
                },
              ),
            ),
            if (bills.isNotEmpty) ...[
              const SliverToBoxAdapter(child: SectionHeader('Monthly bills')),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.page),
                  child: RFCard(
                    padding: EdgeInsets.zero,
                    child: Column(children: [
                      for (var i = 0; i < bills.length; i++) ...[
                        _BillRow(status: bills[i]),
                        if (i < bills.length - 1) Divider(indent: 68, color: c.border),
                      ],
                    ]),
                  ),
                ),
              ),
            ],
            if (suggestions.isNotEmpty) ...[
              const SliverToBoxAdapter(child: SectionHeader('Suggested from your payments')),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 132,
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: Space.page),
                    scrollDirection: Axis.horizontal,
                    itemCount: suggestions.length,
                    separatorBuilder: (_, __) => const Gap(Space.md),
                    itemBuilder: (_, i) => _SuggestionCard(s: suggestions[i]),
                  ),
                ),
              ),
            ],
            SliverToBoxAdapter(
              child: SectionHeader('All payees', padding: const EdgeInsets.fromLTRB(Space.page, Space.xxl, Space.sm, Space.xs)),
            ),
            SliverToBoxAdapter(
              child: payees.maybeWhen(
                orElse: () => const SizedBox.shrink(),
                data: (list) => list.isEmpty
                    ? EmptyState(
                        icon: Icons.contacts_rounded,
                        title: 'No payees yet',
                        message: 'Save your landlord, KPLC, school or favourite till once and pay them in two taps.',
                        actionLabel: 'Add a payee',
                        onAction: () => showPayeeEditor(context),
                      )
                    : Column(children: [for (final p in list) _PayeeTile(payee: p)]),
              ),
            ),
            const SliverToBoxAdapter(child: Gap(120)),
          ]),
        ),
      ),
    );
  }
}

class _PayeeBubble extends StatelessWidget {
  final Payee payee;
  const _PayeeBubble({required this.payee});

  @override
  Widget build(BuildContext context) {
    final c = context.rf;
    final initials = payee.name.trim().split(RegExp(r'\s+')).take(2).map((w) => w.isEmpty ? '' : w[0]).join().toUpperCase();
    return Semantics(
      button: true,
      label: 'Pay ${payee.name}',
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.md),
        onTap: () => showPaySheet(context, payee: payee),
        child: SizedBox(
          width: 72,
          child: Column(children: [
            Container(
              width: 60,
              height: 60,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(colors: [c.tint(c.brand, 0.35), c.tint(c.savings, 0.3)]),
              ),
              child: Text(initials, style: context.text.titleMedium),
            ),
            const Gap(Space.sm),
            ExcludeSemantics(
              child: Text(payee.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.labelMedium),
            ),
          ]),
        ),
      ),
    );
  }
}

class _BillRow extends ConsumerWidget {
  final BillStatus status;
  const _BillRow({required this.status});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.rf;
    final now = DateTime.now();
    final (color, label) = switch (status.state) {
      BillState.paid => (c.income, 'Paid ${status.paidAt == null ? '' : Fmt.shortDate(status.paidAt!)}'),
      BillState.overdue => (c.danger, 'Overdue'),
      BillState.dueSoon => (c.warning, 'Due ${Fmt.relativeDays(status.daysUntilDue(now))}'),
      BillState.upcoming => (c.textTertiary, 'Due ${Fmt.shortDate(status.dueDate)}'),
    };
    return InkWell(
      onTap: () => showPayeeEditor(context, payee: status.payee, bill: status.bill),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.md),
        child: Row(children: [
          IconBadge(payeeKindIcon(status.payee.kind), color: color, size: 38),
          const Gap(Space.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(status.payee.name, style: context.text.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
              const Gap(Space.xxs),
              StatusPill(label, color: color),
            ]),
          ),
          MoneyText(status.bill.amount, size: 14),
          const Gap(Space.sm),
          if (status.state != BillState.paid)
            FilledButton(
              onPressed: () => showPaySheet(context, payee: status.payee, bill: status.bill),
              style: FilledButton.styleFrom(minimumSize: const Size(56, 36), padding: const EdgeInsets.symmetric(horizontal: 14)),
              child: const Text('Pay'),
            )
          else
            Icon(Icons.check_circle_rounded, color: c.income),
        ]),
      ),
    );
  }
}

class _SuggestionCard extends StatelessWidget {
  final PayeeSuggestion s;
  const _SuggestionCard({required this.s});

  @override
  Widget build(BuildContext context) {
    final c = context.rf;
    return SizedBox(
      width: 210,
      child: RFCard(
        onTap: () => showPayeeEditor(context, suggestion: s),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            IconBadge(CategoryVisual.of(s.category).icon, color: CategoryVisual.of(s.category).color, size: 32),
            const Spacer(),
            if (s.looksMonthly) StatusPill('Monthly', color: c.info),
          ]),
          const Gap(Space.sm),
          Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.titleSmall),
          const Gap(Space.xxs),
          Text(
            s.looksMonthly && s.typicalDay != null
                ? 'About ${Fmt.kes(s.typicalAmount)} around the ${_ordinal(s.typicalDay!)}'
                : 'Paid ${s.count} times, usually ${Fmt.kes(s.typicalAmount)}',
            style: context.text.bodySmall,
            maxLines: 2,
          ),
        ]),
      ),
    );
  }

  static String _ordinal(int d) {
    if (d >= 11 && d <= 13) return '${d}th';
    return switch (d % 10) { 1 => '${d}st', 2 => '${d}nd', 3 => '${d}rd', _ => '${d}th' };
  }
}

class _PayeeTile extends ConsumerWidget {
  final Payee payee;
  const _PayeeTile({required this.payee});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.rf;
    return ListTile(
      onTap: () => showPaySheet(context, payee: payee),
      onLongPress: () => showPayeeEditor(context, payee: payee),
      leading: IconBadge(payeeKindIcon(payee.kind), color: c.brand, size: 40),
      title: Text(payee.name),
      subtitle: Text('${payee.kind.label} · ${payee.number}${payee.accountRef == null ? '' : ' · ${payee.accountRef}'}'),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
          tooltip: payee.favorite ? 'Remove from quick pay' : 'Add to quick pay',
          icon: Icon(payee.favorite ? Icons.star_rounded : Icons.star_outline_rounded,
              color: payee.favorite ? c.warning : c.textTertiary),
          onPressed: () async {
            await PayRepository().savePayee(payee.copyWith(favorite: !payee.favorite));
            ref.bumpData();
          },
        ),
        IconButton(
          tooltip: 'Edit',
          icon: const Icon(Icons.more_horiz_rounded),
          onPressed: () => showPayeeEditor(context, payee: payee),
        ),
      ]),
    );
  }
}
