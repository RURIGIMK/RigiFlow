import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/providers.dart';
import '../ingestion/ingestion_pipeline.dart';
import 'mpesa_launcher.dart';
import 'pay_models.dart';
import 'pay_repository.dart';

Future<void> showPaySheet(BuildContext context, {required Payee payee, Bill? bill, double? amount}) =>
    showRFSheet<void>(context, builder: (_) => PaySheet(payee: payee, bill: bill, initialAmount: amount));

enum _Stage { prepare, waiting, confirmed }

/// Prepare → hand off to M-PESA → wait for the confirmation SMS.
///
/// Tapping "Open M-PESA" records a payment intent and copies the
/// business/till/phone number. When the confirmation SMS arrives (on this
/// phone, within 30 minutes, same amount) the sheet flips to "Paid" and
/// the transaction is filed under the payee's category.
class PaySheet extends ConsumerStatefulWidget {
  final Payee payee;
  final Bill? bill;
  final double? initialAmount;
  const PaySheet({super.key, required this.payee, this.bill, this.initialAmount});

  @override
  ConsumerState<PaySheet> createState() => _PaySheetState();
}

class _PaySheetState extends ConsumerState<PaySheet> with WidgetsBindingObserver {
  late final _amount = TextEditingController(
    text: _initial == null ? '' : _initial!.toStringAsFixed(_initial! % 1 == 0 ? 0 : 2),
  );
  double? get _initial => widget.initialAmount ?? widget.bill?.amount ?? widget.payee.defaultAmount;

  _Stage _stage = _Stage.prepare;
  PaymentIntent? _intent;
  StreamSubscription<IngestOutcome>? _sub;
  Timer? _poll;
  String? _handoffNote;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  /// While you're in the M-PESA app the SMS is usually handled by the
  /// background isolate, so the confirmation is read back from the
  /// database when you return (and every few seconds while waiting).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkConfirmed();
  }

  Future<void> _checkConfirmed() async {
    final id = _intent?.id;
    if (id == null || _stage != _Stage.waiting) return;
    final latest = await PayRepository().getIntent(id);
    if (latest?.status == IntentStatus.confirmed && mounted) {
      HapticFeedback.mediumImpact();
      _poll?.cancel();
      setState(() => _stage = _Stage.confirmed);
      ref.bumpData();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    _sub?.cancel();
    _amount.dispose();
    super.dispose();
  }

  double? get _parsedAmount => double.tryParse(_amount.text.replaceAll(',', ''));

  void _copy(String label, String value) {
    Clipboard.setData(ClipboardData(text: value));
    HapticFeedback.lightImpact();
    showToast(context, '$label copied');
  }

  Future<void> _handOff({bool ussd = false}) async {
    final amount = _parsedAmount;
    if (amount == null || amount <= 0) {
      showToast(context, 'Enter an amount first', icon: Icons.info_rounded);
      return;
    }
    final p = widget.payee;
    _intent = await PayRepository().createIntent(PaymentIntent(
      payeeId: p.id!,
      billId: widget.bill?.id,
      amount: amount,
      createdAt: DateTime.now(),
    ));
    // The number you'll type first goes on the clipboard.
    await Clipboard.setData(ClipboardData(text: p.number));

    _sub?.cancel();
    _sub = IngestionPipeline.events.listen((e) {
      if (e.confirmedIntent?.id == _intent?.id && mounted) {
        HapticFeedback.mediumImpact();
        setState(() => _stage = _Stage.confirmed);
        ref.bumpData();
      }
    });

    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 4), (_) => _checkConfirmed());

    final result = ussd ? await MpesaLauncher.dialUssd() : await MpesaLauncher.openMpesa();
    if (!mounted) return;
    setState(() {
      _stage = _Stage.waiting;
      _handoffNote = switch (result) {
        HandoffResult.mpesaApp => 'Opened the M-PESA app. ${p.kind.numberLabel} is copied.',
        HandoffResult.mySafaricomApp => 'Opened My Safaricom. ${p.kind.numberLabel} is copied.',
        HandoffResult.ussdDialer => 'Dialer opened with *334#. Press call to start.',
        HandoffResult.failed => 'Couldn\'t open M-PESA. Pay from your SIM menu, the details are below.',
      };
    });
  }

  Future<void> _cancel() async {
    if (_intent?.id != null) await PayRepository().cancelIntent(_intent!.id!);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.rf;
    final p = widget.payee;
    final amountText = _parsedAmount == null ? '-' : Fmt.kes(_parsedAmount!);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.xxl),
      child: AnimatedSwitcher(
        duration: Motion.base,
        child: switch (_stage) {
          _Stage.confirmed => Column(
              key: const ValueKey('done'),
              children: [
                const Gap(Space.xl),
                IconBadge(Icons.check_rounded, color: c.income, size: 72),
                const Gap(Space.lg),
                Text('Paid', style: context.text.headlineMedium),
                const Gap(Space.xs),
                Text('$amountText to ${p.name}. Saved to Activity${p.category == null ? '' : ' under ${p.category}'}.',
                    style: context.text.bodyMedium, textAlign: TextAlign.center),
                const Gap(Space.xl),
                SizedBox(width: double.infinity, child: FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Done'))),
              ],
            ),
          _ => Column(
              key: const ValueKey('prepare'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  IconBadge(_kindIcon(p.kind), color: c.brand, size: 48),
                  const Gap(Space.md),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(p.name, style: context.text.titleLarge, maxLines: 1, overflow: TextOverflow.ellipsis),
                      Text(p.kind.label, style: context.text.bodyMedium),
                    ]),
                  ),
                ]),
                const Gap(Space.xl),
                TextField(
                  controller: _amount,
                  enabled: _stage == _Stage.prepare,
                  autofocus: _initial == null,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                  onChanged: (_) => setState(() {}),
                  style: RFTheme.money(32, color: c.textPrimary),
                  decoration: const InputDecoration(prefixText: 'KES  ', hintText: '0', labelText: 'Amount'),
                ),
                const Gap(Space.lg),
                RFCard(
                  padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.xs),
                  child: Column(children: [
                    _CopyRow(label: p.kind.numberLabel, value: p.number, onCopy: () => _copy(p.kind.numberLabel, p.number)),
                    if (p.kind == PayeeKind.paybill && (p.accountRef?.isNotEmpty ?? false)) ...[
                      Divider(color: c.border),
                      _CopyRow(label: 'Account number', value: p.accountRef!, onCopy: () => _copy('Account number', p.accountRef!)),
                    ],
                    Divider(color: c.border),
                    _CopyRow(
                      label: 'Amount',
                      value: amountText,
                      onCopy: _parsedAmount == null ? null : () => _copy('Amount', _parsedAmount!.toStringAsFixed(0)),
                    ),
                  ]),
                ),
                const Gap(Space.md),
                Text('In M-PESA: ${p.kind.steps(p.number, p.accountRef, amountText).join('  →  ')}',
                    style: context.text.bodySmall),
                const Gap(Space.xl),
                if (_stage == _Stage.waiting) ...[
                  RFCard(
                    color: c.tint(c.brand, 0.08),
                    child: Row(children: [
                      const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4)),
                      const Gap(Space.md),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('Waiting for M-PESA confirmation', style: context.text.titleSmall),
                          if (_handoffNote != null) Text(_handoffNote!, style: context.text.bodySmall),
                        ]),
                      ),
                    ]),
                  ),
                  const Gap(Space.md),
                  Row(children: [
                    Expanded(child: OutlinedButton(onPressed: () => _handOff(), child: const Text('Open again'))),
                    const Gap(Space.md),
                    Expanded(child: TextButton(onPressed: _cancel, child: const Text('Cancel'))),
                  ]),
                ] else ...[
                  FilledButton.icon(
                    onPressed: () => _handOff(),
                    icon: const Icon(Icons.open_in_new_rounded),
                    label: const Text('Open M-PESA'),
                  ),
                  const Gap(Space.sm),
                  TextButton(onPressed: () => _handOff(ussd: true), child: const Text('Use *334# instead')),
                ],
                const Gap(Space.sm),
                Row(children: [
                  Icon(Icons.lock_rounded, size: 14, color: c.textTertiary),
                  const Gap(Space.xs),
                  Expanded(
                    child: Text('You confirm with your M-PESA PIN in Safaricom\'s app. RigiFlow never sees your PIN or moves money.',
                        style: context.text.bodySmall),
                  ),
                ]),
              ],
            ),
        },
      ),
    );
  }
}

IconData _kindIcon(PayeeKind k) => switch (k) {
      PayeeKind.paybill => Icons.receipt_long_rounded,
      PayeeKind.till => Icons.storefront_rounded,
      PayeeKind.pochi => Icons.shopping_bag_rounded,
      PayeeKind.phone => Icons.person_rounded,
    };

IconData payeeKindIcon(PayeeKind k) => _kindIcon(k);

class _CopyRow extends StatelessWidget {
  final String label;
  final String value;
  final VoidCallback? onCopy;
  const _CopyRow({required this.label, required this.value, this.onCopy});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.xs),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: context.text.bodySmall),
            Text(value, style: RFTheme.money(17, color: context.rf.textPrimary)),
          ]),
        ),
        if (onCopy != null)
          IconButton(tooltip: 'Copy $label', onPressed: onCopy, icon: const Icon(Icons.copy_rounded, size: 20)),
      ]),
    );
  }
}
