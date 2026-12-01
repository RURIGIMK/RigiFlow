import 'package:flutter/material.dart';

import '../../core/design/design.dart';
import '../insights/insights_screen.dart' show plainText;
import '../settings/ai_check_sheet.dart';
import 'finance_agent.dart';
import 'gemini_service.dart';

class _Msg {
  final String text;
  final bool mine;
  final bool error;
  const _Msg(this.text, {this.mine = false, this.error = false});
}

/// Chat over your own data. The model calls tools that query the local
/// database and gets back totals only, so it can't invent numbers.
class AskScreen extends StatefulWidget {
  const AskScreen({super.key});

  @override
  State<AskScreen> createState() => _AskScreenState();
}

class _AskScreenState extends State<AskScreen> {
  final _agent = FinanceAgent();
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _messages = <_Msg>[];
  bool _thinking = false;

  static const _starters = [
    'How much did I spend on food this month?',
    'Am I on track with my budgets?',
    'Which bills are still unpaid?',
    'How much do I need to save monthly for my goals?',
    'Compare my spending this month with last month',
  ];

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send(String text) async {
    final q = text.trim();
    if (q.isEmpty || _thinking) return;
    _input.clear();
    setState(() {
      _messages.add(_Msg(q, mine: true));
      _thinking = true;
    });
    _scrollToEnd();
    try {
      final a = await _agent.ask(q);
      if (mounted) setState(() => _messages.add(_Msg(plainText(a))));
    } catch (e) {
      final msg = e is GeminiException ? e.message : GeminiService.describe(e);
      if (mounted) setState(() => _messages.add(_Msg(msg, error: true)));
    } finally {
      if (mounted) setState(() => _thinking = false);
      _scrollToEnd();
    }
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent, duration: Motion.base, curve: Motion.curve);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.rf;
    return Scaffold(
      appBar: AppBar(title: const Text('Ask RigiFlow'), actions: [
        IconButton(
          tooltip: 'Check AI connection',
          icon: const Icon(Icons.health_and_safety_outlined),
          onPressed: () => showAiCheck(context),
        ),
      ]),
      body: Column(children: [
        Expanded(
          child: _messages.isEmpty
              ? ListView(padding: const EdgeInsets.all(Space.page), children: [
                  const Gap(Space.xl),
                  Center(child: IconBadge(Icons.auto_awesome_rounded, color: c.brand, size: 56)),
                  const Gap(Space.lg),
                  Text('Ask about your money', textAlign: TextAlign.center, style: context.text.titleLarge),
                  const Gap(Space.xs),
                  Text(
                    'Answers come from your own transactions, budgets, bills and goals on this phone. '
                    'Only the totals needed for an answer are sent to Gemini.',
                    textAlign: TextAlign.center,
                    style: context.text.bodySmall,
                  ),
                  const Gap(Space.xl),
                  Wrap(spacing: Space.sm, runSpacing: Space.sm, alignment: WrapAlignment.center, children: [
                    for (final s in _starters) ActionChip(label: Text(s), onPressed: () => _send(s)),
                  ]),
                ])
              : ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(Space.page, Space.md, Space.page, Space.md),
                  itemCount: _messages.length + (_thinking ? 1 : 0),
                  itemBuilder: (_, i) {
                    if (i == _messages.length) return const _Bubble(_Msg('…'), typing: true);
                    return _Bubble(_messages[i]);
                  },
                ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Space.page, Space.sm, Space.sm, Space.sm),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: _input,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.send,
                  onSubmitted: _send,
                  decoration: const InputDecoration(hintText: 'Ask anything about your money'),
                ),
              ),
              const Gap(Space.xs),
              IconButton.filled(
                tooltip: 'Send',
                onPressed: _thinking ? null : () => _send(_input.text),
                icon: const Icon(Icons.arrow_upward_rounded),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _Bubble extends StatelessWidget {
  final _Msg msg;
  final bool typing;
  const _Bubble(this.msg, {this.typing = false});

  @override
  Widget build(BuildContext context) {
    final c = context.rf;
    final bg = msg.mine ? c.brand : (msg.error ? c.tint(c.danger) : c.surfaceHigh);
    final fg = msg.mine ? c.onBrand : (msg.error ? c.danger : c.textPrimary);
    return Align(
      alignment: msg.mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: Space.sm),
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.8),
        padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.md),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(Radii.lg),
            topRight: const Radius.circular(Radii.lg),
            bottomLeft: Radius.circular(msg.mine ? Radii.lg : 4),
            bottomRight: Radius.circular(msg.mine ? 4 : Radii.lg),
          ),
        ),
        child: typing
            ? SizedBox(width: 24, height: 16, child: LinearProgressIndicator(color: c.textTertiary, backgroundColor: Colors.transparent))
            : SelectableText(msg.text, style: context.text.bodyMedium?.copyWith(color: fg, height: 1.45)),
      ),
    );
  }
}
