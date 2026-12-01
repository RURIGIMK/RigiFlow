import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../tokens.dart';
import 'surfaces.dart';

/// Friendly empty state: icon, one-line title, a sentence, optional action.
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool compact;

  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.rf;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: Space.xxxl, vertical: compact ? Space.xl : Space.xxxl * 1.5),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconBadge(icon, color: c.brand, size: compact ? 48 : 64),
          const Gap(Space.lg),
          Text(title, style: context.text.titleMedium, textAlign: TextAlign.center),
          const Gap(Space.xs),
          Text(message, style: context.text.bodyMedium, textAlign: TextAlign.center),
          if (actionLabel != null) ...[
            const Gap(Space.lg),
            FilledButton.tonal(
              onPressed: onAction,
              style: FilledButton.styleFrom(
                backgroundColor: c.tint(c.brand, 0.16),
                foregroundColor: c.brand,
                minimumSize: const Size(0, 44),
              ),
              child: Text(actionLabel!),
            ),
          ],
        ],
      ),
    );
  }
}

class ErrorState extends StatelessWidget {
  final String message;
  final VoidCallback? onRetry;
  const ErrorState({super.key, required this.message, this.onRetry});

  @override
  Widget build(BuildContext context) {
    final c = context.rf;
    return Padding(
      padding: const EdgeInsets.all(Space.xxl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconBadge(Icons.error_outline_rounded, color: c.danger, size: 52),
          const Gap(Space.md),
          Text('Something went wrong', style: context.text.titleMedium),
          const Gap(Space.xs),
          Text(message, style: context.text.bodySmall, textAlign: TextAlign.center, maxLines: 4),
          if (onRetry != null) ...[
            const Gap(Space.md),
            TextButton(onPressed: onRetry, child: const Text('Try again')),
          ],
        ],
      ),
    );
  }
}

/// Shimmering placeholder block shown while data loads.
class Skeleton extends StatefulWidget {
  final double height;
  final double? width;
  final double radius;
  const Skeleton({super.key, this.height = 16, this.width, this.radius = Radii.sm});

  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.rf;
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) => Container(
        height: widget.height,
        width: widget.width,
        decoration: BoxDecoration(
          color: Color.lerp(c.surfaceHigh, c.border, _c.value * 0.6),
          borderRadius: BorderRadius.circular(widget.radius),
        ),
      ),
    );
  }
}

/// A column of skeleton rows mimicking a list of transactions.
class SkeletonList extends StatelessWidget {
  final int rows;
  const SkeletonList({super.key, this.rows = 6});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.page, vertical: Space.md),
      child: Column(
        children: List.generate(
          rows,
          (_) => const Padding(
            padding: EdgeInsets.symmetric(vertical: Space.sm),
            child: Row(children: [
              Skeleton(height: 40, width: 40, radius: 12),
              Gap(Space.md),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Skeleton(height: 14, width: 160),
                  Gap(Space.sm),
                  Skeleton(height: 10, width: 90),
                ]),
              ),
              Skeleton(height: 14, width: 70),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Renders a Riverpod [AsyncValue] with the app's loading and error
/// states. Keeps showing previous data while refreshing.
class AsyncView<T> extends StatelessWidget {
  final AsyncValue<T> value;
  final Widget Function(T data) data;
  final Widget? loading;
  final VoidCallback? onRetry;

  const AsyncView({super.key, required this.value, required this.data, this.loading, this.onRetry});

  @override
  Widget build(BuildContext context) {
    return value.when(
      skipLoadingOnRefresh: true,
      skipLoadingOnReload: true,
      data: data,
      loading: () => loading ?? const SkeletonList(),
      error: (e, _) => ErrorState(message: '$e', onRetry: onRetry),
    );
  }
}
