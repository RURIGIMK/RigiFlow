import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/providers.dart';
import '../accounts/accounts_repository.dart';
import '../goals/goals_repository.dart';
import '../loans/loans_screen.dart';
import '../portfolio/database/cdsc_repository.dart';
import '../portfolio/database/portfolio_db.dart';
import '../portfolio/models/holding.dart';
import '../portfolio/services/stock_price_service.dart';
import 'editors.dart';

/// Everything you own and owe: accounts, NSE shares, goals and debts,
/// rolled up into one net worth.
class WealthScreen extends ConsumerWidget {
  const WealthScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(quotesProvider);
            ref.bumpData();
          },
          child: CustomScrollView(slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(Space.page, Space.lg, Space.page, 0),
                child: Text('Wealth', style: context.text.headlineMedium),
              ),
            ),
            const SliverToBoxAdapter(child: _NetWorthBreakdown()),
            const SliverToBoxAdapter(child: _Accounts()),
            const SliverToBoxAdapter(child: _Investments()),
            const SliverToBoxAdapter(child: _Goals()),
            const SliverToBoxAdapter(child: _Debts()),
            const SliverToBoxAdapter(child: Gap(Space.xxxl * 2)),
          ]),
        ),
      ),
    );
  }
}

class _NetWorthBreakdown extends ConsumerWidget {
  const _NetWorthBreakdown();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.rf;
    final w = ref.watch(netWorthProvider).valueOrNull;
    if (w == null) return const Padding(padding: EdgeInsets.all(Space.page), child: Skeleton(height: 120));
    final assets = w.cash + w.investments;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.page, Space.lg, Space.page, 0),
      child: RFCard(
        padding: const EdgeInsets.all(Space.xl),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('NET WORTH', style: context.text.labelSmall),
          const Gap(Space.sm),
          AnimatedMoney(w.total, size: 34),
          const Gap(Space.lg),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              height: 10,
              child: Row(children: [
                if (w.cash > 0) Expanded(flex: (w.cash * 100 / (assets + w.debt)).round().clamp(1, 100), child: Container(color: c.income)),
                if (w.investments > 0)
                  Expanded(flex: (w.investments * 100 / (assets + w.debt)).round().clamp(1, 100), child: Container(color: c.savings)),
                if (w.debt > 0) Expanded(flex: (w.debt * 100 / (assets + w.debt)).round().clamp(1, 100), child: Container(color: c.expense)),
                if (assets + w.debt == 0) Expanded(child: Container(color: c.surfaceHigh)),
              ]),
            ),
          ),
          const Gap(Space.md),
          Row(children: [
            Expanded(child: _Legend(color: c.income, label: 'Cash & bank', amount: w.cash)),
            Expanded(child: _Legend(color: c.savings, label: w.investmentsAtCost ? 'Shares (at cost)' : 'Shares', amount: w.investments)),
            Expanded(child: _Legend(color: c.expense, label: 'Debt', amount: w.debt)),
          ]),
        ]),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  final Color color;
  final String label;
  final double amount;
  const _Legend({required this.color, required this.label, required this.amount});

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const Gap(6),
        Flexible(child: Text(label, style: context.text.bodySmall, overflow: TextOverflow.ellipsis)),
      ]),
      const Gap(Space.xxs),
      MoneyText(amount, size: 14, compact: true),
    ]);
  }
}

IconData _accountIcon(AccountType t) => switch (t) {
      AccountType.mobileMoney => Icons.phone_android_rounded,
      AccountType.bank => Icons.account_balance_rounded,
      AccountType.sacco => Icons.groups_rounded,
      AccountType.moneyMarket => Icons.trending_up_rounded,
      AccountType.cds => Icons.show_chart_rounded,
      AccountType.treasury => Icons.verified_rounded,
      AccountType.cash => Icons.payments_rounded,
      AccountType.other => Icons.wallet_rounded,
    };

class _Accounts extends ConsumerWidget {
  const _Accounts();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.rf;
    final accounts = ref.watch(accountsProvider).valueOrNull ?? const <Account>[];
    return Column(children: [
      SectionHeader('Accounts', actionLabel: 'Add', onAction: () => showAccountEditor(context)),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.page),
        child: accounts.isEmpty
            ? RFCard(
                onTap: () => showAccountEditor(context),
                child: Text(
                    'M-PESA and bank accounts appear here as their SMS arrive. Add SACCOs, MMFs, T-bills or cash by hand.',
                    style: context.text.bodyMedium),
              )
            : RFCard(
                padding: EdgeInsets.zero,
                child: Column(children: [
                  for (var i = 0; i < accounts.length; i++) ...[
                    ListTile(
                      onTap: () => showAccountEditor(context, account: accounts[i]),
                      leading: IconBadge(_accountIcon(accounts[i].type), color: c.brand, size: 38),
                      title: Text(accounts[i].name),
                      subtitle: Text([
                        accounts[i].type.label,
                        if (accounts[i].balanceUpdatedAt != null) 'updated ${Fmt.dayLabel(accounts[i].balanceUpdatedAt!).toLowerCase()}',
                        if (!accounts[i].includeInNetWorth) 'not counted',
                      ].join(' · ')),
                      trailing: accounts[i].balance == null
                          ? Text('-', style: context.text.bodyMedium)
                          : MoneyText(accounts[i].balance!, size: 15),
                    ),
                    if (i < accounts.length - 1) Divider(indent: 72, color: c.border),
                  ],
                ]),
              ),
      ),
    ]);
  }
}

class _Investments extends ConsumerWidget {
  const _Investments();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.rf;
    final holdings = ref.watch(holdingsProvider).valueOrNull ?? const <Holding>[];
    final quotesAsync = ref.watch(quotesProvider);
    final quotes = quotesAsync.valueOrNull ?? const <String, double>{};
    final pending = ref.watch(cdscPendingProvider).valueOrNull ?? const <StoredCdscMovement>[];

    double value = 0, cost = 0;
    var costKnown = true;
    for (final h in holdings) {
      final p = quotes[h.tickerSymbol.toUpperCase()] ?? h.purchasePricePerShare ?? 0;
      value += p * h.sharesOwned;
      if (h.costBasis == null) {
        costKnown = false;
      } else {
        cost += h.costBasis!;
      }
    }
    final gain = value - cost;

    return Column(children: [
      SectionHeader('NSE shares', actionLabel: 'Add', onAction: () => showHoldingEditor(context)),
      if (pending.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.md),
          child: RFCard(
            color: c.tint(c.info, 0.08),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                IconBadge(Icons.notifications_active_rounded, color: c.info, size: 32),
                const Gap(Space.md),
                Expanded(child: Text('CDSC reported share movements', style: context.text.titleSmall)),
              ]),
              const Gap(Space.sm),
              for (final m in pending)
                Row(children: [
                  Expanded(
                    child: Text(
                      '${m.quantity > 0 ? '+' : ''}${Fmt.number(m.quantity)} ${m.security} · ${Fmt.shortDate(m.at)}',
                      style: context.text.bodyMedium,
                    ),
                  ),
                  TextButton(onPressed: () => _apply(context, ref, m, holdings), child: const Text('Apply')),
                  IconButton(
                    tooltip: 'Dismiss',
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: () async {
                      await CdscRepository().dismiss(m.id);
                      ref.bumpData();
                    },
                  ),
                ]),
            ]),
          ),
        ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.page),
        child: holdings.isEmpty
            ? RFCard(
                onTap: () => showHoldingEditor(context),
                child: Row(children: [
                  IconBadge(Icons.show_chart_rounded, color: c.savings),
                  const Gap(Space.md),
                  Expanded(
                    child: Text('Add the shares in your CDS account to track their value.',
                        style: context.text.bodyMedium),
                  ),
                ]),
              )
            : RFCard(
                padding: EdgeInsets.zero,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Padding(
                    padding: const EdgeInsets.all(Space.lg),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('Portfolio value', style: context.text.bodySmall),
                          const Gap(Space.xs),
                          MoneyText(value, size: 22, weight: FontWeight.w700),
                        ]),
                      ),
                      if (costKnown && cost > 0)
                        StatusPill(
                          '${gain >= 0 ? '▲' : '▼'} ${Fmt.kes(gain.abs())} (${Fmt.percent((gain / cost).abs(), decimals: 1)})',
                          color: gain >= 0 ? c.income : c.expense,
                        ),
                    ]),
                  ),
                  if (quotesAsync.hasError)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.md),
                      child: Text(
                        quotesAsync.error is StockPriceException
                            ? 'Live prices unavailable: ${(quotesAsync.error as StockPriceException).message}'
                            : 'Live prices unavailable. Values use your buy price.',
                        style: context.text.bodySmall?.copyWith(color: c.warning),
                      ),
                    )
                  else if (quotesAsync.isLoading)
                    const Padding(
                      padding: EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.md),
                      child: LinearProgressIndicator(minHeight: 2),
                    ),
                  Divider(color: c.border),
                  for (final h in holdings) _HoldingRow(h: h, price: quotes[h.tickerSymbol.toUpperCase()]),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(Space.lg, Space.xs, Space.lg, Space.md),
                    child: Text('Prices: unofficial NSE feed, may be delayed. Not investment advice.',
                        style: context.text.bodySmall),
                  ),
                ]),
              ),
      ),
    ]);
  }

  Future<void> _apply(BuildContext context, WidgetRef ref, StoredCdscMovement m, List<Holding> holdings) async {
    final match = holdings.where((h) =>
        h.tickerSymbol.toUpperCase() == m.security || h.companyName.toUpperCase().contains(m.security)).firstOrNull;
    if (match == null) {
      await showHoldingEditor(context, ticker: m.security, shares: m.quantity.abs());
    } else {
      final next = (match.sharesOwned + m.quantity).clamp(0, double.infinity).toDouble();
      await PortfolioDatabase().updateShares(match.id!, next);
    }
    await CdscRepository().markApplied(m.id);
    ref.bumpData();
  }
}

class _HoldingRow extends StatelessWidget {
  final Holding h;
  final double? price;
  const _HoldingRow({required this.h, this.price});

  @override
  Widget build(BuildContext context) {
    final c = context.rf;
    final p = price ?? h.purchasePricePerShare;
    final change = (price != null && h.purchasePricePerShare != null && h.purchasePricePerShare! > 0)
        ? (price! - h.purchasePricePerShare!) / h.purchasePricePerShare!
        : null;
    return ListTile(
      onTap: () => showHoldingEditor(context, holding: h),
      leading: Container(
        width: 44,
        height: 44,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: c.tint(c.savings, 0.14), borderRadius: BorderRadius.circular(12)),
        child: Text(h.tickerSymbol.length > 4 ? h.tickerSymbol.substring(0, 4) : h.tickerSymbol,
            style: context.text.labelMedium?.copyWith(color: c.savings)),
      ),
      title: Text(h.companyName, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text('${Fmt.number(h.sharesOwned)} shares${p == null ? '' : ' · ${Fmt.kes(p, cents: true)}'}'),
      trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
        MoneyText((p ?? 0) * h.sharesOwned, size: 14),
        if (change != null)
          Text('${change >= 0 ? '+' : ''}${Fmt.percent(change, decimals: 1)}',
              style: context.text.labelSmall?.copyWith(color: change >= 0 ? c.income : c.expense)),
      ]),
    );
  }
}

class _Goals extends ConsumerWidget {
  const _Goals();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.rf;
    final goals = ref.watch(goalProgressProvider).valueOrNull ?? const <GoalProgress>[];
    return Column(children: [
      SectionHeader('Goals', actionLabel: 'New', onAction: () => showGoalEditor(context)),
      if (goals.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.page),
          child: RFCard(
            onTap: () => showGoalEditor(context),
            child: Row(children: [
              IconBadge(Icons.flag_rounded, color: c.warning),
              const Gap(Space.md),
              Expanded(child: Text('Saving for something? Set a goal and see what it takes each month.', style: context.text.bodyMedium)),
            ]),
          ),
        )
      else
        SizedBox(
          height: 168,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: Space.page),
            scrollDirection: Axis.horizontal,
            itemCount: goals.length,
            separatorBuilder: (_, __) => const Gap(Space.md),
            itemBuilder: (_, i) => _GoalCard(p: goals[i]),
          ),
        ),
    ]);
  }
}

class _GoalCard extends ConsumerWidget {
  final GoalProgress p;
  const _GoalCard({required this.p});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.rf;
    return SizedBox(
      width: 220,
      child: RFCard(
        onTap: () => showGoalEditor(context, goal: p.goal),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            ProgressRing(
              fraction: p.fraction,
              color: p.done ? c.income : c.warning,
              size: 48,
              child: Text(Fmt.percent(p.fraction), style: context.text.labelSmall?.copyWith(color: c.textPrimary)),
            ),
            const Spacer(),
            if (p.goal.accountKey == null && !p.done)
              IconButton(
                tooltip: 'Add money to ${p.goal.name}',
                icon: Icon(Icons.add_circle_rounded, color: c.brand),
                onPressed: () => _topUp(context, ref),
              ),
          ]),
          const Gap(Space.md),
          Text(p.goal.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.titleSmall),
          const Gap(Space.xxs),
          Row(children: [
            MoneyText(p.current, size: 13, compact: true),
            Text(' of ', style: context.text.bodySmall),
            MoneyText(p.goal.target, size: 13, compact: true, color: c.textSecondary),
          ]),
          const Gap(Space.xxs),
          Text(
            p.done
                ? 'Reached 🎉'
                : p.monthlyNeeded == null
                    ? '${Fmt.kes(p.remaining)} to go'
                    : '${Fmt.kes(p.monthlyNeeded!)}/month to make it',
            style: context.text.bodySmall,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ]),
      ),
    );
  }

  Future<void> _topUp(BuildContext context, WidgetRef ref) async {
    final controller = TextEditingController();
    final v = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Add to ${p.goal.name}'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(prefixText: 'KES  '),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, double.tryParse(controller.text.replaceAll(',', ''))),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    if (v == null || v <= 0) return;
    await GoalsRepository().addToSaved(p.goal, v);
    ref.bumpData();
  }
}

class _Debts extends ConsumerWidget {
  const _Debts();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.rf;
    final loans = ref.watch(loansProvider).valueOrNull ?? const [];
    final total = loans.fold<double>(0, (s, l) => s + l.outstanding);
    void open() => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LoansScreen()));
    return Column(children: [
      SectionHeader('Debts', actionLabel: 'Details', onAction: open),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.page),
        child: RFCard(
          onTap: open,
          child: Row(children: [
            IconBadge(Icons.account_balance_rounded, color: total > 0 ? c.expense : c.income),
            const Gap(Space.md),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(total > 0 ? 'You owe' : 'No debts tracked', style: context.text.titleSmall),
                Text(
                  loans.isEmpty ? 'Fuliza is tracked automatically. Add HELB, SACCO or app loans.' : '${loans.length} loan${loans.length == 1 ? '' : 's'}',
                  style: context.text.bodySmall,
                ),
              ]),
            ),
            if (total > 0) MoneyText(total, size: 16),
            Icon(Icons.chevron_right_rounded, color: c.textTertiary),
          ]),
        ),
      ),
    ]);
  }
}
