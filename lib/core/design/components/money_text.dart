import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../settings/app_settings.dart';
import '../app_theme.dart';
import '../format.dart';
import '../tokens.dart';

enum MoneyTone { neutral, income, expense, auto }

/// Every amount in the app goes through this widget so that:
/// - figures are tabular and consistently formatted,
/// - "Hide amounts" masks them all at once,
/// - screen readers hear "1,250 shillings" rather than "K E S".
class MoneyText extends ConsumerWidget {
  final num amount;
  final double size;
  final FontWeight weight;
  final MoneyTone tone;
  final bool signed;
  final bool cents;
  final bool compact;
  final Color? color;
  final TextAlign? textAlign;

  const MoneyText(
    this.amount, {
    super.key,
    this.size = 16,
    this.weight = FontWeight.w600,
    this.tone = MoneyTone.neutral,
    this.signed = false,
    this.cents = false,
    this.compact = false,
    this.color,
    this.textAlign,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hidden = ref.watch(hideAmountsProvider);
    final c = context.rf;
    Color resolved;
    switch (tone) {
      case MoneyTone.income:
        resolved = c.income;
      case MoneyTone.expense:
        resolved = c.textPrimary;
      case MoneyTone.auto:
        resolved = amount >= 0 ? c.income : c.textPrimary;
      case MoneyTone.neutral:
        resolved = c.textPrimary;
    }
    final text = hidden
        ? 'KES ••••'
        : signed
            ? Fmt.signedKes(amount, cents: cents)
            : compact
                ? Fmt.compactKes(amount)
                : Fmt.kes(amount, cents: cents);
    return Semantics(
      label: hidden ? 'Amount hidden' : '${amount < 0 ? 'minus ' : ''}${Fmt.number(amount.abs())} shillings',
      excludeSemantics: true,
      child: AnimatedSwitcher(
        duration: Motion.fast,
        child: Text(
          text,
          key: ValueKey(text),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: textAlign,
          style: RFTheme.money(size, weight: weight, color: color ?? resolved),
        ),
      ),
    );
  }
}

/// A big number that counts up to its value when it first appears.
class AnimatedMoney extends ConsumerWidget {
  final double amount;
  final double size;
  final Color? color;
  const AnimatedMoney(this.amount, {super.key, this.size = 36, this.color});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hidden = ref.watch(hideAmountsProvider);
    final style = RFTheme.money(size, weight: FontWeight.w700, color: color ?? context.rf.textPrimary);
    if (hidden) return Text('KES ••••', style: style);
    return Semantics(
      label: '${Fmt.number(amount)} shillings',
      excludeSemantics: true,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: amount),
        duration: const Duration(milliseconds: 700),
        curve: Motion.curve,
        builder: (_, v, __) => FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(Fmt.kes(v), style: style),
        ),
      ),
    );
  }
}
