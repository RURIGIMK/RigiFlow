import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/providers.dart';
import '../../core/settings/app_settings.dart';
import '../activity/transaction_detail_sheet.dart';
import '../ai_agent/ask_screen.dart';
import '../auth/auth_gate.dart';
import '../budgets/budgets_repository.dart';
import '../budgets/budgets_screen.dart';
import '../forecasting/models/forecast_result.dart';
import '../insights/monthly_spending_list.dart';
import '../settings/settings_screen.dart';
import '../shell/app_shell.dart';

/// Home answers: how much have I spent this month, where will I end up,
/// and how does that compare with previous months.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () async => ref.bumpData(),
          child: CustomScrollView(
            slivers: [
              const SliverToBoxAdapter(child: _Header()),
              const SliverToBoxAdapter(child: _ThisMonth()),
              const SliverToBoxAdapter(child: _Alerts()),
              const SliverToBoxAdapter(child: _MonthlySpending()),
              const SliverToBoxAdapter(child: _BudgetsPeek()),
              const SliverToBoxAdapter(child: _RecentActivity()),
              const SliverToBoxAdapter(child: Gap(Space.xxxl)),
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends ConsumerWidget {
  const _Header();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.rf;
    final user = ref.watch(authStateProvider).valueOrNull;
    final first = (user?.displayName?.trim().isNotEmpty ?? false) ? user!.displayName!.trim().split(' ').first : null;
    final hidden = ref.watch(hideAmountsProvider);
    final isViewer = ref.watch(settingsProvider.select((s) => s.isViewer));

    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.page, Space.lg, Space.md, Space.sm),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(Fmt.greeting(DateTime.now()), style: context.text.bodyMedium),
                const Gap(Space.xxs),
                Text(first ?? 'Welcome', style: context.text.headlineMedium),
                if (isViewer) ...[
                  const Gap(Space.xs),
                  StatusPill('Viewing synced data', color: c.info, icon: Icons.visibility_rounded),
                ],
              ],
            ),
          ),
          IconButton(
            tooltip: 'Ask RigiFlow',
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AskScreen())),
            icon: const Icon(Icons.auto_awesome_rounded),
          ),
          IconButton(
            tooltip: hidden ? 'Show amounts' : 'Hide amounts',
            onPressed: () => ref.read(settingsProvider.notifier).toggleHideAmounts(),
            icon: Icon(hidden ? Icons.visibility_off_rounded : Icons.visibility_rounded),
          ),
          const Gap(Space.xs),
          Semantics(
            button: true,
            label: 'Settings',
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
              child: CircleAvatar(
                radius: 20,
                backgroundColor: c.tint(c.brand, 0.2),
                foregroundImage: user?.photoURL == null ? null : NetworkImage(user!.photoURL!),
                child: Text(
                  (first ?? 'R').characters.first.toUpperCase(),
                  style: context.text.titleSmall?.copyWith(color: c.brand),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Things that need you: budgets running hot, Fuliza outstanding,
/// sync problems.
class _Alerts extends ConsumerWidget {
  const _Alerts();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.rf;
    final budgets = (ref.watch(budgetProgressProvider).valueOrNull ?? const [])
        .where((b) => b.level != BudgetLevel.ok)
        .toList();
    final fuliza = (ref.watch(loansProvider).valueOrNull ?? const []).where((l) => l.isFuliza && l.outstanding > 0).toList();
    final mirrorError = ref.watch(mirrorErrorProvider);

    final items = <Widget>[
      if (mirrorError != null)
        _AlertTile(
          icon: Icons.cloud_off_rounded,
          color: c.danger,
          title: 'Can\'t reach synced data',
          subtitle: 'Check that the owner added you as a viewer.',
        ),
      for (final b in budgets)
        _AlertTile(
          icon: Icons.pie_chart_rounded,
          color: b.level == BudgetLevel.over ? c.danger : c.warning,
          title: b.budget.category,
          subtitle: b.level == BudgetLevel.over
              ? 'Over budget by ${Fmt.kes(-b.remaining)}'
              : '${Fmt.percent(b.fraction)} used, ${Fmt.percent(b.monthFraction)} of the month gone',
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BudgetsScreen())),
        ),
      for (final l in fuliza)
        _AlertTile(
          icon: Icons.account_balance_rounded,
          color: c.expense,
          title: 'Fuliza outstanding',
          subtitle: l.dueDate == null ? 'Repaid automatically from M-PESA' : 'Due ${Fmt.shortDate(l.dueDate!)}',
          amount: l.outstanding,
        ),
    ];
    if (items.isEmpty) return const SizedBox.shrink();
    return Column(children: [
      const SectionHeader('Needs attention'),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.page),
        child: RFCard(
          padding: EdgeInsets.zero,
          child: Column(children: [
            for (var i = 0; i < items.length; i++) ...[
              items[i],
              if (i < items.length - 1) Divider(indent: 64, color: c.border),
            ]
          ]),
        ),
      ),
    ]);
  }
}

class _AlertTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final double? amount;
  final VoidCallback? onTap;

  const _AlertTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    this.amount,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.md),
        child: Row(children: [
          IconBadge(icon, color: color, size: 36),
          const Gap(Space.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: context.text.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
              Text(subtitle, style: context.text.bodySmall, maxLines: 2),
            ]),
          ),
          if (amount != null) ...[const Gap(Space.sm), MoneyText(amount!, size: 14)],
        ]),
      ),
    );
  }
}

/// This month so far and where it's heading, from the forecasting
/// model (it picks whichever method best predicted your past months).
class _ThisMonth extends ConsumerWidget {
  const _ThisMonth();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.rf;
    final snap = ref.watch(monthSnapshotProvider);
    final budgets = ref.watch(budgetProgressProvider).valueOrNull ?? const [];
    final budgetTotal = budgets.fold<double>(0, (s, b) => s + b.budget.monthlyLimit);
    void open() => ref.read(shellTabProvider.notifier).state = ShellTab.insights;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.page, Space.md, Space.page, 0),
      child: RFCard(
        padding: const EdgeInsets.all(Space.xl),
        onTap: open,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [c.tint(c.brand, 0.22), c.surface, c.surface],
          stops: const [0, 0.55, 1],
        ),
        child: snap.when(
          loading: () => const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Skeleton(height: 12, width: 120),
            Gap(Space.md),
            Skeleton(height: 36, width: 200),
            Gap(Space.lg),
            Skeleton(height: 120),
          ]),
          error: (e, _) => Text('$e'),
          data: (m) {
            final p = m.projection;
            final change = m.changeVsLastMonth;
            final up = (change ?? 0) > 0;
            final hasForecast = m.spent > 0;
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('SPENT IN ${Fmt.month(m.now).toUpperCase()}', style: context.text.labelSmall),
              const Gap(Space.sm),
              Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                Expanded(child: AnimatedMoney(m.spent, size: 34)),
                if (change != null)
                  StatusPill(
                    '${up ? '▲' : '▼'} ${Fmt.percent(change.abs())} vs last month',
                    color: up ? c.expense : c.income,
                  ),
              ]),
              const Gap(Space.lg),
              if (hasForecast) ...[
                Row(children: [
                  Icon(Icons.auto_graph_rounded, size: 18, color: c.brand),
                  const Gap(Space.xs),
                  Text('Forecast for the month', style: context.text.titleSmall),
                ]),
                const Gap(Space.xxs),
                Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  MoneyText(p.projectedTotal, size: 22, weight: FontWeight.w700, color: c.brand),
                  const Gap(Space.sm),
                  Flexible(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Text('likely ${Fmt.kes(p.confidenceLower)} – ${Fmt.kes(p.confidenceUpper)}',
                          style: context.text.bodySmall),
                    ),
                  ),
                ]),
                const Gap(Space.md),
                ForecastChart(
                  cumulative: m.cumulative,
                  daysInMonth: m.daysInMonth,
                  projected: p.projectedTotal,
                  lower: p.confidenceLower,
                  upper: p.confidenceUpper,
                  budget: budgetTotal > 0 ? budgetTotal : null,
                  height: 130,
                ),
                const Gap(Space.xs),
                Text(
                  p.backtestErrorPercent == null
                      ? 'Gets sharper as more months of history build up.'
                      : 'Tested on your past months: usually within ${p.backtestErrorPercent!.toStringAsFixed(0)}%.',
                  style: context.text.bodySmall?.copyWith(color: c.textTertiary),
                ),
              ] else
                Text('Your forecast appears after your first spend this month.', style: context.text.bodySmall),
              const Gap(Space.lg),
              Row(children: [
                Expanded(child: _MiniStat(label: 'Received', amount: m.income, color: c.income)),
                Expanded(child: _MiniStat(label: 'Net', amount: m.net, color: m.net >= 0 ? c.income : c.expense)),
                Expanded(child: _MiniStat(label: 'Fees paid', amount: m.fees, color: c.textTertiary)),
              ]),
            ]);
          },
        ),
      ),
    ).animate().fadeIn(duration: 350.ms).slideY(begin: 0.06, end: 0, curve: Motion.curve);
  }
}

/// Spending per month, newest first, so months are easy to compare.
class _MonthlySpending extends ConsumerWidget {
  const _MonthlySpending();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(monthlySummariesProvider).valueOrNull ?? const <MonthlySummary>[];
    if (all.isEmpty) return const SizedBox.shrink();
    final recent = all.reversed.take(6).toList();
    return Column(children: [
      SectionHeader(
        'Spending by month',
        actionLabel: all.length > 6 ? 'See all' : null,
        onAction: () => ref.read(shellTabProvider.notifier).state = ShellTab.insights,
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.page),
        child: RFCard(child: MonthlySpendingList(months: recent)),
      ),
    ]);
  }
}

class _MiniStat extends StatelessWidget {
  final String label;
  final double amount;
  final Color color;
  const _MiniStat({required this.label, required this.amount, required this.color});

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Container(width: 6, height: 6, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const Gap(6),
        Text(label, style: context.text.bodySmall),
      ]),
      const Gap(Space.xs),
      MoneyText(amount, size: 14, compact: true),
    ]);
  }
}

class _BudgetsPeek extends ConsumerWidget {
  const _BudgetsPeek();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.rf;
    final budgets = ref.watch(budgetProgressProvider).valueOrNull;
    if (budgets == null) return const SizedBox.shrink();
    void open() => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BudgetsScreen()));
    return Column(children: [
      SectionHeader('Budgets', actionLabel: budgets.isEmpty ? null : 'Manage', onAction: open),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.page),
        child: budgets.isEmpty
            ? RFCard(
                onTap: open,
                child: Row(children: [
                  IconBadge(Icons.pie_chart_outline_rounded, color: c.brand),
                  const Gap(Space.md),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Set your first budget', style: context.text.titleSmall),
                      Text('RigiFlow suggests limits from your last 3 months.', style: context.text.bodySmall),
                    ]),
                  ),
                  Icon(Icons.chevron_right_rounded, color: c.textTertiary),
                ]),
              )
            : RFCard(
                onTap: open,
                child: Column(children: [
                  for (final b in budgets.take(3)) ...[
                    BudgetRow(progress: b),
                    if (b != budgets.take(3).last) const Gap(Space.lg),
                  ],
                ]),
              ),
      ),
    ]);
  }
}

class _RecentActivity extends ConsumerWidget {
  const _RecentActivity();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recent = ref.watch(recentTransactionsProvider);
    return Column(children: [
      SectionHeader(
        'Recent activity',
        actionLabel: 'See all',
        onAction: () => ref.read(shellTabProvider.notifier).state = ShellTab.activity,
      ),
      recent.when(
        loading: () => const SkeletonList(rows: 4),
        error: (e, _) => ErrorState(message: '$e'),
        data: (list) => list.isEmpty
            ? const EmptyState(
                compact: true,
                icon: Icons.receipt_long_rounded,
                title: 'No transactions yet',
                message: 'They appear here as M-PESA and bank SMS arrive.',
              )
            : Column(
                children: [
                  for (final tx in list)
                    TransactionTile(tx: tx, showDate: true, onTap: () => showTransactionDetail(context, tx)),
                ],
              ),
      ),
    ]);
  }
}
