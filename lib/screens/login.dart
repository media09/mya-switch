import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:intl_phone_field/intl_phone_field.dart';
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
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  bool _isValidPhoneNumber(String phone) {
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    return digits.length >= 8 && digits.length <= 15;
  }

  Future<void> _checkUserProfileAndNavigate(User user) async {
    final userRef = FirebaseFirestore.instance.collection('users').doc(user.uid);
    final doc = await userRef.get();
    if (!doc.exists) {
      // Restore a missing profile for an already authenticated provider account.
      // Merge avoids overwriting any profile fields if another process creates it.
      await userRef.set({
        'email': user.email ?? '',
        'fullName': user.displayName ?? '',
        'phone': user.phoneNumber ?? '',
        'createdAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    }
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const HomeController(initialIndex: 2)),
      (route) => false,
    );
  }

  Future<void> _loginWithEmailPassword() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);
    final email = _emailController.text.trim();
    final password = _passwordController.text;

    try {
      final UserCredential cred = await FirebaseAuth.instance
          .signInWithEmailAndPassword(email: email, password: password);
      final initialUser = cred.user;

      if (initialUser == null) {
        _showMessage('login_failed_user_null'.tr());
      } else {
        await initialUser.reload();
        final user = FirebaseAuth.instance.currentUser ?? initialUser;
        if (!user.emailVerified) {
          // Send a fresh Firebase verification link so users whose original
          // message expired can recover without creating another account.
          try {
            await user.sendEmailVerification();
          } on FirebaseAuthException catch (verificationError) {
            debugPrint('Verification email resend failed: ${verificationError.code}');
          }
          await FirebaseAuth.instance.signOut();
          if (mounted) _showMessage('verify_email_before_login'.tr());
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
      if (mounted) setState(() => _isLoading = false);
    }
  }

Future<void> _completePhoneSignIn(PhoneAuthCredential credential) async {
  final result = await FirebaseAuth.instance.signInWithCredential(credential);
  final user = result.user;
  if (user == null) throw FirebaseAuthException(code: 'phone-user-null');
  DocumentSnapshot<Map<String, dynamic>> profile;
  try {
    profile = await FirebaseFirestore.instance.collection('users').doc(user.uid).get();
  } catch (_) {
    await FirebaseAuth.instance.signOut();
    rethrow;
  }
  if (!profile.exists) {
    if (result.additionalUserInfo?.isNewUser == true) {
      // Firebase Phone Auth creates an Auth user for an unregistered number.
      // Remove only that just-created account; never delete an existing account.
      try {
        await user.delete();
      } catch (_) {
        await FirebaseAuth.instance.signOut();
      }
    } else {
      await FirebaseAuth.instance.signOut();
    }
    throw FirebaseAuthException(
      code: 'phone-profile-not-found',
      message: tr('phone_not_linked_use_link'),
    );
  }
  await _checkUserProfileAndNavigate(user);
}

Future<void> _loginWithPhoneAndPassword() async {
  if (!_formKey.currentState!.validate() || _isLoading) return;
  final phoneNumber = _fullPhone.trim();
  if (!_isValidPhoneNumber(phoneNumber)) { _showMessage('enter_phone_number'.tr()); return; }
  setState(() => _isLoading = true);
  try {
    await FirebaseAuth.instance.verifyPhoneNumber(
      phoneNumber: phoneNumber,
      verificationCompleted: (credential) async {
        try {
          await _completePhoneSignIn(credential);
        } on FirebaseAuthException catch (e) {
          _showMessage(e.message ?? 'Phone sign-in failed.');
        } catch (_) {
          await FirebaseAuth.instance.signOut();
          _showMessage('login_error'.tr());
        }
      },
      verificationFailed: (e) {
        if (mounted) _showMessage(e.message ?? 'Phone verification failed.');
      },
      codeSent: (verificationId, resendToken) {
        if (!mounted) return;
        Navigator.push(context, MaterialPageRoute(builder: (_) => _PhoneLoginCodeScreen(
          verificationId: verificationId,
          phoneNumber: phoneNumber,
          onCredential: _completePhoneSignIn,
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
    if (_isLoading) return;
    setState(() => _isLoading = true);
    try {
      final googleSignIn = GoogleSignIn();
      final googleUser = await googleSignIn.signIn();
      if (googleUser == null) return;

      final googleAuth = await googleUser.authentication;
      final credential = GoogleAuthProvider.credential(
        accessToken: googleAuth.accessToken,
        idToken: googleAuth.idToken,
      );
      final result = await FirebaseAuth.instance.signInWithCredential(credential);
      final user = result.user;
      if (user == null) {
        throw FirebaseAuthException(code: 'google-user-null');
      }
      await _checkUserProfileAndNavigate(user);
    } on FirebaseAuthException catch (e) {
      if (mounted) _showMessage(e.message ?? 'Google sign-in failed.');
    } catch (e) {
      if (mounted) _showMessage('google_sign_in_error'.tr(args: [e.toString()]));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _linkPhoneCredential(PhoneAuthCredential credential) async {
    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser == null) {
      throw FirebaseAuthException(
        code: 'link-account-session-missing',
        message: 'Please sign in with your email and password again.',
      );
    }

    try {
      final linked = await currentUser.linkWithCredential(credential);
      final user = linked.user;
      if (user == null) throw FirebaseAuthException(code: 'phone-link-user-null');
      await _checkUserProfileAndNavigate(user);
    } on FirebaseAuthException catch (e) {
      if (e.code == 'provider-already-linked' &&
          currentUser.phoneNumber == _fullPhone.trim()) {
        await _checkUserProfileAndNavigate(currentUser);
        return;
      }
      if (e.code == 'credential-already-in-use') {
        await FirebaseAuth.instance.signOut();
      }
      rethrow;
    }
  }

  Future<void> _startPhoneLinking() async {
    final phoneNumber = _fullPhone.trim();
    if (!_isValidPhoneNumber(phoneNumber)) {
      _showMessage('enter_phone_number'.tr());
      return;
    }

    final emailController = TextEditingController();
    final passwordController = TextEditingController();
    final credentials = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('link_phone_title'.tr()),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: emailController,
            keyboardType: TextInputType.emailAddress,
            decoration: InputDecoration(labelText: 'email'.tr()),
          ),
          TextField(
            controller: passwordController,
            obscureText: true,
            decoration: InputDecoration(labelText: 'password'.tr()),
          ),
          const SizedBox(height: 8),
          Text('link_phone_description'.tr()),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text('cancel'.tr())),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, {
              'email': emailController.text.trim(),
              'password': passwordController.text,
            }),
            child: Text('continue'.tr()),
          ),
        ],
      ),
    );
    emailController.dispose();
    passwordController.dispose();
    if (credentials == null || !mounted) return;

    setState(() => _isLoading = true);
    try {
      final signedIn = await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: credentials['email']!,
        password: credentials['password']!,
      );
      final initialUser = signedIn.user;
      if (initialUser == null) throw FirebaseAuthException(code: 'email-user-null');
      await initialUser.reload();
      final user = FirebaseAuth.instance.currentUser ?? initialUser;
      if (!user.emailVerified) {
        try { await user.sendEmailVerification(); } catch (_) {}
        await FirebaseAuth.instance.signOut();
        throw FirebaseAuthException(
          code: 'email-not-verified',
          message: 'Verify your email using the link sent to your inbox, then try again.',
        );
      }

      final profile = await FirebaseFirestore.instance.collection('users').doc(user.uid).get();
      if (!profile.exists) {
        await FirebaseAuth.instance.signOut();
        throw FirebaseAuthException(
          code: 'profile-not-found',
          message: 'The existing MYA profile could not be found. Please contact support.',
        );
      }

      await FirebaseAuth.instance.verifyPhoneNumber(
        phoneNumber: phoneNumber,
        verificationCompleted: (credential) async {
          try {
            await _linkPhoneCredential(credential);
          } on FirebaseAuthException catch (e) {
            if (mounted) _showMessage(e.message ?? 'Phone linking failed.');
          }
        },
        verificationFailed: (e) {
          FirebaseAuth.instance.signOut();
          if (mounted) _showMessage(e.message ?? 'Phone verification failed.');
        },
        codeSent: (verificationId, resendToken) {
          if (!mounted) return;
          Navigator.push(context, MaterialPageRoute(builder: (_) => _PhoneLinkCodeScreen(
            verificationId: verificationId,
            phoneNumber: phoneNumber,
            onCredential: _linkPhoneCredential,
          )));
        },
        codeAutoRetrievalTimeout: (_) {},
      );
    } on FirebaseAuthException catch (e) {
      if (mounted) _showMessage(e.message ?? 'Phone linking failed.');
    } catch (_) {
      if (mounted) _showMessage('login_error'.tr());
    } finally {
      if (mounted) setState(() => _isLoading = false);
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
              if (!_isValidPhoneNumber(_fullPhone)) return 'enter_phone_number'.tr();
              return null;
            },
          ),
          const SizedBox(height: 16),
          Text(
            'sms_will_be_sent'.tr(),
            style: TextStyle(color: Theme.of(context).colorScheme.primary),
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
          Align(
            alignment: Alignment.center,
            child: TextButton(
              onPressed: _isLoading ? null : _startPhoneLinking,
              child: Text('link_phone_first_time'.tr()),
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
                          _fullPhone = '';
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
                          _fullPhone = '';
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
  final String verificationId, phoneNumber;
  final Future<void> Function(PhoneAuthCredential credential) onCredential;
  const _PhoneLoginCodeScreen({required this.verificationId, required this.phoneNumber,
    required this.onCredential});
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
      final credential = PhoneAuthProvider.credential(
        verificationId: widget.verificationId, smsCode: code,
      );
      await widget.onCredential(credential);
    } on FirebaseAuthException catch (e) {
      if (mounted) setState(() => _error = e.message ?? 'Invalid or expired SMS code.');
    } catch (_) {
      if (mounted) setState(() => _error = 'Unable to complete phone sign-in.');
    } finally { if (mounted) setState(() => _loading = false); }
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr('verify_phone_title', args: [widget.phoneNumber]))),
    body: Padding(padding: const EdgeInsets.all(20), child: Column(children: [
      Text(tr('sms_code_sent_to', args: [widget.phoneNumber])),
      TextField(controller: _codeController, keyboardType: TextInputType.number, maxLength: 6,
        decoration: InputDecoration(labelText: 'sms_verification_code'.tr(), errorText: _error)),
      const SizedBox(height: 16),
      SizedBox(width: double.infinity, child: ElevatedButton(onPressed: _loading ? null : _verify,
        child: _loading ? const CircularProgressIndicator() : Text('verify_and_sign_in'.tr()))),
    ])),
  );
}


class _PhoneLinkCodeScreen extends StatefulWidget {
  final String verificationId, phoneNumber;
  final Future<void> Function(PhoneAuthCredential credential) onCredential;
  const _PhoneLinkCodeScreen({required this.verificationId, required this.phoneNumber,
    required this.onCredential});
  @override
  State<_PhoneLinkCodeScreen> createState() => _PhoneLinkCodeScreenState();
}
class _PhoneLinkCodeScreenState extends State<_PhoneLinkCodeScreen> {
  final _codeController = TextEditingController();
  bool _loading = false;
  String? _error;
  @override
  void dispose() { _codeController.dispose(); super.dispose(); }
  Future<void> _verify() async {
    final code = _codeController.text.trim();
    if (code.length != 6 || _loading) {
      setState(() => _error = 'Enter the 6-digit SMS code.');
      return;
    }
    setState(() { _loading = true; _error = null; });
    try {
      final credential = PhoneAuthProvider.credential(
        verificationId: widget.verificationId, smsCode: code,
      );
      await widget.onCredential(credential);
    } on FirebaseAuthException catch (e) {
      if (mounted) setState(() => _error = e.message ?? 'Invalid or expired SMS code.');
    } catch (_) {
      if (mounted) setState(() => _error = 'Unable to link this phone number.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('link_phone_number'.tr())),
    body: Padding(padding: const EdgeInsets.all(20), child: Column(children: [
      Text(tr('sms_code_sent_to', args: [widget.phoneNumber])),
      TextField(controller: _codeController, keyboardType: TextInputType.number,
        maxLength: 6, decoration: InputDecoration(labelText: 'sms_verification_code'.tr(), errorText: _error)),
      const SizedBox(height: 16),
      SizedBox(width: double.infinity, child: ElevatedButton(
        onPressed: _loading ? null : _verify,
        child: _loading ? const CircularProgressIndicator() : Text('verify_link_phone'.tr()),
      )),
    ])),
  );
}
