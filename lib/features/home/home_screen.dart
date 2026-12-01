import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/providers.dart';
import '../../core/settings/app_settings.dart';
import '../activity/add_transaction_sheet.dart';
import '../activity/transaction_detail_sheet.dart';
import '../ai_agent/ask_screen.dart';
import '../auth/auth_service.dart';
import '../budgets/budgets_repository.dart';
import '../budgets/budgets_screen.dart';
import '../loans/loans_screen.dart';
import '../pay/pay_models.dart';
import '../pay/pay_sheet.dart';
import '../settings/settings_screen.dart';
import '../shell/app_shell.dart';
import '../statements/import_screen.dart';

/// Home answers three questions at a glance: what do I have, what's
/// coming up, and how is this month going.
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
              const SliverToBoxAdapter(child: _NetWorthHero()),
              SliverToBoxAdapter(child: _QuickActions().animate().fadeIn(delay: 100.ms, duration: 300.ms)),
              const SliverToBoxAdapter(child: _Alerts()),
              const SliverToBoxAdapter(child: _MonthCard()),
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
    final user = AuthService().currentUser;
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

class _NetWorthHero extends ConsumerWidget {
  const _NetWorthHero();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.rf;
    final worth = ref.watch(netWorthProvider);
    final accounts = ref.watch(accountsProvider).valueOrNull ?? const [];
    final withBalance = accounts.where((a) => a.balance != null).toList();

    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.page, Space.md, Space.page, 0),
      child: RFCard(
        padding: const EdgeInsets.all(Space.xl),
        onTap: () => ref.read(shellTabProvider.notifier).state = ShellTab.wealth,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [c.tint(c.brand, 0.22), c.surface, c.surface],
          stops: const [0, 0.55, 1],
        ),
        child: worth.when(
          loading: () => const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Skeleton(height: 12, width: 80),
            Gap(Space.md),
            Skeleton(height: 36, width: 200),
          ]),
          error: (e, _) => Text('$e'),
          data: (w) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Text('NET WORTH', style: context.text.labelSmall),
                const Spacer(),
                Icon(Icons.chevron_right_rounded, color: c.textTertiary, size: 20),
              ]),
              const Gap(Space.sm),
              AnimatedMoney(w.total, size: 36),
              const Gap(Space.md),
              Wrap(spacing: Space.lg, runSpacing: Space.xs, children: [
                _Figure(label: 'Cash', amount: w.cash, color: c.income),
                if (w.investments > 0) _Figure(label: 'Invested', amount: w.investments, color: c.savings),
                if (w.debt > 0) _Figure(label: 'Owed', amount: w.debt, color: c.expense),
              ]),
              if (withBalance.isNotEmpty) ...[
                const Gap(Space.lg),
                SizedBox(
                  height: 34,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: withBalance.length,
                    separatorBuilder: (_, __) => const Gap(Space.sm),
                    itemBuilder: (_, i) {
                      final a = withBalance[i];
                      return Container(
                        padding: const EdgeInsets.symmetric(horizontal: Space.md),
                        decoration: BoxDecoration(
                          color: c.surfaceHigh,
                          borderRadius: BorderRadius.circular(Radii.pill),
                        ),
                        alignment: Alignment.center,
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Text('${a.name}  ', style: context.text.labelMedium),
                          MoneyText(a.balance!, size: 12.5),
                        ]),
                      );
                    },
                  ),
                ),
              ] else ...[
                const Gap(Space.md),
                Text('Balances appear here as M-PESA and bank messages arrive.', style: context.text.bodySmall),
              ],
            ],
          ),
        ),
      ),
    ).animate().fadeIn(duration: 350.ms).slideY(begin: 0.06, end: 0, curve: Motion.curve);
  }
}

class _Figure extends StatelessWidget {
  final String label;
  final double amount;
  final Color color;
  const _Figure({required this.label, required this.amount, required this.color});

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
      const Gap(6),
      Text('$label ', style: context.text.bodySmall),
      MoneyText(amount, size: 13, compact: true),
    ]);
  }
}

class _QuickActions extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.rf;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.page, Space.xl, Space.page, 0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          QuickAction(
            icon: Icons.send_rounded,
            label: 'Pay',
            onTap: () => ref.read(shellTabProvider.notifier).state = ShellTab.pay,
          ),
          QuickAction(
            icon: Icons.add_rounded,
            label: 'Add cash',
            color: c.savings,
            onTap: () => showAddTransactionSheet(context),
          ),
          QuickAction(
            icon: Icons.upload_file_rounded,
            label: 'Import',
            color: c.info,
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ImportScreen())),
          ),
          QuickAction(
            icon: Icons.auto_awesome_rounded,
            label: 'Ask',
            color: c.warning,
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AskScreen())),
          ),
        ],
      ),
    );
  }
}

/// Things that need you: bills due or overdue, budgets running hot,
/// Fuliza outstanding, sync problems.
class _Alerts extends ConsumerWidget {
  const _Alerts();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.rf;
    final bills = (ref.watch(billStatusesProvider).valueOrNull ?? const [])
        .where((b) => b.state == BillState.overdue || b.state == BillState.dueSoon)
        .toList();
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
      for (final b in bills)
        _AlertTile(
          icon: b.state == BillState.overdue ? Icons.error_rounded : Icons.event_rounded,
          color: b.state == BillState.overdue ? c.danger : c.warning,
          title: b.payee.name,
          subtitle: b.state == BillState.overdue
              ? 'Overdue since ${Fmt.shortDate(b.dueDate)}'
              : 'Due ${Fmt.relativeDays(b.daysUntilDue(DateTime.now()))}',
          amount: b.bill.amount,
          actionLabel: 'Pay',
          onAction: () => showPaySheet(context, payee: b.payee, bill: b.bill),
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
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LoansScreen())),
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
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback? onTap;

  const _AlertTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    this.amount,
    this.actionLabel,
    this.onAction,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap ?? onAction,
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
          if (actionLabel != null) ...[
            const Gap(Space.sm),
            FilledButton(
              onPressed: onAction,
              style: FilledButton.styleFrom(minimumSize: const Size(56, 36), padding: const EdgeInsets.symmetric(horizontal: 14)),
              child: Text(actionLabel!),
            ),
          ],
        ]),
      ),
    );
  }
}

class _MonthCard extends ConsumerWidget {
  const _MonthCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.rf;
    final snap = ref.watch(monthSnapshotProvider);
    return Column(children: [
      SectionHeader(
        Fmt.month(DateTime.now()),
        actionLabel: 'Insights',
        onAction: () => ref.read(shellTabProvider.notifier).state = ShellTab.insights,
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.page),
        child: RFCard(
          onTap: () => ref.read(shellTabProvider.notifier).state = ShellTab.insights,
          child: snap.when(
            loading: () => const SizedBox(height: 140, child: Center(child: CircularProgressIndicator())),
            error: (e, _) => Text('$e'),
            data: (m) {
              final change = m.changeVsLastMonth;
              final up = (change ?? 0) > 0;
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Spent so far', style: context.text.bodySmall),
                      const Gap(Space.xs),
                      MoneyText(m.spent, size: 26, weight: FontWeight.w700),
                    ]),
                  ),
                  if (change != null)
                    StatusPill(
                      '${up ? '▲' : '▼'} ${Fmt.percent(change.abs())} vs last month',
                      color: up ? c.expense : c.income,
                    ),
                ]),
                const Gap(Space.lg),
                Sparkline(values: m.cumulative.isEmpty ? [0, 0] : [0, ...m.cumulative], height: 56),
                const Gap(Space.lg),
                Row(children: [
                  Expanded(child: _MiniStat(label: 'Income', amount: m.income, color: c.income)),
                  Expanded(child: _MiniStat(label: 'Projected', amount: m.projection.projectedTotal, color: c.brand)),
                  Expanded(child: _MiniStat(label: 'Fees paid', amount: m.fees, color: c.textTertiary)),
                ]),
              ]);
            },
          ),
        ),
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
                message: 'They appear here as M-PESA and bank SMS arrive, or import a statement.',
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
