import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';


class EmailOtpVerificationScreen extends StatefulWidget {
  final String email;
  final Future<void> Function(User user) onVerified;

  const EmailOtpVerificationScreen({
    Key? key,
    required this.email,
    required this.onVerified,
  }) : super(key: key);

  @override
  State<EmailOtpVerificationScreen> createState() => _EmailOtpVerificationScreenState();
}

class _EmailOtpVerificationScreenState extends State<EmailOtpVerificationScreen> {
  final _otpController = TextEditingController();
  bool _isLoading = false;
  String? _errorText;

  Future<void> _verifyOtp() async {
    setState(() {
      _isLoading = true;
      _errorText = null;
    });

    final codeEntered = _otpController.text.trim();

    if (codeEntered.length != 6) {
      setState(() {
        _errorText = tr('enter_valid_otp');
        _isLoading = false;
      });
      return;
    }

    try {
      final doc = await FirebaseFirestore.instance.collection('verifications').doc(widget.email).get();

      if (!doc.exists) {
        setState(() {
          _errorText = tr('no_verification_found');
          _isLoading = false;
        });
        return;
      }

      final data = doc.data()!;
      final code = data['code'] as String;
      final expiresAt = (data['expiresAt'] as Timestamp).toDate();

      if (DateTime.now().isAfter(expiresAt)) {
        setState(() {
          _errorText = tr('otp_expired');
          _isLoading = false;
        });
        return;
      }

      if (codeEntered != code) {
        setState(() {
          _errorText = tr('otp_incorrect');
          _isLoading = false;
        });
        return;
      }

      // OTP matches & valid, now sign in user with Firebase Auth using email link or password
      // For simplicity, let's assume you want to sign in anonymously or check user in Firestore.

      final query = await FirebaseFirestore.instance
          .collection('users')
          .where('email', isEqualTo: widget.email)
          .limit(1)
          .get();

      if (query.docs.isEmpty) {
        setState(() {
          _errorText = tr('user_not_found');
          _isLoading = false;
        });
        return;
      }

      final userDoc = query.docs.first;

      // Assuming userId == Firebase UID (you can customize)
      final userId = userDoc.id;

      final user = FirebaseAuth.instance.currentUser;

      if (user == null || user.uid != userId) {
        // Sign in anonymously or via custom token if you have your auth system.
        // For now, just throw an error that user is not signed in.
        setState(() {
          _errorText = tr('user_not_signed_in');
          _isLoading = false;
        });
        return;
      }

      // Call onVerified callback for navigation
      await widget.onVerified(user);
    } catch (e) {
      setState(() {
        _errorText = tr('something_went_wrong');
        _isLoading = false;
      });
    }
  }

  @override
  void dispose() {
    _otpController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Color darkBackground = const Color(0xFF121212);
    final Color darkSurface = const Color(0xFF1E1E1E);
    final Color lightText = Colors.white70;

    return Scaffold(
      backgroundColor: darkBackground,
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.primary,
        title: Text(tr('verify_email'), style: const TextStyle(color: Colors.black)),
        leading: BackButton(color: Colors.black),
        systemOverlayStyle: SystemUiOverlayStyle.light,
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Text(
              '${tr('enter_code_sent_to')} ${widget.email}',
              style: TextStyle(color: lightText, fontSize: 16),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            TextField(
              controller: _otpController,
              keyboardType: TextInputType.number,
              maxLength: 6,
              style: TextStyle(color: lightText, fontSize: 24, letterSpacing: 8),
              decoration: InputDecoration(
                hintText: '123456',
                errorText: _errorText,
                counterText: '',
                filled: true,
                fillColor: darkSurface,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                onPressed: _isLoading ? null : _verifyOtp,
                child: _isLoading
                    ? const CircularProgressIndicator()
                    : Text(tr('verify'), style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
