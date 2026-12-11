import 'package:material_ui/material_ui.dart';

abstract final class AppColors {
  static const background = Color(0xFF101114);
  static const surface = Color(0xFF1B1D22);
  static const yes = Color(0xFF2E9D4F);
  static const no = Color(0xFFD23C3C);
  static const admin = Color(0xFFF5B83D);
  static const muted = Color(0xFF8A8F98);

  /// Name text on the scoreboard once a player has answered the round.
  static const answeredText = Color(0xFF8BE3A5);
}

ThemeData buildDarkTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: const Color(0xFF5B8DEF),
    brightness: Brightness.dark,
    surface: AppColors.surface,
  );
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.background,
    useMaterial3: true,
    cardTheme: const CardThemeData(color: AppColors.surface, elevation: 0),
    inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder()),
  );
}

/// Global messenger so errors can be shown even after the screen that
/// triggered them has been replaced (e.g. a failed admin login).
final scaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();

void showMessage(String message) {
  scaffoldMessengerKey.currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}
