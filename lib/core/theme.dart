import 'package:flutter/material.dart';

import 'design/app_theme.dart';
import 'design/tokens.dart';

/// Legacy constants used by the sign-in and onboarding screens, which
/// always render in the dark brand theme (see [AppTheme.dark]). New code
/// uses `context.rf` from `design/tokens.dart` instead.
class AppColors {
  static const ink = Color(0xFF0A0E17);
  static const surface = Color(0xFF111725);
  static const flow = Color(0xFF1FE0A5);
  static const alert = Color(0xFFFF5D5D);
  static const textPrimary = Color(0xFFF3F5FA);
  static const textMuted = Color(0xFF9BA5C0);
}

class AppTheme {
  static ThemeData get dark => RFTheme.build(Brightness.dark);
  static ThemeData get light => RFTheme.build(Brightness.light);

  static TextStyle amountStyle({double size = 28, Color? color}) =>
      RFTheme.money(size, color: color ?? RFColors.dark.textPrimary);
}
