import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mya_switch/theme.dart';

void main() {
  group('MYA SWITCH premium design system', () {
    test('light theme uses a light surface and brand orange', () {
      expect(appTheme.brightness, Brightness.light);
      expect(appTheme.colorScheme.primary, MyaColors.brand);
      expect(appTheme.scaffoldBackgroundColor, MyaColors.lightBackground);
      expect(appTheme.colorScheme.onSurface, MyaColors.lightText);
    });

    test('dark theme uses deep navy surfaces and brand orange', () {
      expect(appDarkTheme.brightness, Brightness.dark);
      expect(appDarkTheme.colorScheme.primary, MyaColors.brand);
      expect(appDarkTheme.scaffoldBackgroundColor, MyaColors.darkBackground);
      expect(appDarkTheme.colorScheme.onSurface, MyaColors.darkText);
    });

    test('both themes share the same brand and semantic status colors', () {
      expect(appTheme.colorScheme.primary, appDarkTheme.colorScheme.primary);
      expect(MyaColors.success, const Color(0xFF1B9B68));
      expect(MyaColors.danger, const Color(0xFFD94A4A));
    });
  });
}
