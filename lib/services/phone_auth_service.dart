import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

/// Phone OTP is verified in an isolated Firebase Auth instance. The app's
/// signed-in account is never changed or linked to the phone credential.
class PhoneAuthService {
  PhoneAuthService._();

  static const String _secondaryAppName = 'mya-phone-verification';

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
    final result = await auth.signInWithCredential(credential);
    final token = await result.user?.getIdToken(true);
    if (token == null) throw FirebaseAuthException(code: 'phone-verification-token-missing');
    await FirebaseFunctions.instance.httpsCallable('registerVerifiedPhone').call(
      <String, dynamic>{'phoneNumber': phoneNumber, 'phoneAuthIdToken': token},
    );
    await auth.signOut();
  }

  static Future<UserCredential> loginWithCredential({
    required PhoneAuthCredential credential,
    required String phoneNumber,
  }) async {
    final auth = await _secondaryAuth();
    final result = await auth.signInWithCredential(credential);
    final token = await result.user?.getIdToken(true);
    if (token == null) throw FirebaseAuthException(code: 'phone-verification-token-missing');
    final response = await FirebaseFunctions.instance.httpsCallable('loginWithVerifiedPhone').call(
      <String, dynamic>{'phoneNumber': phoneNumber, 'phoneAuthIdToken': token},
    );
    final customToken = response.data is Map ? response.data['customToken'] as String? : null;
    if (customToken == null || customToken.isEmpty) {
      throw FirebaseAuthException(code: 'phone-login-token-missing');
    }
    await auth.signOut();
    return FirebaseAuth.instance.signInWithCustomToken(customToken);
  }

  static Future<void> registerVerifiedNumber({
    required String verificationId,
    required String smsCode,
    required String phoneNumber,
  }) async {
    final auth = await _secondaryAuth();
    final credential = PhoneAuthProvider.credential(
      verificationId: verificationId,
      smsCode: smsCode,
    );
    final result = await auth.signInWithCredential(credential);
    final token = await result.user?.getIdToken(true);
    if (token == null) {
      throw FirebaseAuthException(
        code: 'phone-verification-token-missing',
        message: 'Phone verification could not be completed.',
      );
    }
    await FirebaseFunctions.instance.httpsCallable('registerVerifiedPhone').call(
      <String, dynamic>{
        'phoneNumber': phoneNumber,
        'phoneAuthIdToken': token,
      },
    );
    await auth.signOut();
  }

  static Future<UserCredential> loginWithVerifiedNumber({
    required String verificationId,
    required String smsCode,
    required String phoneNumber,
  }) async {
    final auth = await _secondaryAuth();
    final credential = PhoneAuthProvider.credential(
      verificationId: verificationId,
      smsCode: smsCode,
    );
    final result = await auth.signInWithCredential(credential);
    final token = await result.user?.getIdToken(true);
    if (token == null) {
      throw FirebaseAuthException(
        code: 'phone-verification-token-missing',
        message: 'Phone verification could not be completed.',
      );
    }

    final response = await FirebaseFunctions.instance
        .httpsCallable('loginWithVerifiedPhone')
        .call(<String, dynamic>{
      'phoneNumber': phoneNumber,
      'phoneAuthIdToken': token,
    });
    final customToken = response.data is Map
        ? response.data['customToken'] as String?
        : null;
    if (customToken == null || customToken.isEmpty) {
      throw FirebaseAuthException(
        code: 'phone-login-token-missing',
        message: 'Phone sign-in could not be completed.',
      );
    }

    await auth.signOut();
    return FirebaseAuth.instance.signInWithCustomToken(customToken);
  }
}
