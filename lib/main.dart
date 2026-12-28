import 'package:flutter/foundation.dart' show kIsWeb, kReleaseMode;
import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:local_auth/local_auth.dart';

import 'package:mya_switch/theme.dart';
import 'package:mya_switch/screens/welcome_screen.dart';
import 'package:mya_switch/widgets/home_controller.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await EasyLocalization.ensureInitialized();
  await AppThemeController.instance.load();
  await Firebase.initializeApp();
  FirebaseFirestore.instance.settings = const Settings(
  persistenceEnabled: true,
  cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
);


  await FirebaseAppCheck.instance.activate(
    androidProvider: kReleaseMode
        ? AndroidProvider.playIntegrity
        : AndroidProvider.debug,
    appleProvider: kReleaseMode
        ? AppleProvider.appAttest
        : AppleProvider.debug,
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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      _authenticateUser();
    }
    _initialPageFuture = _checkForUpdate(); // Lazy evaluation
  }

  @override
  void dispose() {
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
    return AnimatedBuilder(
      animation: AppThemeController.instance,
      builder: (context, _) => MaterialApp(
        title: 'MYA SWITCH',
        debugShowCheckedModeBanner: false,
        theme: appTheme,
        darkTheme: appDarkTheme,
        themeMode: AppThemeController.instance.themeMode,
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
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.system_update,
                  size: 100, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 24),
              Text(
                tr('update_required'),
                style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontSize: 18),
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
