import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mya_switch/widgets/floating_whatsapp_button.dart';
import 'package:mya_switch/screens/dashboard.dart';
import 'package:mya_switch/screens/local_transfer_screen.dart';
import 'package:mya_switch/screens/main_board_screen.dart';
import 'package:mya_switch/verto_transfer/SendMoneyHomePage.dart';
import 'package:mya_switch/screens/profile_screen.dart';
import 'package:mya_switch/widgets/bottom_nav.dart';
import 'package:mya_switch/screens/bank_transfer_screen.dart';
// ignore: unused_import
import 'package:mya_switch/screens/local_transfer_screen1.dart';
// ignore: unused_import
import 'package:mya_switch/screens/local_transfer_screen2.dart';
// ignore: unused_import
import 'package:mya_switch/screens/local_transfer_screen3.dart';

class HomeController extends StatefulWidget {
  final int initialIndex;

  const HomeController({Key? key, this.initialIndex = 0}) : super(key: key);

  @override
  State<HomeController> createState() => _HomeControllerState();
}

class _HomeControllerState extends State<HomeController>
    with WidgetsBindingObserver {
  late int _currentIndex;
  late SharedPreferences _prefs;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _currentIndex = widget.initialIndex;
    _initPrefs();
  }

  Future<void> _initPrefs() async {
    _prefs = await SharedPreferences.getInstance();
    final saved = _prefs.getInt('last_tab_index');
    if (saved != null && mounted) {
      setState(() => _currentIndex = saved);
    }
  }

  void updateTab(int index) {
    _prefs.setInt('last_tab_index', index);
    setState(() => _currentIndex = index);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _prefs.setInt('last_tab_index', _currentIndex);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  bool _isKeyboardOpen(BuildContext context) {
    return MediaQuery.of(context).viewInsets.bottom > 100;
  }

  @override
  Widget build(BuildContext context) {
    final Widget currentPage = switch (_currentIndex) {
      0 => DashboardPage(onTabChange: updateTab),
      1 => const SendMoneyHomePage(),
      2 => const MainBoardScreen(),
      3 => const MainBoardScreen(),
      4 => const ProfilePage(),
    //  5 => const LocalTransferScreen1(),
    //  6 => const LocalTransferScreen2(),
    //  7 => const LocalTransferScreen3(),
      _ => DashboardPage(onTabChange: updateTab),
    };

    final bool keyboardOpen = _isKeyboardOpen(context);

   return Scaffold(
  body: Stack(
    children: [
      currentPage,
      const FloatingWhatsappButton(), // ✅ Independent WhatsApp FAB
    ],
  ),
  bottomNavigationBar: BottomNavBar(
    currentIndex: _currentIndex,
    onTap: updateTab,
  ),
  floatingActionButton: keyboardOpen
      ? null
      : SizedBox(
          width: 70,
          height: 70,
          child: FloatingActionButton(
            backgroundColor: _currentIndex == 2
                ? BottomNavBar.mtnYellow
                : Colors.white,
            shape: const CircleBorder(),
            onPressed: () => updateTab(2),
            child: const Icon(Icons.account_balance, color: Colors.black),
          ),
        ),
  floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
);

  }
}
