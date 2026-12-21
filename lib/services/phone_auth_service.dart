import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

/// Phone OTP is verified in an isolated Firebase Auth instance. The app's
/// signed-in account is never changed or linked to the phone credential.
class PhoneAuthService {
  PhoneAuthService._();

  static const String _secondaryAppName = 'mya-phone-verification';
  static Future<void>? _secondaryAppCheckActivation;

  static Future<FirebaseAuth> _secondaryAuth() async {
    FirebaseApp app;
    try {
      app = Firebase.app(_secondaryAppName);
    } catch (_) {
      app = await Firebase.initializeApp(
        name: _secondaryAppName,
        options: Firebase.app().options,
      );
    }
    // App Check is configured per FirebaseApp. Activating it only for the
    // default app does not install a provider on this isolated phone-auth app.
    _secondaryAppCheckActivation ??= FirebaseAppCheck.instanceFor(app: app).activate(
      androidProvider: kReleaseMode
          ? AndroidProvider.playIntegrity
          : AndroidProvider.debug,
      appleProvider: kReleaseMode
          ? AppleProvider.appAttest
          : AppleProvider.debug,
    );
    try {
      await _secondaryAppCheckActivation;
    } catch (_) {
      _secondaryAppCheckActivation = null;
      rethrow;
    }

    return FirebaseAuth.instanceFor(app: app);
  }

  static Future<bool> isRegistered(String phoneNumber) async {
    final result = await FirebaseFunctions.instance
        .httpsCallable('lookupVerifiedPhone')
        .call(<String, dynamic>{'phoneNumber': phoneNumber});
    return result.data is Map && result.data['registered'] == true;
  }

  static Future<void> startVerification({
    required String phoneNumber,
    required void Function(String verificationId) onCodeSent,
    required void Function(FirebaseAuthException error) onFailed,
    void Function(PhoneAuthCredential credential)? onAutoVerified,
  }) async {
    final auth = await _secondaryAuth();
    await auth.verifyPhoneNumber(
      phoneNumber: phoneNumber,
      verificationCompleted: (credential) {
        onAutoVerified?.call(credential);
      },
      verificationFailed: onFailed,
      codeSent: (verificationId, _) => onCodeSent(verificationId),
      codeAutoRetrievalTimeout: (_) {},
      timeout: const Duration(seconds: 60),
    );
  }


  static Future<void> registerCredential({
    required PhoneAuthCredential credential,
    required String phoneNumber,
  }) async {
    final auth = await _secondaryAuth();
    try {
      final result = await auth.signInWithCredential(credential);
      final token = await result.user?.getIdToken(true);
      if (token == null) {
        throw FirebaseAuthException(code: 'phone-verification-token-missing');
      }
      try {
        await FirebaseFunctions.instance.httpsCallable('registerVerifiedPhone').call(
          <String, dynamic>{'phoneNumber': phoneNumber, 'phoneAuthIdToken': token},
        );
      } on FirebaseFunctionsException {
        // A response can be lost after the server commits the claim. Confirm
        // ownership before showing an error or asking the user to repeat SMS.
        final status = await FirebaseFunctions.instance
            .httpsCallable('getVerifiedPhoneStatus')
            .call();
        final data = status.data;
        final phones = data is Map ? data['verifiedPhones'] : null;
        if (phones is! List || !phones.map((value) => value.toString()).contains(phoneNumber)) {
          rethrow;
        }
      }
    } finally {
      // Keep the app's main Firebase Auth session untouched and do not leave
      // the isolated phone-auth session active after success or failure.
      await auth.signOut().catchError((_) {});
    }
  }

  static Future<UserCredential> loginWithCredential({
    required PhoneAuthCredential credential,
    required String phoneNumber,
  }) async {
    final auth = await _secondaryAuth();
    try {
      final result = await auth.signInWithCredential(credential);
      final token = await result.user?.getIdToken(true);
      if (token == null) {
        throw FirebaseAuthException(code: 'phone-verification-token-missing');
      }
      final response = await FirebaseFunctions.instance.httpsCallable('loginWithVerifiedPhone').call(
        <String, dynamic>{'phoneNumber': phoneNumber, 'phoneAuthIdToken': token},
      );
      final customToken = response.data is Map ? response.data['customToken'] as String? : null;
      if (customToken == null || customToken.isEmpty) {
        throw FirebaseAuthException(code: 'phone-login-token-missing');
      }
      return await FirebaseAuth.instance.signInWithCustomToken(customToken);
    } finally {
      await auth.signOut().catchError((_) {});
    }
  }

  static Future<void> registerVerifiedNumber({
    required String verificationId,
    required String smsCode,
    required String phoneNumber,
  }) async {
    final credential = PhoneAuthProvider.credential(
      verificationId: verificationId,
      smsCode: smsCode,
    );
    await registerCredential(credential: credential, phoneNumber: phoneNumber);
  }

  static Future<UserCredential> loginWithVerifiedNumber({
    required String verificationId,
    required String smsCode,
    required String phoneNumber,
  }) async {
    final credential = PhoneAuthProvider.credential(
      verificationId: verificationId,
      smsCode: smsCode,
    );
    return loginWithCredential(credential: credential, phoneNumber: phoneNumber);
  }
}
