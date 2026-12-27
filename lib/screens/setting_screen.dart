import 'package:easy_localization/easy_localization.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:mya_switch/phone_verification/phoneverificationpage.dart';
import 'package:mya_switch/screens/legal_information_page.dart';
import 'package:mya_switch/theme.dart';

class SettingPage extends StatefulWidget {
  const SettingPage({super.key});
  @override
  State<SettingPage> createState() => _SettingPageState();
}

class _SettingPageState extends State<SettingPage> {
  bool _linkingGoogle = false;

  Future<void> _chooseLanguage() async {
    final current = context.locale.languageCode;
    final selected = await showModalBottomSheet<String>(
      context: context, backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (ctx) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(title: Text('language'.tr(), style: TextStyle(color: Theme.of(ctx).colorScheme.onSurface, fontWeight: FontWeight.bold))),
        ListTile(leading: const Text('🇬🇧'), title: Text('English', style: TextStyle(color: Theme.of(ctx).colorScheme.onSurface)),
          trailing: current == 'en' ? Icon(Icons.check, color: Theme.of(ctx).colorScheme.primary) : null, onTap: () => Navigator.pop(ctx, 'en')),
        ListTile(leading: const Text('🇫🇷'), title: Text('Français', style: TextStyle(color: Theme.of(ctx).colorScheme.onSurface)),
          trailing: current == 'fr' ? Icon(Icons.check, color: Theme.of(ctx).colorScheme.primary) : null, onTap: () => Navigator.pop(ctx, 'fr')),
      ])),
    );
    if (selected != null && mounted) await context.setLocale(Locale(selected));
  }

  Future<void> _linkGoogle() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || _linkingGoogle) return;
    if (user.providerData.any((p) => p.providerId == 'google.com')) {
      _message('google_already_linked'.tr()); return;
    }
    setState(() => _linkingGoogle = true);
    try {
      final googleUser = await GoogleSignIn().signIn();
      if (googleUser == null) return;
      final googleAuth = await googleUser.authentication;
      final credential = GoogleAuthProvider.credential(accessToken: googleAuth.accessToken, idToken: googleAuth.idToken);
      await user.linkWithCredential(credential);
      await user.reload();
      if (mounted) {
        setState(() {});
        _message('google_linked_successfully'.tr());
      }
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      if (e.code == 'credential-already-in-use') _message('google_account_used_elsewhere'.tr());
      else if (e.code == 'provider-already-linked') _message('google_already_linked'.tr());
      else if (e.code == 'requires-recent-login') _message('reauthenticate_before_linking'.tr());
      else _message(e.message ?? 'something_went_wrong'.tr());
    } catch (_) {
      if (mounted) _message('something_went_wrong'.tr());
    } finally {
      if (mounted) setState(() => _linkingGoogle = false);
    }
  }

  Future<void> _openSupport() async {
    final uri = Uri.parse('https://wa.me/237695027805');
    try {
      if (await canLaunchUrl(uri)) await launchUrl(uri, mode: LaunchMode.externalApplication);
      else if (mounted) _message('could_not_open_support'.tr());
    } catch (_) { if (mounted) _message('could_not_open_support'.tr()); }
  }

  void _showDeleteAccountInfo() {
    showDialog<void>(context: context, builder: (ctx) => AlertDialog(
      title: Text('delete_account'.tr()), content: Text('delete_account_support_message'.tr()),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text('cancel'.tr())),
        ElevatedButton(
          onPressed: () {
            Navigator.pop(ctx);
            _openSupport();
          },
          style: ElevatedButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.primary, foregroundColor: Theme.of(context).colorScheme.onPrimary),
          child: Text('contact_support'.tr()),
        ),
      ],
    ));
  }

  void _showReferralInfo() {
    showDialog<void>(context: context, builder: (ctx) => AlertDialog(
      title: Text('invite_friends'.tr()), content: Text('invite_friends_unavailable'.tr()),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text('ok'.tr()))],
    ));
  }

  void _message(String value) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    final googleLinked = user?.providerData.any((p) => p.providerId == 'google.com') ?? false;
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(backgroundColor: Theme.of(context).colorScheme.primary, foregroundColor: Theme.of(context).colorScheme.onPrimary, title: Text('settings'.tr())),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        _heading('account_settings'.tr()),
        _tile(Icons.account_circle_outlined, 'link_google_account'.tr(),
          googleLinked ? 'google_already_linked'.tr() : 'link_google_description'.tr(),
          onTap: googleLinked || _linkingGoogle ? null : _linkGoogle,
          trailing: _linkingGoogle ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.orange))
            : Icon(googleLinked ? Icons.check_circle : Icons.chevron_right, color: googleLinked ? MyaColors.success : Theme.of(context).colorScheme.onSurfaceVariant)),
        _tile(Icons.phone_android, 'payer_numbers'.tr(), 'payer_numbers_description'.tr(),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PhoneVerificationPage()))),
        const SizedBox(height: 18),
        _heading('preferences'.tr()),
        SwitchListTile(
          secondary: Icon(Icons.dark_mode_outlined, color: Theme.of(context).colorScheme.primary),
          title: Text('dark_mode'.tr(), style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontWeight: FontWeight.w600)),
          subtitle: Text(
            AppThemeController.instance.isDarkMode ? 'dark_mode_on'.tr() : 'dark_mode_off'.tr(),
            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
          value: AppThemeController.instance.isDarkMode,
          activeColor: Theme.of(context).colorScheme.primary,
          onChanged: (enabled) async {
            await AppThemeController.instance.setThemeMode(
              enabled ? ThemeMode.dark : ThemeMode.light,
            );
            if (mounted) setState(() {});
          },
        ),
        _tile(Icons.language, 'language'.tr(), context.locale.languageCode == 'fr' ? 'Français' : 'English', onTap: _chooseLanguage),
        const SizedBox(height: 18),
        _heading('help_and_legal'.tr()),
        _tile(Icons.support_agent, 'help'.tr(), 'help_description'.tr(), onTap: _openSupport),
        _tile(Icons.privacy_tip_outlined, 'privacy_policy'.tr(), 'privacy_policy_subtitle'.tr(),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LegalInformationPage(showPrivacy: true)))),
        _tile(Icons.description_outlined, 'terms_and_conditions_title'.tr(), 'terms_and_conditions_subtitle'.tr(),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LegalInformationPage(showPrivacy: false)))),
        const SizedBox(height: 18),
        _heading('account_actions'.tr()),
        _tile(Icons.person_add_alt_1, 'invite_friends'.tr(), 'invite_friends_unavailable'.tr(), onTap: _showReferralInfo),
        _tile(Icons.delete_outline, 'delete_account'.tr(), 'delete_account_description'.tr(),
          color: Colors.redAccent, onTap: _showDeleteAccountInfo),
        const SizedBox(height: 12),
        Text('settings_security_note'.tr(), style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12)),
      ]),
    );
  }

  Widget _heading(String title) => Padding(padding: const EdgeInsets.only(bottom: 8, left: 4),
    child: Text(title, style: const TextStyle(color: Colors.orange, fontWeight: FontWeight.bold, fontSize: 15)));

  Widget _tile(IconData icon, String title, String subtitle, {VoidCallback? onTap, Widget? trailing, Color? color}) => Card(
    color: Theme.of(context).colorScheme.surface, margin: const EdgeInsets.only(bottom: 8),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    child: ListTile(onTap: onTap, leading: Icon(icon, color: color ?? Colors.orange),
      title: Text(title, style: TextStyle(color: color ?? Theme.of(context).colorScheme.onSurface, fontWeight: FontWeight.w600)),
      subtitle: Text(subtitle, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
      trailing: trailing ?? Icon(onTap == null ? Icons.info_outline : Icons.chevron_right, color: Theme.of(context).colorScheme.onSurfaceVariant)),
  );
}
