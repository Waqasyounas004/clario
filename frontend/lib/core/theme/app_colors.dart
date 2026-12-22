import 'package:flutter/material.dart';

/// Clario design system – colours. Calm, editorial, light theme. No gradients.
/// Every text colour below has at least 4.5:1 contrast on white (WCAG AA).
class AppColors {
  AppColors._();

  // ---- brand: analogous purple scheme, 60-30-10 (neutrals 60 / white surfaces 30 / purple 10), solid only.
  /// Primary dark: headers, logo, app bar text, user chat bubble. 15.6:1 on white.
  static const Color ink = Color(0xFF2E1A47);

  /// Action violet: buttons, links, selected states, the logo's full stop. 7.1:1 on white.
  static const Color accent = Color(0xFF6D28D9);

  /// Secondary indigo: info notices and secondary actions, used sparingly. 7.8:1 on white.
  static const Color info = Color(0xFF4338CA);
  static const Color infoTint = Color(0xFFEEF0FE);

  /// Light violet tint: selected chips / nav items, AI summary background.
  static const Color tint = Color(0xFFF3EEFC);
  static const Color tintBorder = Color(0xFFE2D6F7);

  // ---- neutrals
  static const Color background = Color(0xFFF8F7FB); // page background
  static const Color surface = Color(0xFFFFFFFF); // cards, sheets, app bar
  static const Color surfaceMuted = Color(0xFFF2F1F6); // inputs, quiet panels
  static const Color border = Color(0xFFE3E6EB); // card / divider lines
  static const Color text = Color(0xFF111827); // body text, 17:1
  static const Color textMuted = Color(0xFF4B5563); // secondary text, 7.6:1
  static const Color textSubtle = Color(0xFF6B7280); // captions, 4.8:1

  // ---- signal colours: ONLY for credibility meaning (badges, result tiles, icons)
  static const Color real = Color(0xFF15803D); // green, 5.0:1
  static const Color fake = Color(0xFFB91C1C); // red, 6.5:1
  static const Color uncertain = Color(0xFF6B7280); // grey, 4.8:1
  static const Color clickbait = Color(0xFFB45309); // amber, 5.0:1

  // ---- states
  static const Color error = fake;
  static const Color success = real;

  static const Color primary = accent;
  static const Color secondary = info;

  /// Very light background for a signal colour (badges, result tiles).
  static Color tintOf(Color c) => Color.alphaBlend(c.withValues(alpha: 0.08), surface);
}

/// Spacing scale: 4 / 8 / 12 / 16 / 24 / 32.
class AppSpacing {
  AppSpacing._();

  static const double xs = 4;
  static const double s = 8;
  static const double m = 12;
  static const double l = 16;
  static const double xl = 24;
  static const double xxl = 32;
}

/// One corner radius for cards, inputs, buttons and dialogs.
class AppRadius {
  AppRadius._();

  static const double value = 12;
  static final BorderRadius all = BorderRadius.circular(value);
}
