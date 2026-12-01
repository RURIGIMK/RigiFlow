import 'package:flutter/material.dart';

/// Semantic colour roles. Screens never use raw hex values: they ask for
/// a role ("income", "surfaceHigh") so light and dark stay consistent.
@immutable
class RFColors extends ThemeExtension<RFColors> {
  final Color background;
  final Color surface;
  final Color surfaceHigh;
  final Color border;
  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;
  final Color brand;
  final Color onBrand;
  final Color income;
  final Color expense;
  final Color savings;
  final Color warning;
  final Color danger;
  final Color info;

  const RFColors({
    required this.background,
    required this.surface,
    required this.surfaceHigh,
    required this.border,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.brand,
    required this.onBrand,
    required this.income,
    required this.expense,
    required this.savings,
    required this.warning,
    required this.danger,
    required this.info,
  });

  static const dark = RFColors(
    background: Color(0xFF0A0E17),
    surface: Color(0xFF111725),
    surfaceHigh: Color(0xFF182033),
    border: Color(0xFF232C42),
    textPrimary: Color(0xFFF3F5FA),
    textSecondary: Color(0xFF9BA5C0),
    textTertiary: Color(0xFF677089),
    brand: Color(0xFF1FE0A5),
    onBrand: Color(0xFF03140E),
    income: Color(0xFF34D399),
    expense: Color(0xFFFF7A6B),
    savings: Color(0xFF7AA2FF),
    warning: Color(0xFFFFC266),
    danger: Color(0xFFFF5D5D),
    info: Color(0xFF5CC8FF),
  );

  static const light = RFColors(
    background: Color(0xFFF5F7FB),
    surface: Color(0xFFFFFFFF),
    surfaceHigh: Color(0xFFF0F2F7),
    border: Color(0xFFE2E6EF),
    textPrimary: Color(0xFF0D1321),
    textSecondary: Color(0xFF566079),
    textTertiary: Color(0xFF8A93A8),
    brand: Color(0xFF00A877),
    onBrand: Color(0xFFFFFFFF),
    income: Color(0xFF0E9F6E),
    expense: Color(0xFFE5484D),
    savings: Color(0xFF3E63DD),
    warning: Color(0xFFB7791F),
    danger: Color(0xFFD92D20),
    info: Color(0xFF0B85C9),
  );

  /// A translucent tint of [c] for icon chips and subtle fills.
  Color tint(Color c, [double opacity = 0.14]) => c.withValues(alpha: opacity);

  @override
  RFColors copyWith({Color? brand}) => RFColors(
        background: background,
        surface: surface,
        surfaceHigh: surfaceHigh,
        border: border,
        textPrimary: textPrimary,
        textSecondary: textSecondary,
        textTertiary: textTertiary,
        brand: brand ?? this.brand,
        onBrand: onBrand,
        income: income,
        expense: expense,
        savings: savings,
        warning: warning,
        danger: danger,
        info: info,
      );

  @override
  RFColors lerp(ThemeExtension<RFColors>? other, double t) {
    if (other is! RFColors) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return RFColors(
      background: l(background, other.background),
      surface: l(surface, other.surface),
      surfaceHigh: l(surfaceHigh, other.surfaceHigh),
      border: l(border, other.border),
      textPrimary: l(textPrimary, other.textPrimary),
      textSecondary: l(textSecondary, other.textSecondary),
      textTertiary: l(textTertiary, other.textTertiary),
      brand: l(brand, other.brand),
      onBrand: l(onBrand, other.onBrand),
      income: l(income, other.income),
      expense: l(expense, other.expense),
      savings: l(savings, other.savings),
      warning: l(warning, other.warning),
      danger: l(danger, other.danger),
      info: l(info, other.info),
    );
  }
}

/// 4-pt spacing scale.
class Space {
  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 24;
  static const double xxxl = 32;

  /// Horizontal page gutter.
  static const double page = 20;
}

class Radii {
  static const double sm = 10;
  static const double md = 14;
  static const double lg = 20;
  static const double xl = 28;
  static const double pill = 999;

  static BorderRadius get card => BorderRadius.circular(lg);
}

class Motion {
  static const fast = Duration(milliseconds: 150);
  static const base = Duration(milliseconds: 250);
  static const slow = Duration(milliseconds: 400);
  static const curve = Curves.easeOutCubic;
}

extension RFThemeContext on BuildContext {
  RFColors get rf => Theme.of(this).extension<RFColors>() ?? RFColors.dark;
  TextTheme get text => Theme.of(this).textTheme;
}

/// Vertical or horizontal gap that reads better than SizedBox in lists.
class Gap extends StatelessWidget {
  final double size;
  const Gap(this.size, {super.key});
  @override
  Widget build(BuildContext context) => SizedBox(width: size, height: size);
}
