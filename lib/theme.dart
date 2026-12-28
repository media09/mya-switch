import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// MYA SWITCH visual tokens. Keep the brand orange while adapting surfaces
/// and foregrounds to the active brightness.
abstract final class MyaColors {
  static const brand = Color(0xFFF6A623);
  static const brandDeep = Color(0xFFE58A12);
  static const lightBackground = Color(0xFFF5F7FA);
  static const lightSurface = Color(0xFFFFFFFF);
  static const lightSurfaceAlt = Color(0xFFEEF2F6);
  static const lightText = Color(0xFF172331);
  static const lightMuted = Color(0xFF667586);
  static const lightBorder = Color(0xFFE1E7ED);
  static const darkBackground = Color(0xFF0B1420);
  static const darkSurface = Color(0xFF142131);
  static const darkSurfaceAlt = Color(0xFF1B2B3D);
  static const darkText = Color(0xFFF4F7FA);
  static const darkMuted = Color(0xFFA8B5C4);
  static const darkBorder = Color(0xFF2B3A4B);
  static const success = Color(0xFF1B9B68);
  static const danger = Color(0xFFD94A4A);
}

const Color primaryColor = MyaColors.brand;
const Color secondaryColor = Colors.white;
const Color tertiaryColor = Color(0xFF000000);
const Color fourthColor = MyaColors.brand;
const Color fithColor = Colors.white;
const Color fithColor70 = Colors.white70;
const Color fithColor54 = Colors.white54;

/// App-wide theme preference. The selected mode is persisted locally.
class AppThemeController extends ChangeNotifier {
  AppThemeController._();

  static final AppThemeController instance = AppThemeController._();
  static const String _preferenceKey = 'mya_switch_theme_mode';

  ThemeMode _themeMode = ThemeMode.dark;
  ThemeMode get themeMode => _themeMode;
  bool get isDarkMode => _themeMode == ThemeMode.dark;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      switch (prefs.getString(_preferenceKey)) {
        case 'light':
          _themeMode = ThemeMode.light;
          break;
        case 'system':
          _themeMode = ThemeMode.system;
          break;
        case 'dark':
        default:
          _themeMode = ThemeMode.dark;
      }
    } catch (_) {
      _themeMode = ThemeMode.dark;
    }
    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (_themeMode == mode) return;
    _themeMode = mode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_preferenceKey, switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    });
  }
}

ThemeData _buildMyaTheme(Brightness brightness) {
  final isDark = brightness == Brightness.dark;
  final background = isDark ? MyaColors.darkBackground : MyaColors.lightBackground;
  final surface = isDark ? MyaColors.darkSurface : MyaColors.lightSurface;
  final surfaceAlt = isDark ? MyaColors.darkSurfaceAlt : MyaColors.lightSurfaceAlt;
  final foreground = isDark ? MyaColors.darkText : MyaColors.lightText;
  final muted = isDark ? MyaColors.darkMuted : MyaColors.lightMuted;
  final border = isDark ? MyaColors.darkBorder : MyaColors.lightBorder;
  final scheme = ColorScheme.fromSeed(
    seedColor: MyaColors.brand,
    brightness: brightness,
    primary: MyaColors.brand,
    surface: surface,
    error: MyaColors.danger,
  ).copyWith(
    onPrimary: const Color(0xFF1B1B1B),
    onSurface: foreground,
    onSurfaceVariant: muted,
    outline: border,
    surfaceContainerLowest: background,
    surfaceContainerLow: surfaceAlt,
    surfaceContainer: surface,
    surfaceContainerHigh: surfaceAlt,
  );

  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(18));
  final outline = OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: BorderSide(color: border),
  );

  return ThemeData(
    brightness: brightness,
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: background,
    canvasColor: background,
    cardColor: surface,
    fontFamily: 'Poppins',
    visualDensity: VisualDensity.standard,
    appBarTheme: AppBarTheme(
      backgroundColor: background,
      foregroundColor: foreground,
      elevation: 0,
      centerTitle: false,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: TextStyle(
        color: foreground,
        fontFamily: 'Poppins',
        fontSize: 19,
        fontWeight: FontWeight.w700,
      ),
      iconTheme: IconThemeData(color: foreground),
    ),
    textTheme: TextTheme(
      displaySmall: TextStyle(color: foreground, fontSize: 30, fontWeight: FontWeight.w700, height: 1.15),
      headlineMedium: TextStyle(color: foreground, fontSize: 24, fontWeight: FontWeight.w700, height: 1.2),
      titleLarge: TextStyle(color: foreground, fontSize: 18, fontWeight: FontWeight.w700),
      titleMedium: TextStyle(color: foreground, fontSize: 15, fontWeight: FontWeight.w600),
      bodyLarge: TextStyle(color: foreground, fontSize: 15, height: 1.45),
      bodyMedium: TextStyle(color: foreground, fontSize: 13, height: 1.4),
      bodySmall: TextStyle(color: muted, fontSize: 12, height: 1.35),
      labelLarge: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
    ),
    cardTheme: CardThemeData(
      color: surface,
      surfaceTintColor: Colors.transparent,
      elevation: isDark ? 0 : 1,
      margin: EdgeInsets.zero,
      shape: shape.copyWith(side: BorderSide(color: border.withOpacity(isDark ? .9 : .8))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: surface,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: TextStyle(color: foreground, fontSize: 19, fontWeight: FontWeight.w700),
      contentTextStyle: TextStyle(color: muted, fontSize: 14, height: 1.45),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: surface,
      surfaceTintColor: Colors.transparent,
      modalBackgroundColor: surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    dividerTheme: DividerThemeData(color: border, thickness: 1, space: 1),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: surfaceAlt,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      hintStyle: TextStyle(color: muted),
      labelStyle: TextStyle(color: muted),
      border: outline,
      enabledBorder: outline,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: MyaColors.brand, width: 1.6),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: MyaColors.danger),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: MyaColors.danger, width: 1.6),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: MyaColors.brand,
        foregroundColor: const Color(0xFF1B1B1B),
        disabledBackgroundColor: MyaColors.brand.withOpacity(.35),
        disabledForegroundColor: const Color(0xFF1B1B1B).withOpacity(.55),
        elevation: 0,
        minimumSize: const Size(48, 50),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: foreground,
        side: BorderSide(color: border),
        minimumSize: const Size(48, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: MyaColors.brandDeep,
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: isDark ? MyaColors.darkSurfaceAlt : MyaColors.lightText,
      contentTextStyle: const TextStyle(color: Colors.white, fontSize: 13),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: surfaceAlt,
      selectedColor: MyaColors.brand.withOpacity(.18),
      labelStyle: TextStyle(color: foreground, fontSize: 12, fontWeight: FontWeight.w600),
      side: BorderSide(color: border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: MyaColors.brand,
      linearTrackColor: Color(0x33F6A623),
      circularTrackColor: Color(0x33F6A623),
    ),
    iconTheme: IconThemeData(color: foreground),
    listTileTheme: ListTileThemeData(
      iconColor: MyaColors.brandDeep,
      textColor: foreground,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
  );
}

final ThemeData appTheme = _buildMyaTheme(Brightness.light);
final ThemeData appDarkTheme = _buildMyaTheme(Brightness.dark);
