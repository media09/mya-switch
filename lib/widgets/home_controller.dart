import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mya_switch/widgets/floating_whatsapp_button.dart';
import 'package:mya_switch/screens/dashboard.dart';
import 'package:mya_switch/screens/main_board_screen.dart';
import 'package:mya_switch/screens/bank_transfer_screen.dart';
import 'package:mya_switch/screens/airtime_purchase_page.dart';
import 'package:mya_switch/screens/profile_screen.dart';
import 'package:mya_switch/widgets/bottom_nav.dart';
import 'package:mya_switch/theme.dart';

class HomeController extends StatefulWidget {
  final int initialIndex;

  const HomeController({super.key, this.initialIndex = 0});

  @override
  State<HomeController> createState() => _HomeControllerState();
}

class _HomeControllerState extends State<HomeController>
    with WidgetsBindingObserver {
  late int _currentIndex;
  SharedPreferences? _prefs;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _currentIndex = widget.initialIndex.clamp(0, 4).toInt();
    _initPrefs();
  }

  Future<void> _initPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      _prefs = prefs;

      // First launch: no saved tab exists, so Home (index 0) stays active.
      // Later launches: restore the tab that was last selected by the user.
      final savedIndex = prefs.getInt('last_tab_index');
      if (savedIndex == null) {
        await prefs.setInt('last_tab_index', _currentIndex);
      } else if (savedIndex >= 0 && savedIndex <= 4 &&
          savedIndex != _currentIndex) {
        setState(() => _currentIndex = savedIndex);
      }
    } catch (_) {
      // Navigation remains usable when local preference storage is unavailable.
    }
  }

  void updateTab(int index) {
    if (index < 0 || index > 4 || index == _currentIndex) return;
    setState(() => _currentIndex = index);
    _prefs?.setInt('last_tab_index', index);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _prefs?.setInt('last_tab_index', _currentIndex);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  bool _isKeyboardOpen(BuildContext context) =>
      MediaQuery.of(context).viewInsets.bottom > 100;

  Widget _pageForIndex() {
    return switch (_currentIndex) {
      0 => DashboardPage(onTabChange: updateTab),
      1 => const AirtimePurchasePage(),
      2 => const MainBoardScreen(),
      3 => const BankTransferPage(),
      4 => const ProfilePage(),
      _ => DashboardPage(onTabChange: updateTab),
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final keyboardOpen = _isKeyboardOpen(context);

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: Stack(
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, .012),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            ),
            child: KeyedSubtree(
              key: ValueKey<int>(_currentIndex),
              child: _pageForIndex(),
            ),
          ),
          const FloatingWhatsappButton(),
        ],
      ),
      bottomNavigationBar: BottomNavBar(
        currentIndex: _currentIndex,
        onTap: updateTab,
      ),
      floatingActionButton: keyboardOpen
          ? null
          : SizedBox(
              width: 62,
              height: 62,
              child: FloatingActionButton(
                heroTag: 'mya_wallet_navigation_fab',
                elevation: 5,
                backgroundColor: MyaColors.brand,
                foregroundColor: const Color(0xFF1B1B1B),
                shape: const CircleBorder(),
                tooltip: 'wallet'.tr(),
                onPressed: () => updateTab(2),
                child: const Icon(Icons.account_balance_wallet_rounded, size: 27),
              ),
            ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
    );
  }
}
