import 'package:flutter/material.dart';

import 'app_colors.dart';

/// Article headlines use a serif (Source Serif 4); everything else uses Inter. Both are bundled.
class AppFonts {
  AppFonts._();

  static const String ui = 'Inter';
  static const String serif = 'SourceSerif4';

  /// Serif headline style for article titles (cards, detail screen).
  static TextStyle headline(double size, {FontWeight weight = FontWeight.w700, Color color = AppColors.text}) =>
      TextStyle(fontFamily: serif, fontSize: size, fontWeight: weight, height: 1.25, color: color, letterSpacing: -0.1);
}

/// Clario design system – one light theme for the whole app.
class AppTheme {
  AppTheme._();

  static ThemeData get light => _build();

  /// The app always uses the light theme (the design is light-only).
  static ThemeData get dark => _build();

  static const _text = TextTheme(
    displaySmall: TextStyle(fontSize: 32, fontWeight: FontWeight.w700, height: 1.2, letterSpacing: -0.5),
    headlineMedium: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, height: 1.25, letterSpacing: -0.3),
    headlineSmall: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, height: 1.3, letterSpacing: -0.2),
    titleLarge: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, height: 1.3),
    titleMedium: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, height: 1.4),
    titleSmall: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.4),
    bodyLarge: TextStyle(fontSize: 16, fontWeight: FontWeight.w400, height: 1.55),
    bodyMedium: TextStyle(fontSize: 14, fontWeight: FontWeight.w400, height: 1.5),
    bodySmall: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w400, height: 1.45),
    labelLarge: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, letterSpacing: 0.1),
    labelMedium: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 0.2),
    labelSmall: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 0.3),
  );

  static ThemeData _build() {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.ink,
      brightness: Brightness.light,
    ).copyWith(
      primary: AppColors.accent,
      onPrimary: Colors.white,
      primaryContainer: AppColors.tint,
      onPrimaryContainer: AppColors.ink,
      secondary: AppColors.info,
      onSecondary: Colors.white,
      secondaryContainer: AppColors.infoTint,
      onSecondaryContainer: const Color(0xFF312E81),
      tertiary: AppColors.info,
      error: AppColors.error,
      onError: Colors.white,
      surface: AppColors.surface,
      onSurface: AppColors.text,
      onSurfaceVariant: AppColors.textMuted,
      surfaceContainerLowest: AppColors.surface,
      surfaceContainerLow: AppColors.background,
      surfaceContainer: AppColors.surfaceMuted,
      surfaceContainerHigh: AppColors.surfaceMuted,
      surfaceContainerHighest: const Color(0xFFE9ECF0),
      outline: const Color(0xFF9AA3AF),
      outlineVariant: AppColors.border,
      surfaceTint: Colors.transparent,
    );

    final text = _text.apply(
      fontFamily: AppFonts.ui,
      bodyColor: AppColors.text,
      displayColor: AppColors.text,
    );
    final radius = AppRadius.all;
    const buttonSize = Size(64, 48);
    const buttonText = TextStyle(fontFamily: AppFonts.ui, fontSize: 15, fontWeight: FontWeight.w600);

    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: color, width: width));

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: AppFonts.ui,
      textTheme: text,
      scaffoldBackgroundColor: AppColors.background,
      visualDensity: VisualDensity.standard,
      iconTheme: const IconThemeData(size: 22, color: AppColors.textMuted),
      dividerTheme: const DividerThemeData(color: AppColors.border, thickness: 1, space: 1),
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleSpacing: AppSpacing.l,
        shape: const Border(bottom: BorderSide(color: AppColors.border)),
        titleTextStyle: text.titleLarge?.copyWith(color: AppColors.ink, fontWeight: FontWeight.w700),
        iconTheme: const IconThemeData(color: AppColors.ink, size: 22),
      ),
      cardTheme: CardThemeData(
        color: AppColors.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: radius, side: const BorderSide(color: AppColors.border)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surface,
        border: border(AppColors.border),
        enabledBorder: border(const Color(0xFFD1D5DB)),
        focusedBorder: border(AppColors.accent, 1.6),
        errorBorder: border(AppColors.error),
        focusedErrorBorder: border(AppColors.error, 1.6),
        contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.l, vertical: 14),
        labelStyle: const TextStyle(color: AppColors.textMuted),
        hintStyle: const TextStyle(color: AppColors.textSubtle),
        prefixIconColor: AppColors.textSubtle,
        suffixIconColor: AppColors.textSubtle,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.accent,
          foregroundColor: Colors.white,
          disabledBackgroundColor: const Color(0xFFD4CCE3),
          minimumSize: buttonSize,
          shape: RoundedRectangleBorder(borderRadius: radius),
          textStyle: buttonText,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.accent,
          foregroundColor: Colors.white,
          elevation: 0,
          minimumSize: buttonSize,
          shape: RoundedRectangleBorder(borderRadius: radius),
          textStyle: buttonText,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.info,
          minimumSize: buttonSize,
          side: const BorderSide(color: Color(0xFFD1D5DB)),
          shape: RoundedRectangleBorder(borderRadius: radius),
          textStyle: buttonText,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.l),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AppColors.accent,
          textStyle: buttonText.copyWith(fontSize: 14),
          shape: RoundedRectangleBorder(borderRadius: radius),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(foregroundColor: AppColors.textMuted),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          selectedBackgroundColor: AppColors.tint,
          selectedForegroundColor: AppColors.accent,
          foregroundColor: AppColors.textMuted,
          side: const BorderSide(color: Color(0xFFD1D5DB)),
          shape: RoundedRectangleBorder(borderRadius: radius),
          textStyle: buttonText.copyWith(fontSize: 13),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: AppColors.surface,
        selectedColor: AppColors.tint,
        side: const BorderSide(color: AppColors.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        labelStyle: text.labelLarge?.copyWith(color: AppColors.text, fontWeight: FontWeight.w500),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s, vertical: AppSpacing.xs),
        showCheckmark: false,
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: AppColors.accent,
        unselectedLabelColor: AppColors.textMuted,
        indicatorColor: AppColors.accent,
        indicatorSize: TabBarIndicatorSize.label,
        dividerColor: AppColors.border,
        labelStyle: text.labelLarge?.copyWith(fontWeight: FontWeight.w700),
        unselectedLabelStyle: text.labelLarge?.copyWith(fontWeight: FontWeight.w500),
        tabAlignment: TabAlignment.start,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        height: 64,
        indicatorColor: AppColors.tint,
        indicatorShape: RoundedRectangleBorder(borderRadius: radius),
        labelTextStyle: WidgetStateProperty.resolveWith((s) => text.labelMedium?.copyWith(
              color: s.contains(WidgetState.selected) ? AppColors.accent : AppColors.textMuted,
              fontWeight: s.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
            )),
        iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
              size: 22,
              color: s.contains(WidgetState.selected) ? AppColors.accent : AppColors.textMuted,
            )),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: AppColors.surface,
        indicatorColor: AppColors.tint,
        selectedIconTheme: const IconThemeData(color: AppColors.accent, size: 22),
        unselectedIconTheme: const IconThemeData(color: AppColors.textMuted, size: 22),
        selectedLabelTextStyle: text.labelMedium?.copyWith(color: AppColors.accent, fontWeight: FontWeight.w700),
        unselectedLabelTextStyle: text.labelMedium?.copyWith(color: AppColors.textMuted),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: AppColors.textMuted,
        titleTextStyle: text.titleSmall?.copyWith(color: AppColors.text),
        subtitleTextStyle: text.bodySmall?.copyWith(color: AppColors.textMuted),
        contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.l),
        minVerticalPadding: AppSpacing.m,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: radius),
        titleTextStyle: text.titleLarge?.copyWith(color: AppColors.text, fontWeight: FontWeight.w700),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.value))),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: radius, side: const BorderSide(color: AppColors.border)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.ink,
        contentTextStyle: text.bodyMedium?.copyWith(color: Colors.white),
        actionTextColor: const Color(0xFFC4B5FD),
        shape: RoundedRectangleBorder(borderRadius: radius),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: AppColors.accent),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: AppColors.accent,
        foregroundColor: Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: radius),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(6)),
        textStyle: text.bodySmall?.copyWith(color: Colors.white),
      ),
    );
  }
}
