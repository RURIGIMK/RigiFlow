import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../tokens.dart';

/// Thin line with a soft fill, for "spend this month" style trends.
class Sparkline extends StatelessWidget {
  final List<double> values;
  final Color? color;
  final double height;
  const Sparkline({super.key, required this.values, this.color, this.height = 48});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(painter: _SparkPainter(values, color ?? context.rf.brand)),
    );
  }
}

class _SparkPainter extends CustomPainter {
  final List<double> values;
  final Color color;
  _SparkPainter(this.values, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    final maxV = values.reduce(math.max);
    final minV = values.reduce(math.min);
    final span = (maxV - minV).abs() < 1e-9 ? 1 : maxV - minV;
    final dx = size.width / (values.length - 1);
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = i * dx;
      final y = size.height - ((values[i] - minV) / span) * (size.height - 4) - 2;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        final px = (i - 1) * dx;
        final py = size.height - ((values[i - 1] - minV) / span) * (size.height - 4) - 2;
        path.cubicTo(px + dx / 2, py, x - dx / 2, y, x, y);
      }
    }
    final fill = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.28), color.withValues(alpha: 0)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _SparkPainter old) => old.values != values || old.color != color;
}

/// Month-to-date cumulative spend (solid) with the projection to month
/// end (dashed) and its confidence band, plus an optional budget line.
class ForecastChart extends StatelessWidget {
  final List<double> cumulative;
  final int daysInMonth;
  final double projected;
  final double lower;
  final double upper;
  final double? budget;
  final double height;

  const ForecastChart({
    super.key,
    required this.cumulative,
    required this.daysInMonth,
    required this.projected,
    required this.lower,
    required this.upper,
    this.budget,
    this.height = 160,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.rf;
    return Semantics(
      label: 'Spending chart: ${cumulative.isEmpty ? 0 : cumulative.last.round()} so far, projected ${projected.round()} by month end',
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(
          painter: _ForecastPainter(
            cumulative: cumulative,
            daysInMonth: daysInMonth,
            projected: projected,
            lower: lower,
            upper: upper,
            budget: budget,
            line: c.brand,
            band: c.brand.withValues(alpha: 0.12),
            grid: c.border,
            budgetColor: c.warning,
          ),
        ),
      ),
    );
  }
}

class _ForecastPainter extends CustomPainter {
  final List<double> cumulative;
  final int daysInMonth;
  final double projected, lower, upper;
  final double? budget;
  final Color line, band, grid, budgetColor;

  _ForecastPainter({
    required this.cumulative,
    required this.daysInMonth,
    required this.projected,
    required this.lower,
    required this.upper,
    required this.budget,
    required this.line,
    required this.band,
    required this.grid,
    required this.budgetColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final maxY = [upper, projected, budget ?? 0, if (cumulative.isNotEmpty) cumulative.last].reduce(math.max) * 1.08;
    if (maxY <= 0 || daysInMonth < 2) return;
    double x(num day) => (day / (daysInMonth - 1)) * size.width;
    double y(double v) => size.height - (v / maxY) * size.height;

    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var i = 1; i <= 3; i++) {
      final gy = size.height * i / 4;
      canvas.drawLine(Offset(0, gy), Offset(size.width, gy), gridPaint);
    }

    if (budget != null && budget! > 0) {
      _dashed(canvas, Offset(0, y(budget!)), Offset(size.width, y(budget!)),
          Paint()
            ..color = budgetColor
            ..strokeWidth = 1.2);
    }

    if (cumulative.isEmpty) return;
    final lastDay = cumulative.length - 1;
    final last = cumulative.last;

    // Confidence band from today to month end.
    final bandPath = Path()
      ..moveTo(x(lastDay), y(last))
      ..lineTo(x(daysInMonth - 1), y(upper))
      ..lineTo(x(daysInMonth - 1), y(lower))
      ..close();
    canvas.drawPath(bandPath, Paint()..color = band);

    _dashed(canvas, Offset(x(lastDay), y(last)), Offset(x(daysInMonth - 1), y(projected)),
        Paint()
          ..color = line.withValues(alpha: 0.7)
          ..strokeWidth = 2);

    final path = Path()..moveTo(x(0), y(cumulative.first));
    for (var i = 1; i < cumulative.length; i++) {
      path.lineTo(x(i), y(cumulative[i]));
    }
    final fill = Path.from(path)
      ..lineTo(x(lastDay), size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [line.withValues(alpha: 0.25), line.withValues(alpha: 0)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..strokeWidth = 2.4
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawCircle(Offset(x(lastDay), y(last)), 4.5, Paint()..color = line);
  }

  void _dashed(Canvas canvas, Offset a, Offset b, Paint p) {
    const dash = 5.0, gap = 4.0;
    final total = (b - a).distance;
    if (total == 0) return;
    final dir = (b - a) / total;
    var d = 0.0;
    while (d < total) {
      final s = a + dir * d;
      final e = a + dir * math.min(d + dash, total);
      canvas.drawLine(s, e, p);
      d += dash + gap;
    }
  }

  @override
  bool shouldRepaint(covariant _ForecastPainter old) => true;
}

class DonutSlice {
  final double value;
  final Color color;
  final String label;
  const DonutSlice(this.value, this.color, this.label);
}

/// Donut with rounded gaps between slices and a centre label.
class DonutChart extends StatelessWidget {
  final List<DonutSlice> slices;
  final Widget? center;
  final double size;
  final double thickness;
  const DonutChart({super.key, required this.slices, this.center, this.size = 160, this.thickness = 18});

  @override
  Widget build(BuildContext context) {
    final total = slices.fold<double>(0, (s, e) => s + e.value);
    return Semantics(
      label: slices.map((s) => '${s.label} ${total == 0 ? 0 : (s.value / total * 100).round()} percent').join(', '),
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 700),
              curve: Motion.curve,
              builder: (_, t, __) => CustomPaint(
                size: Size.square(size),
                painter: _DonutPainter(slices, thickness, t, context.rf.surfaceHigh),
              ),
            ),
            if (center != null) center!,
          ],
        ),
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  final List<DonutSlice> slices;
  final double thickness;
  final double t;
  final Color track;
  _DonutPainter(this.slices, this.thickness, this.t, this.track);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(thickness / 2, thickness / 2, size.width - thickness, size.height - thickness);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = thickness
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, 0, math.pi * 2, false, base..color = track);
    final total = slices.fold<double>(0, (s, e) => s + e.value);
    if (total <= 0) return;
    const gap = 0.06;
    var start = -math.pi / 2;
    for (final s in slices) {
      final sweep = (s.value / total) * math.pi * 2 * t;
      if (sweep > gap) {
        canvas.drawArc(rect, start + gap / 2, sweep - gap, false, base..color = s.color);
      }
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter old) => old.t != t || old.slices != slices;
}

/// Horizontal progress meter with a marker for "where you should be"
/// (e.g. how far through the month it is).
class Meter extends StatelessWidget {
  final double fraction;
  final Color color;
  final double? marker;
  final double height;
  const Meter({super.key, required this.fraction, required this.color, this.marker, this.height = 8});

  @override
  Widget build(BuildContext context) {
    final c = context.rf;
    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth;
      return SizedBox(
        height: height + 6,
        child: Stack(
          alignment: Alignment.centerLeft,
          children: [
            Container(
              height: height,
              decoration: BoxDecoration(color: c.surfaceHigh, borderRadius: BorderRadius.circular(height)),
            ),
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: fraction.clamp(0, 1)),
              duration: Motion.slow,
              curve: Motion.curve,
              builder: (_, v, __) => Container(
                height: height,
                width: w * v,
                decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(height)),
              ),
            ),
            if (marker != null)
              Positioned(
                left: (w * marker!.clamp(0, 1)) - 1,
                child: Container(width: 2, height: height + 6, color: c.textSecondary.withValues(alpha: 0.6)),
              ),
          ],
        ),
      );
    });
  }
}

/// Circular progress with a centre child, used by goals.
class ProgressRing extends StatelessWidget {
  final double fraction;
  final Color color;
  final double size;
  final Widget? child;
  const ProgressRing({super.key, required this.fraction, required this.color, this.size = 56, this.child});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(alignment: Alignment.center, children: [
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: fraction.clamp(0, 1)),
          duration: Motion.slow,
          curve: Motion.curve,
          builder: (_, v, __) => CircularProgressIndicator(
            value: v,
            strokeWidth: 5,
            strokeCap: StrokeCap.round,
            color: color,
            backgroundColor: context.rf.surfaceHigh,
          ),
        ),
        if (child != null) child!,
      ]),
    );
  }
}

/// Simple vertical bars for income vs spend by month.
class MonthBars extends StatelessWidget {
  final List<String> labels;
  final List<double> income;
  final List<double> spend;
  final double height;
  const MonthBars({super.key, required this.labels, required this.income, required this.spend, this.height = 140});

  @override
  Widget build(BuildContext context) {
    final c = context.rf;
    final maxV = [...income, ...spend, 1.0].reduce(math.max);
    return SizedBox(
      height: height + 22,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: List.generate(labels.length, (i) {
          Widget bar(double v, Color col) => Expanded(
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: v / maxV),
                  duration: Motion.slow,
                  curve: Motion.curve,
                  builder: (_, f, __) => Container(
                    height: math.max(2, height * f),
                    decoration: BoxDecoration(color: col, borderRadius: BorderRadius.circular(4)),
                  ),
                ),
              );
          return Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    bar(income[i], c.income),
                    const SizedBox(width: 3),
                    bar(spend[i], c.expense),
                  ]),
                  const Gap(6),
                  Text(labels[i], style: context.text.bodySmall),
                ],
              ),
            ),
          );
        }),
      ),
    );
  }
}
