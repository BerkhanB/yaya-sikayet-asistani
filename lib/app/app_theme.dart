import 'package:material_ui/material_ui.dart';

/// Distances and corners used on every page.
abstract final class AppSpacing {
  static const double page = 20;
  static const double gap = 12;
  static const double radius = 16;
  static const double controlRadius = 12;
}

/// The one place that decides how buttons, fields, cards and titles look.
/// Screens use the text styles below as they are instead of changing them.
abstract final class AppTheme {
  static const seed = Color(0xFF0F6D5E);

  static final ThemeData light = _build(Brightness.light);
  static final ThemeData dark = _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final colors = ColorScheme.fromSeed(seedColor: seed, brightness: brightness);
    final control = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppSpacing.controlRadius),
    );
    final base = ThemeData(
      colorScheme: colors,
      textTheme: const TextTheme(
        headlineSmall: TextStyle(fontWeight: FontWeight.w800),
        titleLarge: TextStyle(fontWeight: FontWeight.w700),
        titleMedium: TextStyle(fontWeight: FontWeight.w700),
        titleSmall: TextStyle(fontWeight: FontWeight.w700),
      ),
    );
    final buttonText = base.textTheme.labelLarge?.copyWith(fontSize: 16);
    const buttonSize = Size(64, 50);
    return base.copyWith(
      appBarTheme: const AppBarTheme(centerTitle: false),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: colors.surfaceContainerLow,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radius),
        ),
      ),
      dialogTheme: DialogThemeData(
        titleTextStyle: base.textTheme.titleLarge
            ?.copyWith(fontSize: 20, color: colors.onSurface),
      ),
      // Above the main button at the bottom, so it can be tapped again at once.
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        insetPadding: EdgeInsets.fromLTRB(
          AppSpacing.page,
          AppSpacing.gap,
          AppSpacing.page,
          84,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppSpacing.controlRadius),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: buttonSize,
          shape: control,
          textStyle: buttonText,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: buttonSize,
          shape: control,
          textStyle: buttonText,
        ),
      ),
    );
  }
}
