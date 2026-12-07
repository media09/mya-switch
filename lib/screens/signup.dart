import 'dart:math';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mya_switch/widgets/home_controller.dart';
import 'otp_verification.dart';
import 'package:mya_switch/screens/termsandconditionspage.dart';


class SignupScreen extends StatefulWidget {
  const SignupScreen({super.key});

  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends State<SignupScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  bool _isLoading = false;

  final Color darkBackground = const Color(0xFF121212);
  final Color darkSurface = const Color(0xFF1E1E1E);

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _checkAndSendCode() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isLoading = true);

    final email = _emailController.text.trim();

    try {
      final query = await FirebaseFirestore.instance.collection('users').get();
      final existingEmail = query.docs.any((doc) => doc['email'] == email);

      if (existingEmail) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Email already exists')),
        );
        setState(() => _isLoading = false);
        return;
      }

      final code = (100000 + Random().nextInt(900000)).toString();

      await FirebaseFirestore.instance.collection('verifications').doc(email).set({
        'email': email,
        'code': code,
        'expiresAt': Timestamp.fromDate(DateTime.now().add(const Duration(minutes: 5))),
      });

      await FirebaseFirestore.instance.collection('mail').add({
        'to': [email],
        'message': {
          'subject': 'Your OTP Verification Code',
          'text': 'Your verification code is: $code. It expires in 5 minutes.',
        }
      });

      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => OtpVerificationScreen(email: email),
        ),
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Something went wrong')),
      );
    } finally {
      setState(() => _isLoading = false);
    }
  }

  final GoogleSignIn googleSignIn = GoogleSignIn();

Future<void> _handleGoogleSignup() async {
  try {
    final GoogleSignInAccount? googleUser = await googleSignIn.signIn();

    if (googleUser == null) {
      print("❌ Google Sign-In canceled by user.");
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Google Sign-In was cancelled')),
      );
      return;
    }

    final GoogleSignInAuthentication googleAuth = await googleUser.authentication;

    final credential = GoogleAuthProvider.credential(
      accessToken: googleAuth.accessToken,
      idToken: googleAuth.idToken,
    );

    // ✅ This line signs the user into Firebase (if needed)
    final userCredential = await FirebaseAuth.instance.signInWithCredential(credential);

    final user = userCredential.user;
    if (user != null) {
      final userRef = FirebaseFirestore.instance.collection('users').doc(user.uid);
      final doc = await userRef.get();

      if (!doc.exists) {
        await userRef.set({
          'email': user.email,
          'fullName': user.displayName,
          'createdAt': Timestamp.now(),
          'phone': user.phoneNumber ?? '',
          'authProvider': 'google',
        });
      }

      // ✅ Immediate sign-out to avoid auto-login
      await FirebaseAuth.instance.signOut();

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Signup successful. Please login.')),
      );

      // 🔁 Redirect to Login Page
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => HomeController(initialIndex: 2)),
      );
    } else {
      print("❌ Google user is null after sign-in.");
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Failed to get user info from Google')),
      );
    }
  } catch (e, stack) {
    print("❌ Google Sign-In error: $e");
    print("📄 StackTrace:\n$stack");

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Google Sign-In failed: $e')),
    );
  }
}



  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: darkBackground,
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.primary,
        leading: const BackButton(color: Colors.black),
        title: Text(tr('email'), style: const TextStyle(color: Colors.black)),
        systemOverlayStyle: SystemUiOverlayStyle.light,
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Form(
            key: _formKey,
            child: Column(
              children: [
                const SizedBox(height: 20),
                TextFormField(
                  controller: _emailController,
                  keyboardType: TextInputType.emailAddress,
                  style: TextStyle(color: Theme.of(context).colorScheme.primaryFixed),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: darkSurface,
                    labelText: tr('email'),
                    labelStyle: TextStyle(color: Theme.of(context).colorScheme.primaryFixed),
                    border: UnderlineInputBorder(
                      borderSide: BorderSide(color: Theme.of(context).colorScheme.primaryFixed),
                    ),
                    enabledBorder: UnderlineInputBorder(
                      borderSide: BorderSide(color: Theme.of(context).colorScheme.primary),
                    ),
                    focusedBorder: UnderlineInputBorder(
                      borderSide: BorderSide(color: Theme.of(context).colorScheme.primary),
                    ),
                  ),
                  validator: (value) {
                    if (value == null || value.isEmpty) return tr('enter_email');
                    if (!RegExp(r'^[\w\.-]+@([\w-]+\.)+[\w-]{2,4}$').hasMatch(value)) {
                      return tr('invalid_email');
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),

                // Confirmation message
                Text(
                  tr('confirmation_message'),
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.primaryFixed,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 16),

                // Google Sign Up Button
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _handleGoogleSignup,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: Colors.black87,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    icon: Image.asset(
                      'assets/images/Google__G__logo.png',
                      height: 20,
                    ),
                    label: const Text(
                      'Sign up with Google',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ),

               const Spacer(),

// Terms and Conditions text
Padding(
  padding: const EdgeInsets.symmetric(horizontal: 8),
  child: RichText(
    textAlign: TextAlign.center,
    text: TextSpan(
      style: TextStyle(
        color: Theme.of(context).colorScheme.primary,
        fontSize: 14,
      ),
      children: [
        TextSpan(text: tr('agree_terms_start')),
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: GestureDetector(
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const TermsAndConditionsPage(),
                ),
              );
            },
            child: Text(
              tr('agree_terms_link'),
              style: const TextStyle(
                decoration: TextDecoration.underline,
                color: Colors.blue, // Make it clearly blue
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
        TextSpan(text: tr('agree_terms_end')),
      ],
    ),
  ),
),


// NEXT (OTP) button
SizedBox(
  width: double.infinity,
  child: ElevatedButton(
    onPressed: _isLoading ? null : _checkAndSendCode,
    style: ElevatedButton.styleFrom(
      backgroundColor: Theme.of(context).colorScheme.primary,
      padding: const EdgeInsets.symmetric(vertical: 16),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
    ),
    child: _isLoading
        ? const CircularProgressIndicator(color: Colors.white)
        : Text(
            tr('next'),
            style: TextStyle(
              fontSize: 18,
              color: Theme.of(context).colorScheme.primaryFixed,
            ),
          ),
  ),
),
const SizedBox(height: 20),

              ],
            ),
          ),
        ),
      ),
    );
  }
}
