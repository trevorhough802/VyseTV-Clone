import 'package:material_ui/material_ui.dart';

/// Cinevora's design system: "Lumen".
///
/// Apple TV calm with an instrument-panel edge: a deep blue-black canvas,
/// frosted materials with light-catching rims, white capsule actions, and
/// one luminous accent (ice blue → indigo → orchid) that glows on focus,
/// selection and progress. Inter / Inter Display on a 4-pt grid.
abstract final class AppColors {
  static const background = Color(0xFF05060A);
  static const surface = Color(0xFF0F1118);
  static const surfaceHigh = Color(0xFF171A24);
  static const surfaceHigher = Color(0xFF222634);

  /// Text and icon tiers (Apple-style label colours).
  static const label = Color(0xFFF5F6FA);
  static const textDim = Color(0x9EE6E9F5);
  static const textFaint = Color(0x5CE6E9F5);
  static const separator = Color(0x1AFFFFFF);
  static const hairline = Color(0x14FFFFFF);

  /// The Lumen accent family.
  static const ice = Color(0xFF8FDBFF);
  static const indigo = Color(0xFF7E86FF);
  static const orchid = Color(0xFFCF8DFF);

  /// Kept names: violet is the accent used for selection and focus.
  static const violet = Color(0xFF8E8BFF);
  static const cyan = ice;
  static const pink = Color(0xFFFF6482);
  static const gold = Color(0xFFFFD60A);
  static const green = Color(0xFF34D399);

  static const accent = LinearGradient(
    colors: [ice, indigo, orchid],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  /// Light-catching edge for glass: bright top-left, fading, a faint
  /// accent at the bottom-right.
  static const rim = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0x47FFFFFF), Color(0x0FFFFFFF), Color(0x338FDBFF)],
    stops: [0, 0.5, 1],
  );

  /// Focus rim: the accent, fully lit.
  static const focusRim = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFBFEAFF), indigo, orchid],
  );
}

/// Spacing on a 4-pt grid.
abstract final class Space {
  static const x1 = 4.0;
  static const x2 = 8.0;
  static const x3 = 12.0;
  static const x4 = 16.0;
  static const x5 = 20.0;
  static const x6 = 24.0;
  static const x8 = 32.0;
  static const x10 = 40.0;
  static const x12 = 48.0;
  static const x16 = 64.0;
}

/// Corner radii. Cards and panels use continuous (superellipse) corners.
abstract final class Radii {
  static const sm = 8.0;
  static const md = 12.0;
  static const card = 14.0;
  static const lg = 20.0;
  static const xl = 28.0;
  static const pill = 999.0;
}

/// Motion tokens: short, decisive, no bounce.
abstract final class Motion {
  static const fast = Duration(milliseconds: 160);
  static const base = Duration(milliseconds: 260);
  static const slow = Duration(milliseconds: 420);
  static const page = Duration(milliseconds: 480);

  /// Ambient loops (background drift, idle shimmer).
  static const ambient = Duration(seconds: 40);

  /// Quick start, long gentle settle.
  static const emphasized = Cubic(0.2, 0.0, 0.0, 1.0);
  static const standard = Cubic(0.4, 0.0, 0.2, 1.0);
  static const exit = Cubic(0.3, 0.0, 0.8, 0.15);
}

/// The type scale. Display sizes use Inter Display with tight tracking.
abstract final class AppText {
  static const _display = 'InterDisplay';
  static const _text = 'Inter';

  static const largeTitle = TextStyle(
    fontFamily: _display,
    fontSize: 34,
    height: 1.12,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.9,
    color: AppColors.label,
  );
  static const title1 = TextStyle(
    fontFamily: _display,
    fontSize: 28,
    height: 1.15,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.6,
    color: AppColors.label,
  );
  static const title2 = TextStyle(
    fontFamily: _display,
    fontSize: 22,
    height: 1.2,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.4,
    color: AppColors.label,
  );
  static const title3 = TextStyle(
    fontFamily: _display,
    fontSize: 19,
    height: 1.25,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.3,
    color: AppColors.label,
  );
  static const headline = TextStyle(
    fontFamily: _text,
    fontSize: 15,
    height: 1.3,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.15,
    color: AppColors.label,
  );
  static const body = TextStyle(
    fontFamily: _text,
    fontSize: 15,
    height: 1.5,
    fontWeight: FontWeight.w400,
    letterSpacing: -0.1,
    color: AppColors.label,
  );
  static const callout = TextStyle(
    fontFamily: _text,
    fontSize: 14,
    height: 1.4,
    fontWeight: FontWeight.w500,
    letterSpacing: -0.1,
    color: AppColors.label,
  );
  static const subhead = TextStyle(
    fontFamily: _text,
    fontSize: 13,
    height: 1.35,
    fontWeight: FontWeight.w500,
    color: AppColors.textDim,
  );
  static const footnote = TextStyle(
    fontFamily: _text,
    fontSize: 12,
    height: 1.3,
    fontWeight: FontWeight.w500,
    color: AppColors.textDim,
  );

  /// Small caps-style eyebrow above titles.
  static const eyebrow = TextStyle(
    fontFamily: _text,
    fontSize: 11,
    height: 1.2,
    fontWeight: FontWeight.w700,
    letterSpacing: 1.2,
    color: AppColors.textDim,
  );

  /// Hero title on big screens.
  static const hero = TextStyle(
    fontFamily: _display,
    fontSize: 56,
    height: 1.02,
    fontWeight: FontWeight.w800,
    letterSpacing: -1.8,
    color: Colors.white,
  );
}

/// [googleFonts] is kept for API compatibility; fonts are bundled now.
ThemeData buildTheme({bool googleFonts = true}) {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: AppColors.violet,
        brightness: Brightness.dark,
      ).copyWith(
        surface: AppColors.surface,
        primary: AppColors.violet,
        onPrimary: Colors.white,
        secondary: AppColors.cyan,
        surfaceContainerHighest: AppColors.surfaceHigh,
        outlineVariant: AppColors.separator,
      );
  final base = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    fontFamily: 'Inter',
    scaffoldBackgroundColor: AppColors.background,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.white.withValues(alpha: 0.04),
    hoverColor: Colors.white.withValues(alpha: 0.05),
    focusColor: Colors.white.withValues(alpha: 0.10),
    dividerColor: AppColors.separator,
    visualDensity: VisualDensity.standard,
  );
  final t = base.textTheme;
  return base.copyWith(
    textTheme: t.copyWith(
      displayLarge: AppText.hero.copyWith(fontSize: 64),
      displayMedium: AppText.hero,
      displaySmall: AppText.largeTitle.copyWith(fontSize: 40),
      headlineLarge: AppText.largeTitle,
      headlineMedium: AppText.title1,
      headlineSmall: AppText.title2,
      titleLarge: AppText.title3,
      titleMedium: AppText.headline,
      titleSmall: AppText.callout.copyWith(fontWeight: FontWeight.w600),
      bodyLarge: AppText.body,
      bodyMedium: AppText.callout.copyWith(fontWeight: FontWeight.w400),
      bodySmall: AppText.footnote,
      labelLarge: AppText.callout.copyWith(fontWeight: FontWeight.w600),
      labelMedium: AppText.footnote,
      labelSmall: AppText.eyebrow,
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.macOS: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.iOS: FadeForwardsPageTransitionsBuilder(),
      },
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: AppColors.surfaceHigh,
      side: BorderSide.none,
      shape: const StadiumBorder(),
      labelStyle: AppText.callout,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white.withValues(alpha: 0.06),
      hintStyle: AppText.body.copyWith(color: AppColors.textFaint),
      labelStyle: AppText.callout.copyWith(color: AppColors.textDim),
      floatingLabelStyle: AppText.callout.copyWith(color: AppColors.label),
      prefixIconColor: AppColors.textDim,
      suffixIconColor: AppColors.textDim,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Radii.md),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Radii.md),
        borderSide: const BorderSide(color: AppColors.hairline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Radii.md),
        borderSide: BorderSide(
          color: AppColors.violet.withValues(alpha: 0.8),
          width: 1.5,
        ),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? AppColors.green
            : Colors.white.withValues(alpha: 0.16),
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      thumbIcon: const WidgetStatePropertyAll(null),
    ),
    listTileTheme: ListTileThemeData(
      titleTextStyle: AppText.headline,
      subtitleTextStyle: AppText.subhead,
      iconColor: AppColors.textDim,
      shape: RoundedSuperellipseBorder(
        borderRadius: BorderRadius.circular(Radii.md),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: AppColors.surfaceHigh,
      elevation: 12,
      shadowColor: Colors.black,
      textStyle: AppText.callout,
      shape: RoundedSuperellipseBorder(
        borderRadius: BorderRadius.circular(Radii.md),
        side: const BorderSide(color: AppColors.hairline),
      ),
    ),
    tooltipTheme: TooltipThemeData(
      textStyle: AppText.footnote.copyWith(color: AppColors.label),
      decoration: BoxDecoration(
        color: AppColors.surfaceHigher,
        borderRadius: BorderRadius.circular(Radii.sm),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppColors.violet,
        textStyle: AppText.callout.copyWith(fontWeight: FontWeight.w600),
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(Radii.sm),
        ),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: const Color(0xFFF2F2F5),
        foregroundColor: Colors.black,
        disabledBackgroundColor: Colors.white.withValues(alpha: 0.12),
        minimumSize: const Size(0, 40),
        textStyle: AppText.callout.copyWith(fontWeight: FontWeight.w600),
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(Radii.md),
        ),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: AppColors.textDim),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: AppColors.label,
      linearTrackColor: Color(0x22FFFFFF),
    ),
    sliderTheme: const SliderThemeData(
      activeTrackColor: Colors.white,
      inactiveTrackColor: Color(0x33FFFFFF),
      thumbColor: Colors.white,
      overlayColor: Color(0x22FFFFFF),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: AppColors.surfaceHigh,
      shape: RoundedSuperellipseBorder(
        borderRadius: BorderRadius.circular(Radii.xl),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppColors.surfaceHigher,
      contentTextStyle: AppText.callout,
      shape: RoundedSuperellipseBorder(
        borderRadius: BorderRadius.circular(Radii.md),
      ),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thumbColor: WidgetStatePropertyAll(Colors.white.withValues(alpha: 0.2)),
      radius: const Radius.circular(8),
      thickness: const WidgetStatePropertyAll(6),
    ),
  );
}

/// Breakpoints shared across pages.
extension Responsive on BuildContext {
  double get width => MediaQuery.sizeOf(this).width;
  bool get isWide => width >= 900;
  bool get isCompact => width < 600;

  /// Sidebar shows labels at this width.
  bool get isExpandedNav => width >= 1200;

  /// Horizontal page padding.
  double get gutter => isWide ? 48 : (isCompact ? 20 : 32);
}

/// Whether motion should be kept to a minimum: the in-app "Reduce motion"
/// setting or the OS accessibility switch (Windows "Animation effects"
/// off, Android "Remove animations"). The app root folds the setting into
/// [MediaQueryData.disableAnimations], so this one check covers both.
extension MotionPrefs on BuildContext {
  bool get reduceMotion => MediaQuery.maybeDisableAnimationsOf(this) ?? false;
}
