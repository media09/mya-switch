import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:easy_localization/easy_localization.dart';
import 'signupsecurity.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class OtpVerificationScreen extends StatefulWidget {
  final String email;

  const OtpVerificationScreen({super.key, required this.email});

  @override
  State<OtpVerificationScreen> createState() => _OtpVerificationScreenState();
}

class _OtpVerificationScreenState extends State<OtpVerificationScreen> with AutomaticKeepAliveClientMixin {
  final _formKey = GlobalKey<FormState>();
  final _otpController = TextEditingController();
  bool _isLoading = false;

  @override
  bool get wantKeepAlive => true; // <--- Keeps state alive on background/resume

  @override
  void dispose() {
    _otpController.dispose();
    super.dispose();
  }

  Future<void> _verifyOtp() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);

    try {
      final enteredCode = _otpController.text.trim();
      final docRef = FirebaseFirestore.instance.collection('verifications').doc(widget.email);
      final docSnap = await docRef.get();

      if (!docSnap.exists || docSnap['code'] != enteredCode) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('invalid_otp_code'))),
        );
        setState(() => _isLoading = false);
        return;
      }

      await docRef.delete();

      if (mounted) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => SignupSecurityScreen(email: widget.email),
          ),
        );
      }
    } catch (e) {
      debugPrint('Verification failed: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('something_went_wrong'))),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _resendCode() async {
    setState(() => _isLoading = true);

    try {
      final newCode = (100000 + Random().nextInt(900000)).toString();
      await FirebaseFirestore.instance.collection('verifications').doc(widget.email).update({
        'code': newCode,
        'expiresAt': Timestamp.fromDate(DateTime.now().add(const Duration(minutes: 5)))
      });

      await FirebaseFirestore.instance.collection('mail').add({
        'to': [widget.email],
        'message': {
          'subject': 'Your New OTP Code',
          'text': 'Your new code is $newCode. It expires in 5 minutes.'
        }
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('new_code_sent'))),
        );
      }
    } catch (e) {
      debugPrint('Resend failed: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('something_went_wrong'))),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context); // <--- Needed with AutomaticKeepAliveClientMixin
    final darkBackground = const Color(0xFF121212);
    final darkSurface = const Color(0xFF1E1E1E);

    return WillPopScope(
      onWillPop: () async => !_isLoading, // Prevent back press during loading
      child: Scaffold(
        backgroundColor: darkBackground,
        resizeToAvoidBottomInset: true,
        appBar: AppBar(
          backgroundColor: Theme.of(context).colorScheme.primary,
          leading: BackButton(
            color: Colors.black,
            onPressed: _isLoading ? null : () => Navigator.pop(context),
          ),
          title: Text(tr('confirm_email'), style: const TextStyle(color: Colors.black)),
          actions: const [Icon(Icons.help_outline, color: Colors.black)],
          systemOverlayStyle: SystemUiOverlayStyle.light,
        ),
        body: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: IntrinsicHeight(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      children: [
                        Text(
                          tr('we_sent_you_code_to_email', args: [widget.email]),
                          style: TextStyle(fontSize: 14, color: Theme.of(context).colorScheme.primaryFixed),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 30),
                        TextFormField(
                          controller: _otpController,
                          keyboardType: TextInputType.number,
                          maxLength: 6,
                          style: const TextStyle(letterSpacing: 2, color: Colors.white),
                          decoration: InputDecoration(
                            labelText: tr('confirmation_code'),
                            labelStyle: const TextStyle(color: Colors.white70),
                            filled: true,
                            fillColor: darkSurface,
                            counterText: '',
                            border: const UnderlineInputBorder(borderSide: BorderSide(color: Colors.grey)),
                            enabledBorder: const UnderlineInputBorder(borderSide: BorderSide(color: Colors.grey)),
                            focusedBorder: UnderlineInputBorder(
                              borderSide: BorderSide(color: Theme.of(context).colorScheme.primary),
                            ),
                          ),
                          validator: (value) {
                            if (value == null || value.length != 6) {
                              return tr('enter_6_digit_code');
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          spacing: 12,
                          runSpacing: 8,
                          children: [
                            TextButton(
                              onPressed: _isLoading ? null : _resendCode,
                              child: Text(tr('send_another_code'), style: TextStyle(color: Theme.of(context).colorScheme.primary)),
                            ),
                            TextButton(
                              onPressed: _isLoading ? null : () => Navigator.pop(context),
                              child: Text(tr('quit_sign_up'), style: TextStyle(color: Theme.of(context).colorScheme.primary)),
                            ),
                          ],
                        ),
                        const Spacer(),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton(
                            onPressed: _isLoading ? null : _verifyOtp,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Theme.of(context).colorScheme.tertiaryFixed,
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
                            ),
                            child: _isLoading
                                ? const CircularProgressIndicator(color: Colors.white)
                                : Text(tr('next'), style: const TextStyle(fontSize: 18, color: Colors.white)),
                          ),
                        ),
                        const SizedBox(height: 40),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
