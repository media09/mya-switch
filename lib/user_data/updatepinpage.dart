import 'package:easy_localization/easy_localization.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

class UpdatePinPage extends StatefulWidget {
  const UpdatePinPage({super.key});

  @override
  State<UpdatePinPage> createState() => _UpdatePinPageState();
}

class _UpdatePinPageState extends State<UpdatePinPage> {
  final TextEditingController _pinController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final FirebaseAuth _auth = FirebaseAuth.instance;

  bool _hasPin = false;
  bool _showPasswordPrompt = false;
  bool _loading = true;
  bool _saving = false;
  bool _verifyingPassword = false;

  @override
  void initState() {
    super.initState();
    _checkIfPinExists();
  }

  Future<void> _checkIfPinExists() async {
    if (_auth.currentUser == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      // The status callable also performs the one-time legacy PIN migration.
      final result = await FirebaseFunctions.instance.httpsCallable('getWithdrawalPinStatus').call();
      if (!mounted) return;
      setState(() {
        _hasPin = result.data['hasPin'] == true;
        final hasPasswordProvider = _auth.currentUser?.providerData
                .any((provider) => provider.providerId == 'password') ??
            false;
        // Password accounts reauthenticate here. Phone/Google accounts must have
        // signed in recently; the callable enforces the same ten-minute window.
        _showPasswordPrompt = hasPasswordProvider;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
      _showSnack('Unable to check PIN security. Please try again.');
    }
  }

  Future<void> _savePin() async {
    final uid = _auth.currentUser?.uid;
    final pin = _pinController.text.trim();

    if (_saving) return;
    if (uid == null || pin.length != 4) {
      _showSnack('enter_valid_pin'.tr());
      return;
    }

    setState(() => _saving = true);
    try {
      await FirebaseFunctions.instance.httpsCallable('setWithdrawalPin').call({'pin': pin});
      await _auth.currentUser?.getIdToken(true);
      _showSnack(_hasPin ? 'pin_updated_successfully'.tr() : 'pin_set_successfully'.tr());
      if (mounted) Navigator.pop(context);
    } on FirebaseFunctionsException catch (e) {
      _showSnack(e.message ?? 'failed_to_save_pin'.tr());
    } catch (e) {
      _showSnack('failed_to_save_pin'.tr());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _verifyPasswordAndProceed() async {
    if (_verifyingPassword) return;
    final password = _passwordController.text.trim();
    final user = _auth.currentUser;

    if (user == null || user.email == null || password.isEmpty) {
      _showSnack('please_enter_password'.tr());
      return;
    }

    final cred = EmailAuthProvider.credential(
      email: user.email!,
      password: password,
    );

    setState(() => _verifyingPassword = true);
    try {
      await user.reauthenticateWithCredential(cred);
      await user.getIdToken(true);
      if (mounted) setState(() => _showPasswordPrompt = false);
    } catch (e) {
      _showSnack('invalid_password'.tr());
    } finally {
      if (mounted) setState(() => _verifyingPassword = false);
    }
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: Colors.red),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.primary,
        title: Text(_hasPin ? 'update_pin'.tr() : 'set_pin'.tr(),
            style: TextStyle(color: Theme.of(context).colorScheme.onPrimary)),
        iconTheme: IconThemeData(color: Theme.of(context).colorScheme.onPrimary),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: Colors.orange))
          : Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  if (_showPasswordPrompt) ...[
                    Text('please_confirm_password'.tr(),
                        style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                        textAlign: TextAlign.center),
                    const SizedBox(height: 20),
                    TextField(
                      controller: _passwordController,
                      obscureText: true,
                      decoration: _inputDecoration('password'.tr()),
                      style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
                    ),
                    const SizedBox(height: 20),
                    ElevatedButton(
                      onPressed: _verifyingPassword ? null : _verifyPasswordAndProceed,
                      style: _btnStyle(),
                      child: _verifyingPassword ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Theme.of(context).colorScheme.onPrimary)) : Text('verify_password'.tr()),
                    ),
                  ] else ...[
                    TextField(
                      controller: _pinController,
                      keyboardType: TextInputType.number,
                      maxLength: 4,
                      obscureText: true,
                      decoration: _inputDecoration('enter_4_digit_pin'.tr()),
                      style: const TextStyle(color: Colors.white),
                    ),
                    const SizedBox(height: 20),
                    ElevatedButton(
                      onPressed: _saving ? null : _savePin,
                      style: _btnStyle(),
                      child: _saving ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Theme.of(context).colorScheme.onPrimary)) : Text(_hasPin ? 'update_pin_button'.tr() : 'set_pin_button'.tr()),
                    ),
                  ]
                ],
              ),
            ),
    );
  }

  @override
  void dispose() {
    _pinController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  InputDecoration _inputDecoration(String hint) => InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
        filled: true,
        fillColor: Theme.of(context).colorScheme.surfaceContainerLow,
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
      );

  ButtonStyle _btnStyle() => ElevatedButton.styleFrom(
        backgroundColor: Colors.orange,
        foregroundColor: Theme.of(context).colorScheme.onPrimary,
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 14),
      );
}
