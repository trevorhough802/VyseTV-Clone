import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';

/// Cinevora's look: near-black canvas, violet to cyan accent gradient,
/// frosted glass surfaces.
abstract final class AppColors {
  static const background = Color(0xFF07080D);
  static const surface = Color(0xFF11131C);
  static const surfaceHigh = Color(0xFF1A1D2A);
  static const violet = Color(0xFF7C5CFF);
  static const cyan = Color(0xFF22D3EE);
  static const pink = Color(0xFFFF4D8D);
  static const gold = Color(0xFFFFC857);
  static const textDim = Color(0xFF9AA0B4);

  static const accent = LinearGradient(
    colors: [violet, cyan],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}

/// [googleFonts] is off in widget tests, which cannot fetch fonts.
ThemeData buildTheme({bool googleFonts = true}) {
  final base = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: ColorScheme.fromSeed(
      seedColor: AppColors.violet,
      brightness: Brightness.dark,
      surface: AppColors.surface,
      primary: AppColors.violet,
      secondary: AppColors.cyan,
    ),
    scaffoldBackgroundColor: AppColors.background,
    splashFactory: InkSparkle.splashFactory,
  );
  final body = googleFonts
      ? GoogleFonts.manropeTextTheme(base.textTheme)
      : base.textTheme;
  final display = googleFonts
      ? GoogleFonts.outfitTextTheme(base.textTheme)
      : base.textTheme;
  return base.copyWith(
    textTheme: body.copyWith(
      displayLarge: display.displayLarge?.copyWith(fontWeight: FontWeight.w800),
      displayMedium: display.displayMedium?.copyWith(
        fontWeight: FontWeight.w800,
      ),
      displaySmall: display.displaySmall?.copyWith(fontWeight: FontWeight.w700),
      headlineLarge: display.headlineLarge?.copyWith(
        fontWeight: FontWeight.w700,
      ),
      headlineMedium: display.headlineMedium?.copyWith(
        fontWeight: FontWeight.w700,
      ),
      headlineSmall: display.headlineSmall?.copyWith(
        fontWeight: FontWeight.w700,
      ),
      titleLarge: display.titleLarge?.copyWith(fontWeight: FontWeight.w700),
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
      side: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
      shape: const StadiumBorder(),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white.withValues(alpha: 0.06),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}

/// Breakpoints shared across pages.
extension Responsive on BuildContext {
  double get width => MediaQuery.sizeOf(this).width;
  bool get isWide => width >= 900;
  bool get isCompact => width < 600;

  /// Horizontal page padding.
  double get gutter => isWide ? 48 : (isCompact ? 16 : 28);
}
