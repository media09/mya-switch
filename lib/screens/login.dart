import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:intl_phone_field/intl_phone_field.dart';
import 'package:mya_switch/screens/signupsecurity.dart';
import 'package:mya_switch/widgets/home_controller.dart';
import 'package:mya_switch/screens/termsandconditionspage.dart';
import 'resetpasswordpage.dart';


class LoginPage extends StatefulWidget {
  const LoginPage({Key? key}) : super(key: key);

  @override
  State<LoginPage> createState() => _LoginPageState();
}

enum LoginMode { phone, email }

class _LoginPageState extends State<LoginPage> {
  LoginMode _loginMode = LoginMode.email;

  final _emailController = TextEditingController();
  final _phoneController = TextEditingController();
  final _passwordController = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  bool _isLoading = false;
  bool _obscurePassword = true;
  String _fullPhone = '';

  final Color darkBackground = const Color(0xFF121212);
  final Color darkSurface = const Color(0xFF1E1E1E);

  @override
  void dispose() {
    _emailController.dispose();
    _phoneController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _showMessage(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _checkUserProfileAndNavigate(User user) async {
    final doc = await FirebaseFirestore.instance.collection('users').doc(user.uid).get();

    if (!doc.exists) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => SignupSecurityScreen(email: user.email ?? ''),
        ),
      );
    } else {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => const HomeController(initialIndex: 2),
        ),
      );
    }
  }

  Future<void> _loginWithEmailPassword() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);
    final email = _emailController.text.trim();
    final password = _passwordController.text;

    try {
      final UserCredential cred = await FirebaseAuth.instance
          .signInWithEmailAndPassword(email: email, password: password);
      final user = cred.user;

      if (user == null) {
        _showMessage('login_failed_user_null'.tr());
      } else {
        await user.reload();
        if (!user.emailVerified) {
_showMessage('verify_email_before_login'.tr());          await FirebaseAuth.instance.signOut();
        } else {
          await _checkUserProfileAndNavigate(user);
        }
      }
    } on FirebaseAuthException catch (e) {
      if (e.code == 'user-not-found') _showMessage('no_user_found_email'.tr());
      else if (e.code == 'wrong-password') _showMessage('incorrect_password'.tr());
      else if (e.code == 'invalid-email') _showMessage('invalid_email_format'.tr());
      else if (e.code == 'user-disabled') _showMessage('user_account_disabled'.tr());
      else _showMessage('Login error: ${e.message}');
    } catch (e) {
      _showMessage('Login error. Please try again.');
    } finally {
      setState(() => _isLoading = false);
    }
  }

Future<void> _loginWithPhoneAndPassword() async {
  if (!_formKey.currentState!.validate() || _isLoading) return;
  final phoneNumber = _fullPhone.trim();
  if (phoneNumber.isEmpty) { _showMessage('enter_phone_number'.tr()); return; }
  setState(() => _isLoading = true);
  try {
    final query = await FirebaseFirestore.instance.collection('users')
        .where('phone', isEqualTo: phoneNumber).limit(2).get();
    if (query.docs.isEmpty) { _showMessage('no_user_found_phone'.tr()); return; }
    if (query.docs.length != 1) {
      _showMessage('This phone number is linked to multiple profiles. Contact support.');
      return;
    }
    final expectedUid = query.docs.first.id;
    await FirebaseAuth.instance.verifyPhoneNumber(
      phoneNumber: phoneNumber,
      verificationCompleted: (credential) async {
        try {
          final result = await FirebaseAuth.instance.signInWithCredential(credential);
          if (result.user?.uid != expectedUid) {
            await FirebaseAuth.instance.signOut();
            if (mounted) _showMessage('Phone number does not match this account.');
            return;
          }
          if (result.user != null && mounted) await _checkUserProfileAndNavigate(result.user!);
        } on FirebaseAuthException catch (e) {
          if (mounted) _showMessage(e.message ?? 'Phone sign-in failed.');
        }
      },
      verificationFailed: (e) { if (mounted) _showMessage(e.message ?? 'Phone verification failed.'); },
      codeSent: (verificationId, resendToken) {
        if (!mounted) return;
        Navigator.push(context, MaterialPageRoute(builder: (_) => _PhoneLoginCodeScreen(
          verificationId: verificationId, phoneNumber: phoneNumber,
          expectedUid: expectedUid, onSignedIn: _checkUserProfileAndNavigate,
        )));
      },
      codeAutoRetrievalTimeout: (_) {},
    );
  } on FirebaseAuthException catch (e) {
    _showMessage(e.message ?? 'Phone sign-in failed.');
  } catch (_) {
    _showMessage('login_error'.tr());
  } finally {
    if (mounted) setState(() => _isLoading = false);
  }
}

Future<void> _loginWithGoogle() async {
    try {
      final GoogleSignIn googleSignIn = GoogleSignIn();
      final GoogleSignInAccount? googleUser = await googleSignIn.signIn();
      if (googleUser == null) return;

      final GoogleSignInAuthentication googleAuth = await googleUser.authentication;
      final credential = GoogleAuthProvider.credential(
        accessToken: googleAuth.accessToken,
        idToken: googleAuth.idToken,
      );

      final userCredential = await FirebaseAuth.instance.signInWithCredential(credential);
      final user = userCredential.user;
      if (user != null) await _checkUserProfileAndNavigate(user);
    } catch (e) {
_showMessage('google_sign_in_error'.tr(args: [e.toString()]));
    }
  }

  Widget _buildPhoneLogin() {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
Text('phone_number'.tr(), style: TextStyle(color: Theme.of(context).colorScheme.primary)),
          const SizedBox(height: 8),
          IntlPhoneField(
            controller: _phoneController,
            initialCountryCode: 'CM',
            decoration: InputDecoration(
hintText: 'phone'.tr(),
              filled: true,
              fillColor: darkSurface,
              border: const UnderlineInputBorder(),
            ),
            style: TextStyle(color: Theme.of(context).colorScheme.primary),
            onChanged: (phone) => _fullPhone = phone.completeNumber,
            validator: (value) {
              if (_fullPhone.isEmpty) return 'enter_phone_number'.tr();
              return null;
            },
          ),
          const SizedBox(height: 16),
          Text('password'.tr(), style: TextStyle(color: Theme.of(context).colorScheme.primary)),
          const SizedBox(height: 8),
          TextFormField(
            controller: _passwordController,
            obscureText: _obscurePassword,
            style: TextStyle(color: Theme.of(context).colorScheme.primary),
            decoration: InputDecoration(
              hintText: 'password'.tr(),
              filled: true,
              fillColor: darkSurface,
              border: const UnderlineInputBorder(),
              suffixIcon: IconButton(
                icon: Icon(
                  _obscurePassword ? Icons.visibility : Icons.visibility_off,
                  color: Theme.of(context).colorScheme.primary,
                ),
                onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
              ),
            ),
            validator: (value) {
              if (value == null || value.length < 6) return 'password_min_length'.tr();
              return null;
            },
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              onPressed: _isLoading ? null : _loginWithPhoneAndPassword,
              child: _isLoading
                  ? const CircularProgressIndicator()
                  : Text('send_otp'.tr(), style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmailLogin() {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('email'.tr(), style: TextStyle(color: Theme.of(context).colorScheme.primary)),
          const SizedBox(height: 8),
          TextFormField(
            controller: _emailController,
            keyboardType: TextInputType.emailAddress,
            style: TextStyle(color: Theme.of(context).colorScheme.primary),
            decoration: InputDecoration(
              hintText: 'email'.tr(),
              filled: true,
              fillColor: darkSurface,
              border: const UnderlineInputBorder(),
            ),
            validator: (value) {
              if (value == null || value.isEmpty) return 'enter_email'.tr();
              final emailRegex = RegExp(r'^[\w\.-]+@([\w-]+\.)+[\w-]{2,4}$');
              if (!emailRegex.hasMatch(value)) return 'invalid_email'.tr();
              return null;
            },
          ),
          const SizedBox(height: 16),
          Text('password'.tr(), style: TextStyle(color: Theme.of(context).colorScheme.primary)),
          const SizedBox(height: 8),
          TextFormField(
            controller: _passwordController,
            obscureText: _obscurePassword,
            style: TextStyle(color: Theme.of(context).colorScheme.primary),
            decoration: InputDecoration(
              hintText: 'password'.tr(),
              filled: true,
              fillColor: darkSurface,
              border: const UnderlineInputBorder(),
              suffixIcon: IconButton(
                icon: Icon(
                  _obscurePassword ? Icons.visibility : Icons.visibility_off,
                  color: Theme.of(context).colorScheme.primary,
                ),
                onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
              ),
            ),
            validator: (value) {
              if (value == null || value.length < 6) return 'password_min_length'.tr();
              return null;
            },
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              onPressed: _isLoading ? null : _loginWithEmailPassword,
              child: _isLoading
                  ? const CircularProgressIndicator()
                  : Text('login'.tr(), style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
  onPressed: _loginWithGoogle,
  icon: Image.asset('assets/images/Google__G__logo.png', height: 20),
  label: Text('login_with_google'.tr(), style: const TextStyle(fontWeight: FontWeight.w600)),

              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: Colors.black87,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: darkBackground,
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.primary,
        leading: const BackButton(color: Colors.black),
        title: Text('login'.tr(), style: const TextStyle(color: Colors.black)),
        actions: [
          IconButton(
            icon: const Icon(Icons.help_outline, color: Colors.black),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const HomeController(initialIndex: 2),
                ),
              );
            },
          ),
        ],
        systemOverlayStyle: SystemUiOverlayStyle.light,
        elevation: 0,
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: SingleChildScrollView(
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ChoiceChip(
                    label: Text('phone'.tr()),
                    selected: _loginMode == LoginMode.phone,
                    selectedColor: Theme.of(context).colorScheme.primary,
                    backgroundColor: Colors.white,
                    onSelected: (selected) {
                      if (selected) {
                        setState(() {
                          _loginMode = LoginMode.phone;
                          _emailController.clear();
                          _passwordController.clear();
                          _phoneController.clear();
                        });
                      }
                    },
                  ),
                  const SizedBox(width: 12),
                  ChoiceChip(
                    label: Text('email'.tr()),
                    selected: _loginMode == LoginMode.email,
                    selectedColor: Theme.of(context).colorScheme.primary,
                    backgroundColor: Colors.white,
                    onSelected: (selected) {
                      if (selected) {
                        setState(() {
                          _loginMode = LoginMode.email;
                          _emailController.clear();
                          _passwordController.clear();
                          _phoneController.clear();
                        });
                      }
                    },
                  ),
                ],
              ),
              const SizedBox(height: 24),
              if (_loginMode == LoginMode.phone) _buildPhoneLogin(),
              if (_loginMode == LoginMode.email) _buildEmailLogin(),
              const SizedBox(height: 24),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
  onPressed: () {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ResetPasswordPage()),
    );
  },
  child: Text(
    'forgot_password'.tr(),
    style: TextStyle(
      decoration: TextDecoration.underline,
      color: Theme.of(context).colorScheme.primary,
    ),
  ),
),

              ),
              const SizedBox(height: 24),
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




            ],
          ),
        ),
      ),
    );
  }
}


class _PhoneLoginCodeScreen extends StatefulWidget {
  final String verificationId, phoneNumber, expectedUid;
  final Future<void> Function(User user) onSignedIn;
  const _PhoneLoginCodeScreen({required this.verificationId, required this.phoneNumber,
    required this.expectedUid, required this.onSignedIn});
  @override
  State<_PhoneLoginCodeScreen> createState() => _PhoneLoginCodeScreenState();
}
class _PhoneLoginCodeScreenState extends State<_PhoneLoginCodeScreen> {
  final _codeController = TextEditingController();
  bool _loading = false;
  String? _error;
  @override
  void dispose() { _codeController.dispose(); super.dispose(); }
  Future<void> _verify() async {
    final code = _codeController.text.trim();
    if (code.length != 6 || _loading) { setState(() => _error = 'Enter the 6-digit SMS code.'); return; }
    setState(() { _loading = true; _error = null; });
    try {
      final credential = PhoneAuthProvider.credential(verificationId: widget.verificationId, smsCode: code);
      final result = await FirebaseAuth.instance.signInWithCredential(credential);
      final user = result.user;
      if (user == null || user.uid != widget.expectedUid) {
        await FirebaseAuth.instance.signOut();
        throw FirebaseAuthException(code: 'phone-account-mismatch',
          message: 'This number is not linked to the expected MYA account.');
      }
      if (mounted) await widget.onSignedIn(user);
    } on FirebaseAuthException catch (e) {
      if (mounted) setState(() => _error = e.message ?? 'Invalid or expired SMS code.');
    } catch (_) {
      if (mounted) setState(() => _error = 'Unable to complete phone sign-in.');
    } finally { if (mounted) setState(() => _loading = false); }
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('Verify ${widget.phoneNumber}')),
    body: Padding(padding: const EdgeInsets.all(20), child: Column(children: [
      TextField(controller: _codeController, keyboardType: TextInputType.number, maxLength: 6,
        decoration: InputDecoration(labelText: 'SMS verification code', errorText: _error)),
      const SizedBox(height: 16),
      SizedBox(width: double.infinity, child: ElevatedButton(onPressed: _loading ? null : _verify,
        child: _loading ? const CircularProgressIndicator() : const Text('Verify and sign in'))),
    ])),
  );
}
