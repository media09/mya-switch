import 'package:flutter/material.dart';

class SettingPage extends StatelessWidget {
  const SettingPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.primary,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text(
          'Settings',
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: ListView(
        children: const [
          SettingTile(
            icon: Icons.g_mobiledata,
            title: 'Link Google account',
            subtitle: 'Access your MYA PAY services with Google sign in',
          ),
          SettingTile(
            icon: Icons.account_balance,
            title: 'Payer numbers',
            subtitle: 'Payer numbers',
          ),
          SettingTile(
            icon: Icons.language,
            title: 'App language',
            subtitle: "English (phone's language)",
          ),
          SettingTile(
            icon: Icons.help_outline,
            title: 'Help',
            subtitle: 'Help center, contact us, privacy policy',
          ),
          Divider(color: Colors.white54),
          SettingTile(
            icon: Icons.person_add,
            title: 'Invite friends',
          ),
          SettingTile(
            icon: Icons.delete,
            title: 'Delete account',
          ),
        ],
      ),
    );
  }
}

class SettingTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;

  const SettingTile({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon, color: Colors.white),
      title: Text(
        title,
        style: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w500,
          color: Colors.white,
        ),
      ),
      subtitle: subtitle != null
          ? Text(
              subtitle!,
              style: const TextStyle(
                color: Colors.white70,
              ),
            )
          : null,
      onTap: () {},
    );
  }
}
