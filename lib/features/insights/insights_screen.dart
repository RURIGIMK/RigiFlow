import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/providers.dart';
import '../ai_agent/ask_screen.dart';
import '../ai_agent/ai_client.dart';
import '../ai_agent/report_generator.dart';
import '../budgets/budgets_screen.dart';
import '../forecasting/models/forecast_result.dart';
import '../transactions/models/category.dart';
import 'monthly_spending_list.dart';

/// Where the month is heading: forecast, category mix, unusual spend,
/// fees, and a month-by-month trend. Plus an AI-written summary on demand.
class InsightsScreen extends ConsumerWidget {
  const InsightsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(monthSnapshotProvider);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () async => ref.bumpData(),
          child: CustomScrollView(slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(Space.page, Space.lg, Space.sm, 0),
                child: Row(children: [
                  Expanded(child: Text('Insights', style: context.text.headlineMedium)),
                  IconButton(
                    tooltip: 'Budgets',
                    icon: const Icon(Icons.pie_chart_outline_rounded),
                    onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BudgetsScreen())),
                  ),
                  IconButton(
                    tooltip: 'Ask RigiFlow',
                    icon: const Icon(Icons.auto_awesome_rounded),
                    onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AskScreen())),
                  ),
                ]),
              ),
            ),
            SliverToBoxAdapter(
              child: AsyncView<MonthSnapshot>(
                value: snap,
                onRetry: ref.bumpData,
                loading: const Padding(padding: EdgeInsets.all(Space.page), child: Skeleton(height: 220)),
                data: (s) => Column(children: [
                  _Forecast(s),
                  _CategoryMix(s),
                  if (s.anomalies.isNotEmpty) _Anomalies(s.anomalies),
                  if (s.fees > 0) _Fees(s),
                ]),
              ),
            ),
            const SliverToBoxAdapter(child: _Trend()),
            const SliverToBoxAdapter(child: _EveryMonth()),
            const SliverToBoxAdapter(child: _AiReport()),
            const SliverToBoxAdapter(child: Gap(Space.xxxl * 2)),
          ]),
        ),
      ),
    );
  }
}

class _Forecast extends ConsumerWidget {
  final MonthSnapshot s;
  const _Forecast(this.s);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.rf;
    final p = s.projection;
    final budgets = ref.watch(budgetProgressProvider).valueOrNull ?? const [];
    final budgetTotal = budgets.fold<double>(0, (sum, b) => sum + b.budget.monthlyLimit);
    final change = s.changeVsLastMonth;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.page, Space.lg, Space.page, 0),
      child: RFCard(
        padding: const EdgeInsets.all(Space.xl),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${Fmt.month(s.now).toUpperCase()} FORECAST', style: context.text.labelSmall),
          const Gap(Space.sm),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            MoneyText(p.projectedTotal, size: 30, weight: FontWeight.w700),
            const Gap(Space.sm),
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Text('projected', style: context.text.bodyMedium),
            ),
          ]),
          const Gap(Space.xxs),
          Text(
            'Likely between ${Fmt.kes(p.confidenceLower)} and ${Fmt.kes(p.confidenceUpper)}. '
            '${Fmt.kes(s.spent)} spent in ${p.daysElapsed} days.',
            style: context.text.bodySmall,
          ),
          if (change != null) ...[
            const Gap(Space.sm),
            StatusPill(
              '${change >= 0 ? '+' : '−'}${Fmt.percent(change.abs())} vs same day last month',
              color: change > 0.05 ? c.expense : c.income,
              icon: change >= 0 ? Icons.trending_up_rounded : Icons.trending_down_rounded,
            ),
          ],
          const Gap(Space.lg),
          ForecastChart(
            cumulative: s.cumulative,
            daysInMonth: s.daysInMonth,
            projected: p.projectedTotal,
            lower: p.confidenceLower,
            upper: p.confidenceUpper,
            budget: budgetTotal > 0 ? budgetTotal : null,
          ),
          if (p.backtestErrorPercent != null) ...[
            const Gap(Space.sm),
            Text('Tested on your past months: usually within ${p.backtestErrorPercent!.toStringAsFixed(0)}%.',
                style: context.text.bodySmall?.copyWith(color: c.textTertiary)),
          ],
        ]),
      ),
    );
  }
}

class _CategoryMix extends StatelessWidget {
  final MonthSnapshot s;
  const _CategoryMix(this.s);

  @override
  Widget build(BuildContext context) {
    final entries = s.byCategory.entries.where((e) => Categories.isSpending(e.key) && e.value > 0).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    if (entries.isEmpty) return const SizedBox.shrink();
    final total = entries.fold<double>(0, (sum, e) => sum + e.value);
    final top = entries.take(6).toList();
    final rest = entries.skip(6).fold<double>(0, (sum, e) => sum + e.value);
    final slices = [
      for (final e in top) DonutSlice(e.value, CategoryVisual.of(e.key).color, e.key),
      if (rest > 0) DonutSlice(rest, context.rf.textTertiary, 'Other'),
    ];
    return Column(children: [
      const SectionHeader('Where it went'),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.page),
        child: RFCard(
          child: Column(children: [
            DonutChart(
              slices: slices,
              center: Column(mainAxisSize: MainAxisSize.min, children: [
                MoneyText(total, size: 18, weight: FontWeight.w700, compact: true),
                Text('spent', style: context.text.bodySmall),
              ]),
            ),
            const Gap(Space.lg),
            for (final sl in slices)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.xs),
                child: Row(children: [
                  Container(width: 10, height: 10, decoration: BoxDecoration(color: sl.color, shape: BoxShape.circle)),
                  const Gap(Space.md),
                  Expanded(child: Text(sl.label, style: context.text.bodyMedium)),
                  Text(Fmt.percent(sl.value / total), style: context.text.bodySmall),
                  const Gap(Space.md),
                  SizedBox(width: 96, child: MoneyText(sl.value, size: 14, textAlign: TextAlign.end)),
                ]),
              ),
          ]),
        ),
      ),
    ]);
  }
}

class _Anomalies extends StatelessWidget {
  final List<CategoryAnomaly> anomalies;
  const _Anomalies(this.anomalies);

  @override
  Widget build(BuildContext context) {
    final c = context.rf;
    return Column(children: [
      const SectionHeader('Unusual this month'),
      RFGroup(children: [
        for (final a in anomalies)
          RFListRow(
            icon: CategoryVisual.of(a.category).icon,
            iconColor: c.warning,
            title: a.category,
            subtitle: '${a.percentAboveAverage.toStringAsFixed(0)}% above your usual ${Fmt.kes(a.historicalAverage)}',
            trailing: MoneyText(a.currentAmount, size: 14),
          ),
      ]),
    ]);
  }
}

class _Fees extends StatelessWidget {
  final MonthSnapshot s;
  const _Fees(this.s);

  @override
  Widget build(BuildContext context) {
    final c = context.rf;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.page, Space.lg, Space.page, 0),
      child: RFCard(
        child: Row(children: [
          IconBadge(Icons.toll_rounded, color: c.warning),
          const Gap(Space.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Transaction fees', style: context.text.titleSmall),
              Text('M-PESA and bank charges this month. Paybills and tills are often cheaper than sending.',
                  style: context.text.bodySmall),
            ]),
          ),
          const Gap(Space.md),
          MoneyText(s.fees, size: 16, color: c.warning),
        ]),
      ),
    );
  }
}

class _Trend extends ConsumerWidget {
  const _Trend();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.rf;
    final all = ref.watch(monthlySummariesProvider).valueOrNull ?? const <MonthlySummary>[];
    if (all.length < 2) return const SizedBox.shrink();
    final months = all.length > 6 ? all.sublist(all.length - 6) : all;
    final avgOut = months.fold<double>(0, (s, m) => s + m.totalOut) / months.length;
    final avgIn = months.fold<double>(0, (s, m) => s + m.totalIn) / months.length;
    return Column(children: [
      const SectionHeader('Last 6 months'),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.page),
        child: RFCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            MonthBars(
              labels: [for (final m in months) Fmt.monthShort(m.monthStart)],
              income: [for (final m in months) m.totalIn],
              spend: [for (final m in months) m.totalOut],
            ),
            const Gap(Space.md),
            Row(children: [
              _Legend(color: c.income, label: 'In · avg ${Fmt.compactKes(avgIn)}'),
              const Gap(Space.lg),
              _Legend(color: c.expense, label: 'Out · avg ${Fmt.compactKes(avgOut)}'),
            ]),
          ]),
        ),
      ),
    ]);
  }
}

class _EveryMonth extends ConsumerWidget {
  const _EveryMonth();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(monthlySummariesProvider).valueOrNull ?? const <MonthlySummary>[];
    if (all.isEmpty) return const SizedBox.shrink();
    return Column(children: [
      const SectionHeader('Every month'),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.page),
        child: RFCard(child: MonthlySpendingList(months: all.reversed.toList())),
      ),
    ]);
  }
}

class _Legend extends StatelessWidget {
  final Color color;
  final String label;
  const _Legend({required this.color, required this.label});

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
        const Gap(Space.xs),
        Text(label, style: context.text.bodySmall),
      ]);
}

class _AiReport extends StatefulWidget {
  const _AiReport();

  @override
  State<_AiReport> createState() => _AiReportState();
}

class _AiReportState extends State<_AiReport> {
  ReportPeriod _period = ReportPeriod.thisMonth;
  bool _loading = false;
  String? _report;
  String? _error;

  Future<void> _generate() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await ReportGenerator().generateReport(_period);
      if (mounted) setState(() => _report = plainText(r));
    } catch (e) {
      if (mounted) setState(() => _error = e is AiException ? e.message : 'Couldn\'t write the summary: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.rf;
    return Column(children: [
      const SectionHeader('AI summary'),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.page),
        child: RFCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SegmentedButton<ReportPeriod>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: ReportPeriod.thisWeek, label: Text('This week')),
                ButtonSegment(value: ReportPeriod.thisMonth, label: Text('This month')),
              ],
              selected: {_period},
              onSelectionChanged: (s) => setState(() => _period = s.first),
            ),
            const Gap(Space.md),
            if (_report != null) ...[
              Text(_report!, style: context.text.bodyMedium?.copyWith(color: c.textPrimary, height: 1.5)),
              const Gap(Space.md),
            ],
            if (_error != null) ...[
              Text(_error!, style: context.text.bodySmall?.copyWith(color: c.danger)),
              const Gap(Space.md),
            ],
            OutlinedButton.icon(
              onPressed: _loading ? null : _generate,
              icon: _loading
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.auto_awesome_rounded, size: 18),
              label: Text(_report == null ? 'Write my summary' : 'Rewrite'),
            ),
            const Gap(Space.xs),
            Text('Only totals per category are sent to the AI, never individual messages.',
                style: context.text.bodySmall?.copyWith(color: c.textTertiary)),
          ]),
        ),
      ),
    ]);
  }
}

/// Strips the Markdown that language models like to add, for plain Text.
String plainText(String s) => s
    .replaceAll(RegExp(r'^#{1,6}\s*', multiLine: true), '')
    .replaceAllMapped(RegExp(r'\*\*(.+?)\*\*'), (m) => m[1]!)
    .replaceAllMapped(RegExp(r'(?<!\*)\*(?!\s)(.+?)\*'), (m) => m[1]!)
    .replaceAll(RegExp(r'^\s*[-*]\s+', multiLine: true), '• ')
    .trim();
