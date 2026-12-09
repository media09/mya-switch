import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:mya_switch/user_data/changepasswordpage.dart';
import 'package:mya_switch/user_data/updatepinpage.dart';
import 'package:mya_switch/user_data/transactionhistorypage.dart';
import 'package:mya_switch/widgets/home_controller.dart';
import 'package:mya_switch/kyc/home_screen.dart';
import 'package:mya_switch/user_data/kyc_documents_page.dart';
import 'package:mya_switch/phone_verification/phoneverificationpage.dart';
import 'package:mya_switch/screens/waitingPage_screen.dart';
import 'package:mya_switch/admin/admin_financial_operations_page.dart';
import 'package:mya_switch/theme.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final _auth = FirebaseAuth.instance;
  User? user;

  bool _loading = true;
  bool _isAdmin = false;

  String fullName = '—';
  String phone = '—';
  String email = '—';
  String kycStatus = 'not submitted';

  @override
  void initState() {
    super.initState();
    user = _auth.currentUser;

    if (user == null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => Navigator.of(context).pushReplacementNamed('/login'),
      );
    } else {
      _fetchUserProfile();
      _listenToKYCStatus();
      _checkAdminClaim();
    }
  }

  Future<void> _checkAdminClaim() async {
    try {
      final token = await user?.getIdTokenResult();
      if (!mounted) return;
      setState(() => _isAdmin = token?.claims?['admin'] == true);
    } catch (_) {
      if (mounted) setState(() => _isAdmin = false);
    }
  }

  Future<void> _fetchUserProfile() async {
    final uid = user?.uid;
    if (uid == null) return;

    try {
      final doc = await FirebaseFirestore.instance.collection('users').doc(uid).get();
      if (doc.exists) {
        final data = doc.data()!;
        setState(() {
          fullName = data['fullName'] ?? '—';
          phone = data['phone'] ?? '—';
          email = data['email'] ?? '—';
        });
      }
    } catch (e) {
      print('Error fetching user profile: $e');
    }
  }

  Future<void> _listenToKYCStatus() async {
    final uid = user?.uid;
    if (uid == null) return;

    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('kyc_submissions')
          .where('user_id', isEqualTo: uid)
          .orderBy('timestamp', descending: true)
          .limit(1)
          .get();

      if (snapshot.docs.isNotEmpty) {
        final data = snapshot.docs.first.data();
        setState(() {
          kycStatus = data['kycstatus']?.toString().toLowerCase() ?? 'pending';
          _loading = false;
        });
      } else {
        setState(() {
          kycStatus = 'not submitted';
          _loading = false;
        });
      }
    } catch (e) {
      print('Error fetching KYC status: $e');
      setState(() {
        kycStatus = 'unknown';
        _loading = false;
      });
    }
  }

  String _kycLabel() {
    switch (kycStatus) {
      case 'approved':
        return 'kyc_verified'.tr();
      case 'pending':
        return 'kyc_pending'.tr();
      case 'rejected':
        return 'kyc_rejected'.tr();
      default:
        return 'kyc_not_submitted'.tr();
    }
  }

  Future<void> _logout() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('confirm_logout'.tr()),
        content: Text('logout_prompt'.tr()),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text('cancel'.tr()),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.orange),
            child: Text('logout'.tr(), style: const TextStyle(color: Colors.black)),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await _auth.signOut();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('You have been logged out.'),
            backgroundColor: Colors.orange,
            duration: Duration(seconds: 2),
          ),
        );
        Future.delayed(const Duration(milliseconds: 500), () {
          if (mounted) {
            Navigator.of(context).pushNamedAndRemoveUntil('/login', (route) => false);
          }
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (user == null || _loading) {
      return Scaffold(
        body: Center(
          child: CircularProgressIndicator(
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.primary,
        iconTheme: const IconThemeData(color: Colors.black),
        title: Text('profile'.tr(), style: const TextStyle(color: Colors.black)),
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.home, color: Colors.black),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const HomeController(initialIndex: 2)),
              );
            },
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _header(),
            const SizedBox(height: 24),

            _section('security_settings'.tr()),
            _tile('change_password'.tr(), Icons.lock_outline, () {
              Navigator.push(context, MaterialPageRoute(builder: (_) => const ChangePasswordPage()));
            }),
            _tile('update_pin'.tr(), Icons.pin, () {
              Navigator.push(context, MaterialPageRoute(builder: (_) => const UpdatePinPage()));
            }),
            _tile('verify_phone'.tr(), Icons.phone, () {
              Navigator.push(context, MaterialPageRoute(builder: (_) => const PhoneVerificationPage()));
            }),

            const SizedBox(height: 20),
            _section('account_details'.tr()),
            _tile('${'kyc_status'.tr()}: ${_kycLabel()}', Icons.verified_user, () {
              Navigator.push(context, MaterialPageRoute(builder: (_) => const HomeScreen()));
            }),

            const SizedBox(height: 20),
            _section('appearance'.tr()),
            _switchTile(
              'dark_mode'.tr(),
              value: AppThemeController.instance.isDarkMode,
              onChanged: (enabled) {
                AppThemeController.instance.setThemeMode(
                  enabled ? ThemeMode.dark : ThemeMode.light,
                );
              },
            ),

            const SizedBox(height: 20),
            _section('my_activity'.tr()),
            _tile('transaction_history'.tr(), Icons.receipt_long, () {
              Navigator.push(context, MaterialPageRoute(builder: (_) => const TransactionHistoryPage()));
            }),
             _tile('pending_transaction'.tr(), Icons.receipt_long, () {
              Navigator.push(context, MaterialPageRoute(builder: (_) => const WaitingPage()));
            }),
            _tile('documents'.tr(), Icons.folder, () {
              Navigator.push(context, MaterialPageRoute(builder: (_) => const KycDocumentsPage()));
            }),

            const SizedBox(height: 20),
            _section('other'.tr()),
            if (_isAdmin)
              _tile('Financial operations (admin)', Icons.admin_panel_settings, () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const AdminFinancialOperationsPage()),
                );
              }),
            _tile('logout'.tr(), Icons.logout, _logout, Colors.red),
          ],
        ),
      ),
    );
  }

  Widget _header() => Center(
        child: Column(
          children: [
            const SizedBox(height: 12),
            Text(
              fullName,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: Theme.of(context).colorScheme.primaryContainer,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              phone,
              style: TextStyle(color: Theme.of(context).colorScheme.primaryFixedDim),
            ),
            const SizedBox(height: 2),
            Text(
              email,
              style: TextStyle(color: Theme.of(context).colorScheme.primaryFixedDim),
            ),
          ],
        ),
      );

  Widget _section(String title) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(
          title,
          style: TextStyle(
            color: Theme.of(context).colorScheme.primaryContainer,
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),
      );

  Widget _tile(
    String label,
    IconData icon, [
    VoidCallback? onTap,
    Color? color,
  ]) =>
      ListTile(
        onTap: onTap,
        leading: Icon(
          icon,
          color: color ?? Theme.of(context).colorScheme.primaryContainer,
        ),
        title: Text(
          label,
          style: TextStyle(
            color: color ?? Theme.of(context).colorScheme.primaryContainer,
            fontWeight: FontWeight.w500,
          ),
        ),
        trailing: Icon(
          Icons.chevron_right,
          color: Theme.of(context).colorScheme.onPrimaryFixedVariant,
        ),
      );

  Widget _switchTile(
    String label, {
    required bool value,
    required ValueChanged<bool> onChanged,
  }) =>
      SwitchListTile(
        value: value,
        onChanged: onChanged,
        activeColor: Theme.of(context).colorScheme.primary,
        title: Text(
          label,
          style: TextStyle(color: Theme.of(context).colorScheme.primaryContainer),
        ),
      );
}
