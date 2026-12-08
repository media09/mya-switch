import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:local_auth/local_auth.dart';

import 'package:mya_switch/theme.dart';
import 'package:mya_switch/screens/welcome_screen.dart';
import 'package:mya_switch/widgets/home_controller.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await EasyLocalization.ensureInitialized();
  await Firebase.initializeApp();
  FirebaseFirestore.instance.settings = const Settings(
  persistenceEnabled: true,
  cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
);


  await FirebaseAppCheck.instance.activate(
    androidProvider: AndroidProvider.debug,
    appleProvider: AppleProvider.debug,
  );

  // ✅ Only call this on web
  if (kIsWeb) {
    await FirebaseAuth.instance.setPersistence(Persistence.LOCAL);
  }

  runApp(
    EasyLocalization(
      supportedLocales: const [Locale('en'), Locale('fr')],
      path: 'assets/translations',
      fallbackLocale: const Locale('en'),
      saveLocale: true,
      child: const MyApp(),
    ),
  );
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  final LocalAuthentication _auth = LocalAuthentication();
  bool _isAuthenticating = false;
  bool _hasAuthenticated = false;
  late Future<Widget> _initialPageFuture;
  StreamSubscription<User?>? _authSubscription;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      _authenticateUser();
    }
    _authSubscription = FirebaseAuth.instance.authStateChanges().listen((user) {
      if (user != null) _migrateLegacyWithdrawalPin();
    });

    _initialPageFuture = _checkForUpdate(); // Lazy evaluation
  }

  Future<void> _migrateLegacyWithdrawalPin() async {
    try {
      await FirebaseFunctions.instance.httpsCallable('migrateLegacyWithdrawalPin').call();
    } catch (_) {
      // The app remains usable; withdrawal/PIN screens display their own security readiness.
    }
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) async {
    final user = FirebaseAuth.instance.currentUser;

    if (state == AppLifecycleState.resumed &&
        !_isAuthenticating &&
        !_hasAuthenticated &&
        user != null) {
      await _authenticateUser();
    }

    if (state == AppLifecycleState.paused) {
      _hasAuthenticated = false;
    }
  }

  Future<void> _authenticateUser() async {
    _isAuthenticating = true;

    try {
      final bool canCheckBiometrics = await _auth.canCheckBiometrics;
      final bool isDeviceSupported = await _auth.isDeviceSupported();

      if (canCheckBiometrics || isDeviceSupported) {
        final bool didAuthenticate = await _auth.authenticate(
          localizedReason: tr('auth_prompt'),
          options: const AuthenticationOptions(
            biometricOnly: false,
            stickyAuth: false,
            useErrorDialogs: true,
          ),
        );

        if (didAuthenticate) {
          _hasAuthenticated = true;
        }
      }
    } catch (_) {}

    _isAuthenticating = false;
  }

  Future<Widget> _checkForUpdate() async {
    try {
      final configDoc = await FirebaseFirestore.instance
          .collection('app_config')
          .doc('force_update')
          .get();

      if (!configDoc.exists) return _buildMainWidget();

      final data = configDoc.data()!;
      final String latestVersion = data['latest_version'];
      final bool forceUpdate = data['force_update'] ?? false;
      final String updateUrl = data['update_url'];

      final currentVersion = (await PackageInfo.fromPlatform()).version;

      final Uri? uri = Uri.tryParse(updateUrl);
      final bool isValidUrl = uri != null &&
          (uri.scheme == 'http' || uri.scheme == 'https') &&
          uri.host.isNotEmpty;

      if (forceUpdate &&
          currentVersion != latestVersion &&
          isValidUrl) {
        return ForceUpdateScreen(updateUrl: updateUrl);
      }

      return _buildMainWidget();
    } catch (e) {
      return _buildMainWidget(); // return MaterialApp

    }
  }

  Widget _buildMainWidget() {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        final user = snapshot.data;
        final requiresVerifiedEmail = user?.providerData.any(
              (provider) => provider.providerId == 'password',
            ) ??
            false;
        final isLoggedIn = user != null &&
            (!requiresVerifiedEmail || user.emailVerified);

        // Password accounts must verify their email before entering the app.
        // Google-only and phone-only Firebase accounts do not require an email.
        return isLoggedIn ? const HomeController() : const WelcomePage();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MYA SWITCH',
      debugShowCheckedModeBanner: false,
      theme: appTheme,
      localizationsDelegates: context.localizationDelegates,
      supportedLocales: context.supportedLocales,
      locale: context.locale,
      home: FutureBuilder<Widget>(
        future: _initialPageFuture,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            );
          }
          return snapshot.data!;
        },
      ),
    );
  }
}

class ForceUpdateScreen extends StatelessWidget {
  final String updateUrl;

  const ForceUpdateScreen({super.key, required this.updateUrl});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black87,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.system_update,
                  size: 100, color: Colors.orangeAccent),
              const SizedBox(height: 24),
              Text(
                tr('update_required'),
                style: const TextStyle(color: Colors.white, fontSize: 18),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              ElevatedButton.icon(
                icon: const Icon(Icons.open_in_new),
                label: Text(tr('update_now')),
                onPressed: () async {
                  final uri = Uri.parse(updateUrl);
                  if (await canLaunchUrl(uri)) {
                    await launchUrl(uri, mode: LaunchMode.externalApplication);
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
