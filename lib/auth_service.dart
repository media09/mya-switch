import 'package:local_auth/local_auth.dart';

class AuthService {
  final LocalAuthentication _auth = LocalAuthentication();

  Future<bool> authenticate() async {
    final isAvailable = await _auth.canCheckBiometrics || await _auth.isDeviceSupported();

    if (!isAvailable) return false;

    return await _auth.authenticate(
      localizedReason: 'Please authenticate to continue',
      options: const AuthenticationOptions(
        biometricOnly: false, // Allows PIN/Pattern/Password fallback
        stickyAuth: true,
        useErrorDialogs: true,
      ),
    );
  }
}
