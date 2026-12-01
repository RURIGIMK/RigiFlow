import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../tokens.dart';

/// The base card: surface colour, hairline border, 20px radius.
class RFCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;
  final Gradient? gradient;
  final bool bordered;

  const RFCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(Space.lg),
    this.onTap,
    this.color,
    this.gradient,
    this.bordered = true,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.rf;
    final content = Padding(padding: padding, child: child);
    return Material(
      color: Colors.transparent,
      child: Ink(
        decoration: BoxDecoration(
          color: gradient == null ? (color ?? c.surface) : null,
          gradient: gradient,
          borderRadius: Radii.card,
          border: bordered ? Border.all(color: c.border) : null,
        ),
        child: onTap == null
            ? content
            : InkWell(
                borderRadius: Radii.card,
                onTap: () {
                  HapticFeedback.selectionClick();
                  onTap!();
                },
                child: content,
              ),
      ),
    );
  }
}

/// Section title with an optional trailing action ("See all").
class SectionHeader extends StatelessWidget {
  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;
  final EdgeInsetsGeometry padding;

  const SectionHeader(
    this.title, {
    super.key,
    this.actionLabel,
    this.onAction,
    this.padding = const EdgeInsets.fromLTRB(Space.page, Space.xxl, Space.sm, Space.sm),
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title, style: context.text.titleMedium),
            ),
          ),
          if (actionLabel != null)
            TextButton(onPressed: onAction, child: Text(actionLabel!)),
        ],
      ),
    );
  }
}

/// Round tinted icon used by tiles, chips and empty states.
class IconBadge extends StatelessWidget {
  final IconData icon;
  final Color color;
  final double size;
  const IconBadge(this.icon, {super.key, required this.color, this.size = 40});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: context.rf.tint(color), borderRadius: BorderRadius.circular(size * 0.32)),
      alignment: Alignment.center,
      child: Icon(icon, color: color, size: size * 0.5),
    );
  }
}

/// Small rounded label: "Due in 3 days", "Over budget", "Synced".
class StatusPill extends StatelessWidget {
  final String label;
  final Color color;
  final IconData? icon;
  const StatusPill(this.label, {super.key, required this.color, this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: context.rf.tint(color, 0.16), borderRadius: BorderRadius.circular(Radii.pill)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 12, color: color), const SizedBox(width: 4)],
          Text(label, style: context.text.labelSmall?.copyWith(color: color, letterSpacing: 0.2)),
        ],
      ),
    );
  }
}

/// Round action button with a label underneath, for quick-action rows.
class QuickAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;
  const QuickAction({super.key, required this.icon, required this.label, required this.onTap, this.color});

  @override
  Widget build(BuildContext context) {
    final c = context.rf;
    final tone = color ?? c.brand;
    return Semantics(
      button: true,
      label: label,
      child: InkWell(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        borderRadius: BorderRadius.circular(Radii.md),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.xs),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: c.tint(tone, 0.14),
                  borderRadius: BorderRadius.circular(Radii.md + 2),
                ),
                child: Icon(icon, color: tone),
              ),
              const Gap(Space.sm),
              ExcludeSemantics(child: Text(label, style: context.text.labelMedium?.copyWith(color: c.textPrimary))),
            ],
          ),
        ),
      ),
    );
  }
}

/// Settings-style row inside a card group.
class RFListRow extends StatelessWidget {
  final IconData icon;
  final Color? iconColor;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  const RFListRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: onTap,
      leading: IconBadge(icon, color: iconColor ?? context.rf.textSecondary, size: 36),
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle!),
      trailing: trailing ?? (onTap == null ? null : Icon(Icons.chevron_right_rounded, color: context.rf.textTertiary)),
    );
  }
}

/// Card that groups rows with dividers, like iOS/Material settings.
class RFGroup extends StatelessWidget {
  final List<Widget> children;
  const RFGroup({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    final items = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      items.add(children[i]);
      if (i < children.length - 1) items.add(Divider(indent: 68, color: context.rf.border));
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.page),
      child: RFCard(padding: const EdgeInsets.symmetric(vertical: Space.xs), child: Column(children: items)),
    );
  }
}

Future<T?> showRFSheet<T>(BuildContext context, {required WidgetBuilder builder, bool scrollable = true}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: scrollable,
    useSafeArea: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
      child: builder(ctx),
    ),
  );
}

void showToast(BuildContext context, String message, {IconData icon = Icons.check_circle_rounded}) {
  final c = context.rf;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Row(children: [
        Icon(icon, color: c.brand, size: 20),
        const Gap(Space.md),
        Expanded(child: Text(message)),
      ]),
    ));
}
