import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';

class ChangePasswordPage extends StatefulWidget {
  const ChangePasswordPage({super.key});
  @override
  State<ChangePasswordPage> createState() => _ChangePasswordPageState();
}

class _ChangePasswordPageState extends State<ChangePasswordPage> {
  final currentPasswordController = TextEditingController();
  final newPasswordController = TextEditingController();
  final confirmPasswordController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool isLoading = false;
  User? get currentUser => FirebaseAuth.instance.currentUser;
  bool get _supportsPasswordChange =>
      currentUser?.providerData.any((p) => p.providerId == 'password') ?? false;

  Future<void> _changePassword() async {
    if (isLoading || !_supportsPasswordChange || !_formKey.currentState!.validate()) return;
    final user = currentUser;
    if (user == null || user.email == null) { _showError('password_change_unavailable'.tr()); return; }
    final newPassword = newPasswordController.text.trim();
    if (newPassword != confirmPasswordController.text.trim()) { _showError('passwords_do_not_match'.tr()); return; }
    if (newPassword.length < 6) { _showError('password_too_short'.tr()); return; }
    setState(() => isLoading = true);
    try {
      final credential = EmailAuthProvider.credential(email: user.email!, password: currentPasswordController.text.trim());
      await user.reauthenticateWithCredential(credential);
      await user.updatePassword(newPassword);
      if (!mounted) return;
      await showDialog<void>(context: context, builder: (dialogContext) => AlertDialog(
        title: const Icon(Icons.check_circle, color: Colors.green, size: 56),
        content: Text('password_updated_successfully'.tr(), style: TextStyle(color: Theme.of(dialogContext).colorScheme.onSurface), textAlign: TextAlign.center),
        actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text('ok'.tr()))],
      ));
      if (mounted) Navigator.pop(context);
    } on FirebaseAuthException catch (e) {
      if (mounted) _showError(e.message ?? 'something_went_wrong'.tr());
    } catch (_) {
      if (mounted) _showError('something_went_wrong'.tr());
    } finally { if (mounted) setState(() => isLoading = false); }
  }

  void _showError(String message) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message), backgroundColor: Colors.red));
  }

  @override
  void dispose() {
    currentPasswordController.dispose();
    newPasswordController.dispose();
    confirmPasswordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = currentUser;
    return Scaffold(
      appBar: AppBar(backgroundColor: Theme.of(context).colorScheme.primary, foregroundColor: Theme.of(context).colorScheme.onPrimary, title: Text('change_password'.tr())),
      body: user == null
        ? Center(child: Text('user_not_signed_in'.tr(), style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)))
        : !_supportsPasswordChange
          ? Padding(padding: const EdgeInsets.all(24), child: Center(child: Text('password_change_unavailable'.tr(),
              style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, height: 1.5), textAlign: TextAlign.center)))
          : SingleChildScrollView(padding: const EdgeInsets.all(20), child: Form(key: _formKey, child: Column(children: [
              _field(currentPasswordController, 'current_password'.tr()),
              _field(newPasswordController, 'new_password'.tr()),
              _field(confirmPasswordController, 'confirm_new_password'.tr()),
              const SizedBox(height: 20),
              SizedBox(width: double.infinity, child: ElevatedButton.icon(
                icon: isLoading ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Theme.of(context).colorScheme.onPrimary)) : const Icon(Icons.save),
                label: Text(isLoading ? 'saving'.tr() : 'update_password'.tr()),
                style: ElevatedButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.primary, foregroundColor: Theme.of(context).colorScheme.onPrimary, padding: const EdgeInsets.symmetric(vertical: 14)),
                onPressed: isLoading ? null : _changePassword,
              )),
            ]))),
    );
  }

  Widget _field(TextEditingController controller, String label) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: TextFormField(controller: controller, obscureText: true, style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
      decoration: InputDecoration(labelText: label, labelStyle: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant), filled: true, fillColor: Theme.of(context).colorScheme.surfaceContainerLow,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none)),
      validator: (value) => value == null || value.isEmpty ? 'required'.tr() : null),
  );
}
