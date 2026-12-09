import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:mya_switch/theme.dart';

class SettingPage extends StatelessWidget {
  const SettingPage({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppThemeController.instance,
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: Text('settings'.tr())),
        body: ListView(
          children: [
            SwitchListTile(
              secondary: const Icon(Icons.dark_mode_outlined),
              title: Text('dark_mode'.tr()),
              subtitle: Text(
                AppThemeController.instance.isDarkMode
                    ? 'dark_mode_on'.tr()
                    : 'dark_mode_off'.tr(),
              ),
              value: AppThemeController.instance.isDarkMode,
              onChanged: (enabled) {
                AppThemeController.instance.setThemeMode(
                  enabled ? ThemeMode.dark : ThemeMode.light,
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
