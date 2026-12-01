import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/providers.dart';
import '../transactions/models/category.dart';
import 'budgets_repository.dart';

/// Monthly limits per category, with a pace check against the calendar.
class BudgetsScreen extends ConsumerWidget {
  const BudgetsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(budgetProgressProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Budgets')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showBudgetEditor(context),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add budget'),
      ),
      body: AsyncView<List<BudgetProgress>>(
        value: progress,
        onRetry: ref.bumpData,
        data: (list) {
          if (list.isEmpty) {
            return EmptyState(
              icon: Icons.pie_chart_outline_rounded,
              title: 'No budgets yet',
              message: 'Set a monthly limit for a category. RigiFlow suggests one from your last 3 months.',
              actionLabel: 'Add budget',
              onAction: () => showBudgetEditor(context),
            );
          }
          final limit = list.fold<double>(0, (s, p) => s + p.budget.monthlyLimit);
          final spent = list.fold<double>(0, (s, p) => s + p.spent);
          final now = list.first.now;
          final total = BudgetProgress(budget: Budget(category: 'All', monthlyLimit: limit), spent: spent, now: now);
          return ListView(padding: const EdgeInsets.only(bottom: Space.xxxl * 2), children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.page, Space.sm, Space.page, 0),
              child: RFCard(
                padding: const EdgeInsets.all(Space.xl),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${Fmt.month(now).toUpperCase()} · BUDGETED SPEND', style: context.text.labelSmall),
                  const Gap(Space.sm),
                  Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    MoneyText(spent, size: 28, weight: FontWeight.w700),
                    const Gap(Space.sm),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text('of ${Fmt.kes(limit)}', style: context.text.bodyMedium),
                    ),
                  ]),
                  const Gap(Space.md),
                  BudgetRow(progress: total, compact: true),
                  const Gap(Space.sm),
                  Text(
                    total.remaining > 0
                        ? 'About ${Fmt.kes(total.dailyAllowance)} a day left to stay on budget.'
                        : 'Over the total by ${Fmt.kes(-total.remaining)}.',
                    style: context.text.bodySmall,
                  ),
                ]),
              ),
            ),
            const SectionHeader('Categories'),
            for (final p in list)
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.sm),
                child: RFCard(
                  onTap: () => showBudgetEditor(context, budget: p.budget),
                  child: BudgetRow(progress: p),
                ),
              ),
          ]);
        },
      ),
    );
  }
}

/// One budget's name, spend and meter. The tick on the meter marks how
/// far through the month we are, so "ahead of pace" is visible at a glance.
class BudgetRow extends StatelessWidget {
  final BudgetProgress progress;
  final bool compact;
  const BudgetRow({super.key, required this.progress, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final c = context.rf;
    final color = switch (progress.level) {
      BudgetLevel.over => c.danger,
      BudgetLevel.warning => c.warning,
      BudgetLevel.ok => c.income,
    };
    final meter = Meter(fraction: progress.fraction.clamp(0, 1).toDouble(), color: color, marker: progress.monthFraction);
    if (compact) return meter;
    final visual = CategoryVisual.of(progress.budget.category);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        IconBadge(visual.icon, color: visual.color, size: 32),
        const Gap(Space.md),
        Expanded(child: Text(progress.budget.category, style: context.text.titleSmall, overflow: TextOverflow.ellipsis)),
        MoneyText(progress.spent, size: 14),
        Text(' / ${Fmt.kes(progress.budget.monthlyLimit)}', style: context.text.bodySmall),
      ]),
      const Gap(Space.sm),
      meter,
      const Gap(Space.xs),
      Text(
        progress.remaining >= 0
            ? '${Fmt.kes(progress.remaining)} left · ${Fmt.kes(progress.dailyAllowance)}/day'
            : 'Over by ${Fmt.kes(-progress.remaining)}',
        style: context.text.bodySmall?.copyWith(color: progress.level == BudgetLevel.ok ? null : color),
      ),
    ]);
  }
}

Future<void> showBudgetEditor(BuildContext context, {Budget? budget}) =>
    showRFSheet<void>(context, builder: (_) => _BudgetEditor(budget: budget));

class _BudgetEditor extends ConsumerStatefulWidget {
  final Budget? budget;
  const _BudgetEditor({this.budget});

  @override
  ConsumerState<_BudgetEditor> createState() => _BudgetEditorState();
}

class _BudgetEditorState extends ConsumerState<_BudgetEditor> {
  late String _category = widget.budget?.category ?? 'Food & Groceries';
  late final _limit = TextEditingController(text: widget.budget == null ? '' : widget.budget!.monthlyLimit.toStringAsFixed(0));
  double? _suggested;

  @override
  void initState() {
    super.initState();
    _loadSuggestion();
  }

  Future<void> _loadSuggestion() async {
    final s = await BudgetsRepository().suggestLimit(_category);
    if (!mounted) return;
    setState(() {
      _suggested = s;
      if (widget.budget == null && s != null && _limit.text.isEmpty) _limit.text = s.toStringAsFixed(0);
    });
  }

  @override
  void dispose() {
    _limit.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final v = double.tryParse(_limit.text.replaceAll(',', ''));
    if (v == null || v <= 0) return;
    final repo = BudgetsRepository();
    if (widget.budget != null && widget.budget!.category != _category) await repo.delete(widget.budget!.category);
    await repo.save(Budget(category: _category, monthlyLimit: v));
    ref.bumpData();
    if (mounted) Navigator.pop(context);
  }

  Future<void> _delete() async {
    await BudgetsRepository().delete(widget.budget!.category);
    ref.bumpData();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final options = Categories.names.where((n) => n != Categories.transfers && n != 'Salary & Income').toList();
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.xxl),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(widget.budget == null ? 'New budget' : 'Edit budget', style: context.text.titleLarge)),
          if (widget.budget != null)
            IconButton(tooltip: 'Delete budget', onPressed: _delete, icon: const Icon(Icons.delete_outline_rounded)),
        ]),
        const Gap(Space.lg),
        DropdownButtonFormField<String>(
          value: options.contains(_category) ? _category : options.first,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Category'),
          items: [for (final n in options) DropdownMenuItem(value: n, child: Text(n))],
          onChanged: (v) {
            if (v == null) return;
            setState(() {
              _category = v;
              _suggested = null;
            });
            _loadSuggestion();
          },
        ),
        const Gap(Space.md),
        TextField(
          controller: _limit,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9,]'))],
          decoration: InputDecoration(
            labelText: 'Monthly limit',
            prefixText: 'KES  ',
            helperText: _suggested == null ? null : 'Your 3-month average rounds to ${Fmt.kes(_suggested!)}',
          ),
        ),
        const Gap(Space.xl),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ]),
    );
  }
}
