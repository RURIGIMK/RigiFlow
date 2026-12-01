import 'package:flutter/material.dart';

import '../../core/design/design.dart';
import '../ai_agent/gemini_service.dart';

/// Runs the AI connection check and shows which step fails, with the fix.
Future<void> showAiCheck(BuildContext context) => showRFSheet<void>(context, builder: (_) => const _AiCheck());

class _AiCheck extends StatefulWidget {
  const _AiCheck();

  @override
  State<_AiCheck> createState() => _AiCheckState();
}

class _AiCheckState extends State<_AiCheck> {
  late Future<List<AiCheckStep>> _run = GeminiService().diagnose();

  @override
  Widget build(BuildContext context) {
    final c = context.rf;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.xxl),
      child: FutureBuilder<List<AiCheckStep>>(
        future: _run,
        builder: (context, snap) {
          final steps = snap.data;
          final appCheckFailed = steps != null && steps.isNotEmpty && !steps.first.ok;
          final geminiFailed = steps != null && steps.length > 1 && !steps[1].ok;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('AI connection', style: context.text.titleLarge),
            const Gap(Space.lg),
            if (steps == null)
              const Row(children: [
                SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                Gap(Space.md),
                Text('Checking…'),
              ])
            else
              for (final s in steps)
                Padding(
                  padding: const EdgeInsets.only(bottom: Space.md),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(s.ok ? Icons.check_circle_rounded : Icons.cancel_rounded, color: s.ok ? c.income : c.danger),
                    const Gap(Space.md),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(s.label, style: context.text.titleSmall),
                        SelectableText(s.detail, style: context.text.bodySmall),
                      ]),
                    ),
                  ]),
                ),
            if (appCheckFailed || geminiFailed) ...[
              const Gap(Space.sm),
              RFCard(
                color: c.surfaceHigh,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('How to fix', style: context.text.titleSmall),
                  const Gap(Space.sm),
                  Text(
                    '1. In the Firebase console (project rigiflow-d5c42), open AI Logic and press Get started. '
                    'Choose the Gemini Developer API.\n\n'
                    '2. Trust this phone in App Check. Connect it by USB and run:\n'
                    '   adb logcat | grep -i "debug secret"\n'
                    'then open RigiFlow and run this check again. Copy the code from the line '
                    '"Enter this debug secret into the allow list…".\n\n'
                    '3. Firebase console → App Check → Apps → com.rurigi.rigiflow → ⋮ → Manage debug tokens → Add. '
                    'Paste the code and save.\n\n'
                    'Reinstalling the app or clearing its data makes a new code, so repeat step 2 and 3 then.',
                    style: context.text.bodySmall?.copyWith(height: 1.5),
                  ),
                ]),
              ),
            ],
            const Gap(Space.lg),
            OutlinedButton(
              onPressed: steps == null ? null : () => setState(() => _run = GeminiService().diagnose()),
              child: const Text('Run again'),
            ),
          ]);
        },
      ),
    );
  }
}
