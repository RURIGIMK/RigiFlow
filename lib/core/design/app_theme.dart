
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import 'tokens.dart';

/// Builds the light and dark themes from [RFColors].
///
/// Type: Space Grotesk for display and titles (the brand voice), Inter
/// for everything else. Money always uses tabular figures so columns of
/// amounts line up.
class RFTheme {
  /// Tests turn this off so no fonts are fetched over the network.
  static bool useGoogleFonts = true;

  static const _tabular = [FontFeature.tabularFigures()];

  static TextStyle _display(double size, FontWeight w, Color c, {double ls = -0.5}) {
    final base = TextStyle(fontSize: size, fontWeight: w, color: c, letterSpacing: ls, height: 1.15);
    return useGoogleFonts ? GoogleFonts.spaceGrotesk(textStyle: base) : base;
  }

  static TextStyle _body(double size, FontWeight w, Color c, {double ls = 0, double height = 1.4}) {
    final base = TextStyle(fontSize: size, fontWeight: w, color: c, letterSpacing: ls, height: height);
    return useGoogleFonts ? GoogleFonts.inter(textStyle: base) : base;
  }

  /// Amount style: tabular figures, tight tracking.
  static TextStyle money(double size, {FontWeight weight = FontWeight.w600, Color? color}) {
    final base = TextStyle(
      fontSize: size,
      fontWeight: weight,
      color: color,
      letterSpacing: size >= 24 ? -0.8 : -0.2,
      fontFeatures: _tabular,
      height: 1.1,
    );
    return useGoogleFonts ? GoogleFonts.inter(textStyle: base) : base;
  }

  static ThemeData build(Brightness brightness) {
    final c = brightness == Brightness.dark ? RFColors.dark : RFColors.light;
    final scheme = ColorScheme.fromSeed(seedColor: c.brand, brightness: brightness).copyWith(
      primary: c.brand,
      onPrimary: c.onBrand,
      secondary: c.savings,
      surface: c.surface,
      onSurface: c.textPrimary,
      onSurfaceVariant: c.textSecondary,
      error: c.danger,
      outline: c.border,
      outlineVariant: c.border,
      surfaceContainerHighest: c.surfaceHigh,
      surfaceContainerHigh: c.surfaceHigh,
      surfaceContainer: c.surface,
      surfaceContainerLow: c.surface,
    );

    final text = TextTheme(
      displayLarge: _display(40, FontWeight.w600, c.textPrimary, ls: -1.2),
      displayMedium: _display(32, FontWeight.w600, c.textPrimary, ls: -1),
      displaySmall: _display(28, FontWeight.w600, c.textPrimary, ls: -0.8),
      headlineLarge: _display(28, FontWeight.w600, c.textPrimary),
      headlineMedium: _display(24, FontWeight.w600, c.textPrimary),
      headlineSmall: _display(20, FontWeight.w600, c.textPrimary, ls: -0.3),
      titleLarge: _body(18, FontWeight.w600, c.textPrimary, ls: -0.2),
      titleMedium: _body(16, FontWeight.w600, c.textPrimary, ls: -0.1),
      titleSmall: _body(14, FontWeight.w600, c.textPrimary),
      bodyLarge: _body(16, FontWeight.w400, c.textPrimary),
      bodyMedium: _body(14, FontWeight.w400, c.textSecondary),
      bodySmall: _body(12, FontWeight.w400, c.textTertiary),
      labelLarge: _body(14, FontWeight.w600, c.textPrimary, ls: 0.1),
      labelMedium: _body(12, FontWeight.w600, c.textSecondary, ls: 0.2),
      labelSmall: _body(11, FontWeight.w600, c.textTertiary, ls: 0.6),
    );

    final buttonShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md));

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: c.background,
      canvasColor: c.background,
      textTheme: text,
      extensions: [c],
      splashFactory: InkSparkle.splashFactory,
      visualDensity: VisualDensity.standard,
      dividerTheme: DividerThemeData(color: c.border, thickness: 1, space: 1),
      iconTheme: IconThemeData(color: c.textSecondary, size: 22),
      appBarTheme: AppBarTheme(
        backgroundColor: c.background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: text.titleLarge,
        iconTheme: IconThemeData(color: c.textPrimary),
        systemOverlayStyle: brightness == Brightness.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: c.tint(c.brand, 0.16),
        height: 68,
        elevation: 0,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
              color: s.contains(WidgetState.selected) ? c.brand : c.textTertiary,
              size: 24,
            )),
        labelTextStyle: WidgetStateProperty.resolveWith((s) => _body(
              11.5,
              s.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w500,
              s.contains(WidgetState.selected) ? c.textPrimary : c.textTertiary,
            )),
      ),
      cardTheme: CardTheme(
        color: c.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: Radii.card, side: BorderSide(color: c.border)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: c.brand,
          foregroundColor: c.onBrand,
          minimumSize: const Size(64, 52),
          shape: buttonShape,
          textStyle: text.labelLarge,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: c.brand,
          foregroundColor: c.onBrand,
          elevation: 0,
          minimumSize: const Size(64, 52),
          shape: buttonShape,
          textStyle: text.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: c.textPrimary,
          minimumSize: const Size(64, 52),
          side: BorderSide(color: c.border),
          shape: buttonShape,
          textStyle: text.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: c.brand, textStyle: text.labelLarge, minimumSize: const Size(48, 44)),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: c.brand,
        foregroundColor: c.onBrand,
        elevation: 0,
        highlightElevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.lg)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.surfaceHigh,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        hintStyle: text.bodyLarge?.copyWith(color: c.textTertiary),
        labelStyle: text.bodyMedium,
        floatingLabelStyle: text.labelMedium?.copyWith(color: c.brand),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.md), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.md), borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(Radii.md), borderSide: BorderSide(color: c.brand, width: 1.5)),
        errorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(Radii.md), borderSide: BorderSide(color: c.danger, width: 1.2)),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: c.surface,
        selectedColor: c.tint(c.brand, 0.18),
        side: BorderSide(color: c.border),
        labelStyle: text.labelMedium?.copyWith(color: c.textPrimary),
        secondaryLabelStyle: text.labelMedium?.copyWith(color: c.brand),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.pill)),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        showCheckmark: false,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: c.border,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.xl))),
      ),
      dialogTheme: DialogTheme(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.lg)),
        titleTextStyle: text.titleLarge,
        contentTextStyle: text.bodyMedium,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: c.textPrimary,
        contentTextStyle: text.bodyMedium?.copyWith(color: c.background),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md)),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: c.textSecondary,
        titleTextStyle: text.titleSmall,
        subtitleTextStyle: text.bodySmall,
        contentPadding: const EdgeInsets.symmetric(horizontal: Space.page),
        minVerticalPadding: 12,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.onBrand : c.textTertiary),
        trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.brand : c.surfaceHigh),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: c.brand, linearTrackColor: c.surfaceHigh),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.tint(c.brand, 0.18) : c.surface),
          foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.brand : c.textSecondary),
          side: WidgetStateProperty.all(BorderSide(color: c.border)),
        ),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      }),
    );
  }
}
