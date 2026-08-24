import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../../core/theme.dart';
import '../../shared/widgets/flow_ribbon_background.dart';
import 'report_generator.dart';
import 'gemini_service.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  final ReportGenerator _generator = ReportGenerator();
  ReportPeriod _period = ReportPeriod.thisWeek;
  bool _loading = false;
  String? _report;
  String? _error;

  Future<void> _generate() async {
    setState(() {
      _loading = true;
      _error = null;
      _report = null;
    });
    try {
      final report = await _generator.generateReport(_period);
      if (!mounted) return;
      setState(() => _report = report);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e is GeminiException ? e.message : 'Something went wrong: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('AI Report')),
      body: FlowRibbonBackground(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: _periodChip('This Week', ReportPeriod.thisWeek)),
                    const SizedBox(width: 8),
                    Expanded(child: _periodChip('This Month', ReportPeriod.thisMonth)),
                  ],
                ),
                const SizedBox(height: 16),
                ElevatedButton.icon(
                  onPressed: _loading ? null : _generate,
                  icon: const Icon(Icons.auto_awesome),
                  label: Text(_loading ? 'Generating...' : 'Generate Report'),
                ),
                const SizedBox(height: 20),
                Expanded(child: SingleChildScrollView(child: _buildContent(context))),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _periodChip(String label, ReportPeriod value) {
    final selected = _period == value;
    return ChoiceChip(
      label: Center(child: Text(label)),
      selected: selected,
      onSelected: (_) => setState(() => _period = value),
      backgroundColor: AppColors.surface,
      selectedColor: AppColors.flow,
      labelStyle: TextStyle(color: selected ? AppColors.ink : AppColors.textPrimary),
    );
  }

  Widget _buildContent(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.only(top: 40),
        child: Center(child: CircularProgressIndicator(color: AppColors.flow)),
      );
    }
    if (_error != null) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.alert.withOpacity(0.1),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(_error!, style: const TextStyle(color: AppColors.alert)),
      );
    }
    if (_report == null) {
      return Padding(
        padding: const EdgeInsets.only(top: 40),
        child: Center(
          child: Text(
            'Tap Generate Report for a plain-English summary of your spending.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
      );
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(18)),
      child: Text(_report!, style: const TextStyle(height: 1.5, fontSize: 15)),
    ).animate().fadeIn(duration: 400.ms);
  }
}