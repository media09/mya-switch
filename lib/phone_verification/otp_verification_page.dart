import 'package:firebase_auth/firebase_auth.dart';
import 'package:mya_switch/services/phone_auth_service.dart';
import 'package:flutter/material.dart';

class OtpVerificationPage extends StatefulWidget {
  final String verificationId;
  final String phoneNumber;
  final String oldPhoneNumber; // not used in add-new mode, but kept for flexibility
  final Future<void> Function()? onVerified; // async callback after success

  const OtpVerificationPage({
    super.key,
    required this.verificationId,
    required this.phoneNumber,
    this.oldPhoneNumber = '',
    this.onVerified,
  });

  @override
  State<OtpVerificationPage> createState() => _OtpVerificationPageState();
}

class _OtpVerificationPageState extends State<OtpVerificationPage> {
  final _codeController = TextEditingController();

  bool _verifying = false;
  bool _showResend = false;
  String? _errorMessage;

  late String _verificationId;

  @override
  void initState() {
    super.initState();
    _verificationId = widget.verificationId;
  }

  Future<void> _verifyCode() async {
    final code = _codeController.text.trim();
    if (code.length != 6) {
      if (mounted) setState(() => _errorMessage = 'Please enter a 6-digit code');
      return;
    }
    if (!mounted) return;
    setState(() {
      _verifying = true;
      _errorMessage = null;
    });

    try {
      // Verify in an isolated Firebase Auth instance and let the server
      // atomically register ownership. Never replace the primary Auth phone.
      await PhoneAuthService.registerVerifiedNumber(
        verificationId: _verificationId,
        smsCode: code,
        phoneNumber: widget.phoneNumber,
      );
      if (widget.onVerified != null) await widget.onVerified!();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Phone number verified successfully')),
        );
        Navigator.of(context).pop(); // pop back to PhoneVerificationPage
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) setState(() { _errorMessage = e.message; _verifying = false; });
    } catch (_) {
      if (mounted) setState(() { _errorMessage = 'Verification failed. Please try again.'; _verifying = false; });
    }
  }

  void _resendCode() {
    setState(() {
      _showResend = false;
    });

    PhoneAuthService.startVerification(
      phoneNumber: widget.phoneNumber,
      onFailed: (error) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Verification failed: ${error.message}')),
        );
        setState(() => _showResend = true);
      },
      onAutoVerified: (credential) async {
        try {
          await PhoneAuthService.registerCredential(
            credential: credential,
            phoneNumber: widget.phoneNumber,
          );
          if (widget.onVerified != null) await widget.onVerified!();
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Phone number verified successfully')),
          );
          Navigator.of(context).pop();
        } catch (error) {
          if (mounted) setState(() {
            _errorMessage = error.toString();
            _showResend = true;
          });
        }
      },
      onCodeSent: (verificationId) {
        if (!mounted) return;
        setState(() => _verificationId = verificationId);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Verification code resent')),
        );
      },
    );
  }

  void _cancelVerification() {
    Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0A),
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.primary,
        title: const Text('Enter Verification Code', style: TextStyle(color: Colors.black)),
        iconTheme: const IconThemeData(color: Colors.black),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Text('A verification code was sent to ${widget.phoneNumber}',
                style: const TextStyle(color: Colors.white70)),
            const SizedBox(height: 20),
            TextField(
              controller: _codeController,
              keyboardType: TextInputType.number,
              maxLength: 6,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                labelText: '6-digit code',
                counterText: '',
                errorText: _errorMessage,
                enabled: !_verifying,
                border: const OutlineInputBorder(),
                labelStyle: const TextStyle(color: Colors.white70),
              ),
            ),
            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: _verifying ? null : _verifyCode,
              style: ElevatedButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.primary),
              child: _verifying
                  ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(color: Colors.black, strokeWidth: 2))
                  : const Text('Verify', style: TextStyle(color: Colors.black)),
            ),
            const SizedBox(height: 10),
            if (_showResend)
              TextButton(
                onPressed: _resendCode,
                child: const Text('Send Another Code', style: TextStyle(color: Colors.white70)),
              ),
            TextButton(
              onPressed: _cancelVerification,
              child: const Text('Cancel Verification', style: TextStyle(color: Colors.redAccent)),
            ),
          ],
        ),
      ),
    );
  }
}
