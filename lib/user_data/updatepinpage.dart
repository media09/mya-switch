import 'package:easy_localization/easy_localization.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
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
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  bool _hasPin = false;
  bool _showPasswordPrompt = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _checkIfPinExists();
  }

  Future<void> _checkIfPinExists() async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return;
    final doc = await _firestore.collection('users').doc(uid).get();
    setState(() {
      _hasPin = doc.data()?['pin'] != null;
      _showPasswordPrompt = _hasPin;
      _loading = false;
    });
  }

  Future<void> _savePin() async {
    final uid = _auth.currentUser?.uid;
    final pin = _pinController.text.trim();

    if (uid == null || pin.length != 4) {
      _showSnack('enter_valid_pin'.tr());
      return;
    }

    try {
      await _firestore.collection('users').doc(uid).set({
        'pin': pin
      }, SetOptions(merge: true));

      _showSnack(_hasPin ? 'pin_updated_successfully'.tr() : 'pin_set_successfully'.tr());
      Navigator.pop(context);
    } catch (e) {
      _showSnack('failed_to_save_pin'.tr());
    }
  }

  Future<void> _verifyPasswordAndProceed() async {
    final password = _passwordController.text.trim();
    final user = _auth.currentUser;

    if (user == null || password.isEmpty) {
      _showSnack('please_enter_password'.tr());
      return;
    }

    final cred = EmailAuthProvider.credential(
      email: user.email!,
      password: password,
    );

    try {
      await user.reauthenticateWithCredential(cred);
      setState(() => _showPasswordPrompt = false);
    } catch (e) {
      _showSnack('invalid_password'.tr());
    }
  }

  void _showSnack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: Colors.red),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0A),
      appBar: AppBar(
        backgroundColor: Colors.orange,
        title: Text(_hasPin ? 'update_pin'.tr() : 'set_pin'.tr(),
            style: const TextStyle(color: Colors.black)),
        iconTheme: const IconThemeData(color: Colors.black),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: Colors.orange))
          : Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  if (_showPasswordPrompt) ...[
                    Text('please_confirm_password'.tr(),
                        style: const TextStyle(color: Colors.white70),
                        textAlign: TextAlign.center),
                    const SizedBox(height: 20),
                    TextField(
                      controller: _passwordController,
                      obscureText: true,
                      decoration: _inputDecoration('password'.tr()),
                      style: const TextStyle(color: Colors.white),
                    ),
                    const SizedBox(height: 20),
                    ElevatedButton(
                      onPressed: _verifyPasswordAndProceed,
                      style: _btnStyle(),
                      child: Text('verify_password'.tr()),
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
                      onPressed: _savePin,
                      style: _btnStyle(),
                      child: Text(_hasPin ? 'update_pin_button'.tr() : 'set_pin_button'.tr()),
                    ),
                  ]
                ],
              ),
            ),
    );
  }

  InputDecoration _inputDecoration(String hint) => InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(color: Colors.white54),
        filled: true,
        fillColor: Colors.grey[900],
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
      );

  ButtonStyle _btnStyle() => ElevatedButton.styleFrom(
        backgroundColor: Colors.orange,
        foregroundColor: Colors.black,
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 14),
      );
}
