import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

/// ════════════════════════════════════════════════════════════════════════════
/// Smroute design system — "Blue Lane" (see DESIGN.md).
///
/// A cool, map-led instrument: deep navy ink, a pale blue canvas, one confident
/// blue action colour, and a warm amber reserved for live trip state.
/// Type is IBM Plex Sans / Plex Mono; icons are Lucide, supplied by callers.
///
/// Every screen composes these semantic tokens instead of raw colours, so the
/// app can be re-themed without editing screens.
/// ════════════════════════════════════════════════════════════════════════════

/// Blue Lane's light palette. Legacy ink/paper aliases remain for existing UI.
class AppColors {
  AppColors._();

  // Cool neutrals
  static const Color canvas = Color(0xFFF2F5FB);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceAlt = Color(0xFFE8EEF8);
  static const Color line = Color(0xFFCBD5E6);
  static const Color lineStrong = Color(0xFF788BAC);

  // Text
  static const Color paper = Color(0xFF111D3A);
  static const Color muted = Color(0xFF465675);
  static const Color subtle = Color(0xFF536582);
  static const Color disabled = Color(0xFF71819B);

  // Brand / status
  static const Color action = Color(0xFF213BB3);
  static const Color actionStrong = Color(0xFF213BB3);
  static const Color onAction = Color(0xFFFFFFFF);
  static const Color onSignal = Color(0xFF111D3A);
  static const Color route = Color(0xFF2A48C7);
  static const Color signal = Color(0xFFF5AF58);
  static const Color success = Color(0xFF187D54);
  static const Color warning = Color(0xFF905007);
  static const Color error = Color(0xFFB3261E);

  // ── Semantic aliases used across the app ──
  static const Color bg = canvas;
  static const Color ink = canvas;
  static const Color inkSoft = canvas;
  static const Color inkSurface = surface;
  static const Color gray50 = paper;
  static const Color gray100 = paper;
  static const Color gray200 = muted;
  static const Color gray300 = muted;
  static const Color gray400 = muted;
  static const Color gray500 = subtle;
  static const Color gray600 = subtle;
  static const Color gray700 = disabled;
  static const Color gray800 = line;
  static const Color gray900 = surfaceAlt;

  static const Color accent = action;
  static const Color accentStrong = actionStrong;
  static const Color textPrimary = paper;
  static const Color textSecondary = muted;
  static const Color textSubtle = subtle;
  static const Color textDisabled = disabled;
  static const Color border = line;
  static const Color borderStrong = lineStrong;
  static const Color readSurface = Color(0xFFEDF1F8);
  static const Color overlay = Color(0xB30A1222);

  /// Translucent status tint.
  static Color tint(Color c, double alpha) => c.withValues(alpha: alpha);
}

/// Radii. Controls 8px; panels/sheets 16px; pill only for status chips.
class AppRadius {
  AppRadius._();
  static const double sm = 6;
  static const double md = 8;
  static const double lg = 12;
  static const double xl = 16;
  static const double pill = 999;

  static BorderRadius all(double r) => BorderRadius.circular(r);
  static const BorderRadius card = BorderRadius.all(Radius.circular(xl));
  static const BorderRadius field = BorderRadius.all(Radius.circular(md));
  static const BorderRadius button = BorderRadius.all(Radius.circular(md));
  static const BorderRadius sheet = BorderRadius.vertical(
    top: Radius.circular(xl),
  );
}

/// 4-based spacing scale.
class AppSpacing {
  AppSpacing._();
  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 20;
  static const double xl = 24;
  static const double xxl = 32;
  static const double xxxl = 48;
  static const double huge = 64;

  static const double gutter = 20;
}

/// One shadow approach: low, directional lift for floating surfaces only.
class AppShadows {
  AppShadows._();

  static const List<BoxShadow> sm = [
    BoxShadow(color: Color(0x40070E1D), blurRadius: 10, offset: Offset(0, 3)),
  ];
  static const List<BoxShadow> md = [
    BoxShadow(color: Color(0x4D070E1D), blurRadius: 22, offset: Offset(0, 8)),
  ];
  static const List<BoxShadow> sheet = [
    BoxShadow(color: Color(0x66070E1D), blurRadius: 28, offset: Offset(0, -8)),
  ];
  static const List<BoxShadow> none = [];
}

/// Motion — short, purposeful, ease-out. No bounce or elastic curves.
class AppMotion {
  AppMotion._();

  static const Duration fast = Duration(milliseconds: 120);
  static const Duration base = Duration(milliseconds: 180);
  static const Duration slow = Duration(milliseconds: 260);
  static const Duration map = Duration(milliseconds: 420);

  static const Curve enter = Curves.easeOutCubic;
  static const Curve exit = Curves.easeInCubic;
  static const Curve move = Curves.easeInOutCubic;

  static const double sheetMin = 0.42;
  static const double sheetMid = 0.62;
  static const double sheetMax = 0.94;
}

/// IBM Plex Sans / Plex Mono. Numbers get tabular figures so live ETAs and
/// fares never jitter as they change.
class AppType {
  AppType._();

  static const String fontFamily = 'IBM Plex Sans';
  static const String monoFamily = 'IBM Plex Mono';

  static const List<FontFeature> tabular = [FontFeature.tabularFigures()];

  static TextStyle _plex(
    double size,
    FontWeight weight,
    double height,
    double tracking,
  ) =>
      TextStyle(
        fontFamily: fontFamily,
        fontSize: size,
        fontWeight: weight,
        height: height,
        letterSpacing: tracking,
      );

  static TextStyle get hero => _plex(42, FontWeight.w600, 1.08, -1.3);
  static TextStyle get pageTitle => _plex(30, FontWeight.w600, 1.12, -0.75);
  static TextStyle get sectionTitle => _plex(24, FontWeight.w600, 1.2, -0.5);
  static TextStyle get panelTitle => _plex(29, FontWeight.w600, 1.14, -0.7);
  static TextStyle get cardTitle => _plex(18, FontWeight.w600, 1.3, -0.18);
  static TextStyle get title => _plex(17, FontWeight.w600, 1.3, -0.15);
  static TextStyle get body =>
      _plex(15, FontWeight.w400, 1.5, 0).copyWith(fontFeatures: tabular);
  static TextStyle get bodyStrong => _plex(15, FontWeight.w600, 1.45, -0.1);
  static TextStyle get small => _plex(14, FontWeight.w400, 1.5, 0);
  static TextStyle get smallStrong => _plex(14, FontWeight.w600, 1.45, 0);
  static TextStyle get caption => _plex(13, FontWeight.w400, 1.45, 0);
  static TextStyle get label => _plex(13, FontWeight.w600, 1.3, 0.1);
  static TextStyle get eyebrow => _plex(11, FontWeight.w600, 1.3, 0.9);
  static TextStyle get badge => _plex(11, FontWeight.w600, 1.2, 0.7);

  /// Monospaced numeric data: fares, ETAs, plates, stop numbers.
  static TextStyle get data => const TextStyle(
        fontFamily: monoFamily,
        fontSize: 15,
        fontWeight: FontWeight.w600,
        height: 1.3,
        letterSpacing: -0.2,
        fontFeatures: tabular,
      );

  static TextStyle get dataLarge => const TextStyle(
        fontFamily: monoFamily,
        fontSize: 24,
        fontWeight: FontWeight.w600,
        height: 1.15,
        letterSpacing: -0.6,
        fontFeatures: tabular,
      );
}

/// Component recipes.
class AppDecor {
  AppDecor._();

  static BoxDecoration card({bool elevated = false}) => BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppRadius.card,
        border: Border.all(color: AppColors.border),
        boxShadow: elevated ? AppShadows.sm : null,
      );

  /// Selected card: weight and a bright border, not colour alone.
  static BoxDecoration cardEmphasis() => BoxDecoration(
        color: AppColors.surfaceAlt,
        borderRadius: AppRadius.card,
        border: Border.all(color: AppColors.action, width: 1.5),
      );

  static BoxDecoration floating({bool topOnly = false}) => BoxDecoration(
        color: AppColors.surface,
        borderRadius: topOnly ? AppRadius.sheet : AppRadius.all(AppRadius.xl),
        border: topOnly
            ? const Border(top: BorderSide(color: AppColors.line))
            : Border.all(color: AppColors.border),
        boxShadow: topOnly ? AppShadows.sheet : AppShadows.md,
      );

  static BoxDecoration field({bool focused = false}) => BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppRadius.field,
        border: Border.all(
          color: focused ? AppColors.action : AppColors.border,
          width: focused ? 1.5 : 1,
        ),
      );

  static BoxDecoration flatRow() => BoxDecoration(
        borderRadius: AppRadius.all(AppRadius.md),
        border: Border.all(color: AppColors.border),
      );

  static BoxDecoration infoRow() => BoxDecoration(
        color: AppColors.surfaceAlt,
        borderRadius: AppRadius.all(AppRadius.md),
        border: Border.all(color: AppColors.border),
      );

  static BoxDecoration softBanner(Color tone) => BoxDecoration(
        color: AppColors.tint(tone, 0.08),
        borderRadius: AppRadius.all(AppRadius.md),
        border: Border.all(color: AppColors.tint(tone, 0.24)),
      );
}

/// ThemeData wiring. Preserves all public aliases so screens keep compiling.
class AppTheme {
  AppTheme._();

  static const Color scaffoldBg = AppColors.bg;
  static const Color surfaceColor = AppColors.surface;
  static const Color accentBlue = AppColors.accent;
  static const Color textPrimary = AppColors.textPrimary;
  static const Color textSecondary = AppColors.textSecondary;
  static const Color textTertiary = AppColors.textSubtle;
  static const Color textDisabled = AppColors.textDisabled;
  static const Color readNotifBg = AppColors.readSurface;
  static const Color borderColor = AppColors.border;
  static const Color borderDark = AppColors.lineStrong;

  static const double radiusSm = AppRadius.md;
  static const double radiusMd = AppRadius.lg;
  static const double radiusLg = AppRadius.xl;
  static const double radiusXl = AppRadius.xl;

  static TextStyle get headingLarge => AppType.pageTitle;
  static TextStyle get headingMedium => AppType.sectionTitle;
  static TextStyle get headingSmall => AppType.cardTitle;
  static TextStyle get bodyRegular => AppType.body;
  static TextStyle get bodySmall => AppType.caption;
  static TextStyle get labelUppercase => AppType.eyebrow;

  static TextTheme get textTheme => TextTheme(
        displayLarge: AppType.hero,
        displayMedium: AppType.pageTitle,
        displaySmall: AppType.panelTitle,
        headlineLarge: AppType.pageTitle,
        headlineMedium: AppType.sectionTitle,
        headlineSmall: AppType.cardTitle,
        titleLarge: AppType.cardTitle,
        titleMedium: AppType.title,
        titleSmall: AppType.smallStrong,
        bodyLarge: AppType.body,
        bodyMedium: AppType.small,
        bodySmall: AppType.caption,
        labelLarge: AppType.bodyStrong,
        labelMedium: AppType.label,
        labelSmall: AppType.eyebrow,
      ).apply(
        bodyColor: AppColors.textPrimary,
        displayColor: AppColors.textPrimary,
      );

  static ThemeData get dark {
    const scheme = ColorScheme.light(
      primary: AppColors.action,
      onPrimary: AppColors.onAction,
      secondary: AppColors.signal,
      onSecondary: AppColors.onSignal,
      surface: AppColors.surface,
      onSurface: AppColors.paper,
      error: AppColors.error,
      onError: AppColors.canvas,
      outline: AppColors.border,
      outlineVariant: AppColors.line,
    );

    return ThemeData(
      useMaterial3: true,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: <TargetPlatform, PageTransitionsBuilder>{
          TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        },
      ),
      brightness: Brightness.light,
      scaffoldBackgroundColor: AppColors.bg,
      canvasColor: AppColors.bg,
      colorScheme: scheme,
      fontFamily: AppType.fontFamily,
      textTheme: textTheme,
      fontFamilyFallback: const ['IBM Plex Sans', 'sans-serif'],
      dividerTheme: const DividerThemeData(
        color: AppColors.border,
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surfaceAlt,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.md,
        ),
        hintStyle: AppType.small.copyWith(color: AppColors.disabled),
        labelStyle: AppType.small.copyWith(color: AppColors.muted),
        errorStyle: AppType.caption.copyWith(color: AppColors.error),
        border: OutlineInputBorder(
          borderRadius: AppRadius.field,
          borderSide: const BorderSide(color: AppColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: AppRadius.field,
          borderSide: const BorderSide(color: AppColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: AppRadius.field,
          borderSide: const BorderSide(color: AppColors.action, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: AppRadius.field,
          borderSide: const BorderSide(color: AppColors.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: AppRadius.field,
          borderSide: const BorderSide(color: AppColors.error, width: 1.5),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.action,
          foregroundColor: AppColors.onAction,
          disabledBackgroundColor: const Color(0xFFDCE3F1),
          disabledForegroundColor: AppColors.textSecondary,
          elevation: 0,
          minimumSize: const Size(0, 52),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.xl,
            vertical: AppSpacing.sm,
          ),
          shape: const RoundedRectangleBorder(borderRadius: AppRadius.button),
          textStyle: AppType.bodyStrong,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          backgroundColor: Colors.transparent,
          foregroundColor: AppColors.paper,
          disabledForegroundColor: AppColors.disabled,
          elevation: 0,
          minimumSize: const Size(0, 52),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.xl,
            vertical: AppSpacing.sm,
          ),
          side: const BorderSide(color: AppColors.lineStrong),
          shape: const RoundedRectangleBorder(borderRadius: AppRadius.button),
          textStyle: AppType.bodyStrong,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AppColors.actionStrong,
          disabledForegroundColor: AppColors.disabled,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.xs,
          ),
          minimumSize: const Size(0, 44),
          shape: const RoundedRectangleBorder(borderRadius: AppRadius.field),
          textStyle: AppType.smallStrong,
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.bg,
        surfaceTintColor: Colors.transparent,
        foregroundColor: AppColors.paper,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: AppType.cardTitle,
        iconTheme: const IconThemeData(color: AppColors.paper, size: 20),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: AppColors.surfaceAlt,
        contentTextStyle: AppType.small.copyWith(color: AppColors.paper),
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.all(AppRadius.md),
          side: const BorderSide(color: AppColors.border),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: AppRadius.sheet),
        dragHandleColor: AppColors.lineStrong,
        showDragHandle: true,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.all(AppRadius.xl),
          side: const BorderSide(color: AppColors.border),
        ),
        titleTextStyle: AppType.cardTitle,
        contentTextStyle: AppType.body.copyWith(color: AppColors.muted),
      ),
      cardTheme: CardThemeData(
        color: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.card,
          side: const BorderSide(color: AppColors.border),
        ),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: AppColors.action,
        linearTrackColor: AppColors.surfaceAlt,
        circularTrackColor: AppColors.surfaceAlt,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? AppColors.action
              : AppColors.subtle,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? AppColors.lineStrong
              : AppColors.surfaceAlt,
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? AppColors.action
              : AppColors.border,
        ),
      ),
      iconTheme: const IconThemeData(color: AppColors.paper, size: 20),
      splashFactory: InkSparkle.splashFactory,
    );
  }
}
