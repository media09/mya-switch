import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:intl_phone_field/intl_phone_field.dart';
import 'package:mya_switch/widgets/home_controller.dart';
import 'signupsecurity.dart';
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
    if (_isLoading) return;

    setState(() => _isLoading = true);
    try {
      final email = _emailController.text.trim().toLowerCase();
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => SignupSecurityScreen(email: email),
        ),
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  final GoogleSignIn googleSignIn = GoogleSignIn();

Future<String?> _collectGoogleSignupPhone() async {
  String fullPhone = '';
  String? error;
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setDialogState) => AlertDialog(
        title: Text('phone_number'.tr()),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('phone_saved_unverified_note'.tr()),
            const SizedBox(height: 12),
            IntlPhoneField(
              initialCountryCode: 'CM',
              decoration: InputDecoration(
                labelText: 'phone_number'.tr(),
                errorText: error,
              ),
              onChanged: (phone) {
                fullPhone = phone.completeNumber;
                error = null;
              },
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text('cancel'.tr()),
          ),
          ElevatedButton(
            onPressed: () {
              final digits = fullPhone.replaceAll(RegExp(r'[^0-9]'), '');
              if (digits.length < 8 || digits.length > 15) {
                setDialogState(() => error = 'phone_number_invalid'.tr());
                return;
              }
              Navigator.pop(dialogContext, fullPhone);
            },
            child: Text('continue'.tr()),
          ),
        ],
      ),
    ),
  );
}

Future<void> _handleGoogleSignup() async {
  if (_isLoading) return;
  setState(() => _isLoading = true);
  try {
    final GoogleSignInAccount? googleUser = await googleSignIn.signIn();
    if (googleUser == null) return;

    final googleAuth = await googleUser.authentication;
    final credential = GoogleAuthProvider.credential(
      accessToken: googleAuth.accessToken,
      idToken: googleAuth.idToken,
    );
    final userCredential = await FirebaseAuth.instance.signInWithCredential(credential);
    final user = userCredential.user;
    if (user == null) throw FirebaseAuthException(
      code: 'google-user-null',
      message: 'Google authentication returned no user.',
    );

    final userRef = FirebaseFirestore.instance.collection('users').doc(user.uid);
    final doc = await userRef.get();
    final savedPhone = (doc.data()?['phone'] ?? user.phoneNumber ?? '').toString().trim();
    var phone = savedPhone;
    if (phone.isEmpty) {
      final enteredPhone = await _collectGoogleSignupPhone();
      if (enteredPhone == null) {
        await FirebaseAuth.instance.signOut();
        await googleSignIn.signOut();
        return;
      }
      phone = enteredPhone;
    }
    if (!doc.exists) {
      await userRef.set({
        'email': user.email ?? '',
        'fullName': user.displayName ?? '',
        'phone': phone,
        'createdAt': FieldValue.serverTimestamp(),
      });
    } else if ((doc.data()?['phone'] ?? '').toString().trim().isEmpty) {
      await userRef.set({'phone': phone}, SetOptions(merge: true));
    }

    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => HomeController(initialIndex: 2)),
      (route) => false,
    );
  } on FirebaseAuthException catch (e) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message ?? 'Google sign-in failed.')),
      );
    }
  } catch (e) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Google sign-in failed. Please try again.')),
      );
    }
  } finally {
    if (mounted) setState(() => _isLoading = false);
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
                    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$').hasMatch(value)) {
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
).hasMatch(value)) {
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
).hasMatch(value)) {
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
).hasMatch(value)) {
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
