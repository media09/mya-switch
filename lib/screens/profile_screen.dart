import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:mya_switch/user_data/changepasswordpage.dart';
import 'package:mya_switch/user_data/updatepinpage.dart';
import 'package:mya_switch/user_data/transactionhistorypage.dart';
import 'package:mya_switch/kyc/home_screen.dart';
import 'package:mya_switch/user_data/kyc_documents_page.dart';
import 'package:mya_switch/phone_verification/phoneverificationpage.dart';
import 'package:mya_switch/screens/waitingPage_screen.dart';
import 'package:mya_switch/screens/setting_screen.dart';
import 'package:mya_switch/screens/profile_edit_page.dart';
import 'package:mya_switch/admin/admin_financial_operations_page.dart';
import 'package:mya_switch/theme.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});
  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final User? _user = FirebaseAuth.instance.currentUser;
  bool _loading = true, _profileLoading = true, _isAdmin = false;
  String fullName = '—', phone = '—', email = '—', kycStatus = 'not submitted';

  @override
  void initState() {
    super.initState();
    if (_user == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).pushReplacementNamed('/login');
      });
      return;
    }
    _fetchUserProfile();
    _loadKycStatus();
    _checkAdminClaim();
  }

  Future<void> _checkAdminClaim() async {
    try {
      final token = await _user!.getIdTokenResult();
      if (mounted) setState(() => _isAdmin = token.claims?['admin'] == true);
    } catch (_) {
      if (mounted) setState(() => _isAdmin = false);
    }
  }

  Future<void> _fetchUserProfile() async {
    try {
      final doc = await FirebaseFirestore.instance.collection('users').doc(_user!.uid).get();
      final data = doc.data() ?? <String, dynamic>{};
      if (!mounted) return;
      setState(() {
        fullName = (data['fullName'] ?? _user!.displayName ?? '—').toString();
        phone = (data['phone'] ?? _user!.phoneNumber ?? '—').toString();
        email = (data['email'] ?? _user!.email ?? '—').toString();
        _profileLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        fullName = _user!.displayName ?? '—';
        phone = _user!.phoneNumber ?? '—';
        email = _user!.email ?? '—';
        _profileLoading = false;
      });
    }
  }

  Future<void> _loadKycStatus() async {
    try {
      final snapshot = await FirebaseFirestore.instance.collection('kyc_submissions')
          .where('user_id', isEqualTo: _user!.uid)
          .orderBy('timestamp', descending: true).limit(1).get();
      final status = snapshot.docs.isEmpty ? 'not submitted'
          : (snapshot.docs.first.data()['kycstatus'] ?? 'unknown').toString().toLowerCase();
      if (mounted) setState(() { kycStatus = status; _loading = false; });
    } catch (_) {
      if (mounted) setState(() { kycStatus = 'unknown'; _loading = false; });
    }
  }

  String _kycLabel() {
    switch (kycStatus) {
      case 'approved': return 'kyc_verified'.tr();
      case 'pending': return 'kyc_pending'.tr();
      case 'rejected': return 'kyc_rejected'.tr();
      case 'unknown': return 'status_unavailable'.tr();
      default: return 'kyc_not_submitted'.tr();
    }
  }

  Color _kycColor() {
    switch (kycStatus) {
      case 'approved': return Colors.green;
      case 'pending': return Colors.orange;
      case 'rejected': return Colors.redAccent;
      default: return Colors.white54;
    }
  }

  Future<void> _open(Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    if (!mounted) return;
    await Future.wait([_fetchUserProfile(), _loadKycStatus()]);
  }

  Future<void> _logout() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('confirm_logout'.tr()),
        content: Text('logout_prompt'.tr()),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: Text('cancel'.tr())),
          ElevatedButton(onPressed: () => Navigator.pop(dialogContext, true),
            style: ElevatedButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.primary, foregroundColor: Theme.of(context).colorScheme.onPrimary),
            child: Text('logout'.tr())),
        ],
      ),
    );
    if (confirm != true) return;
    await FirebaseAuth.instance.signOut();
    if (mounted) Navigator.of(context).pushNamedAndRemoveUntil('/login', (_) => false);
  }

  @override
  Widget build(BuildContext context) {
    if (_user == null) return Scaffold(backgroundColor: Theme.of(context).scaffoldBackgroundColor, body: const Center(child: CircularProgressIndicator()));
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.primary, foregroundColor: Theme.of(context).colorScheme.onPrimary,
        title: Text('profile'.tr()),
        actions: [IconButton(tooltip: 'settings'.tr(), icon: const Icon(Icons.settings_outlined),
          onPressed: () => _open(const SettingPage()))],
      ),
      body: RefreshIndicator(
        color: Theme.of(context).colorScheme.primary,
        onRefresh: () async { await Future.wait([_fetchUserProfile(), _loadKycStatus()]); },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
          children: [
            _profileCard(),
            const SizedBox(height: 22),
            _section('account_details'.tr()),
            _tile('personal_information'.tr(), Icons.person_outline, () => _open(const ProfileEditPage())),
            _tile('kyc_status'.tr(), Icons.verified_user_outlined, () => _open(const HomeScreen()),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                if (_loading) const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.orange)),
                if (!_loading) Text(_kycLabel(), style: TextStyle(color: _kycColor(), fontSize: 12)),
                Icon(Icons.chevron_right, color: Theme.of(context).colorScheme.onSurfaceVariant),
              ])),
            _tile('my_kyc_documents'.tr(), Icons.folder_open, () => _open(const KycDocumentsPage())),
            const SizedBox(height: 18),
            _section('security_settings'.tr()),
            _tile('change_password'.tr(), Icons.lock_outline, () => _open(const ChangePasswordPage())),
            _tile('update_pin'.tr(), Icons.pin_outlined, () => _open(const UpdatePinPage())),
            _tile('verified_phone_numbers'.tr(), Icons.phone_android, () => _open(const PhoneVerificationPage())),
            const SizedBox(height: 18),
            _section('my_activity'.tr()),
            _tile('transaction_history'.tr(), Icons.receipt_long, () => _open(const TransactionHistoryPage())),
            _tile('pending_transactions'.tr(), Icons.hourglass_top, () => _open(const WaitingPage())),
            const SizedBox(height: 18),
            if (_isAdmin) ...[
              const SizedBox(height: 18), _section('admin_tools'.tr()),
              _tile('financial_operations'.tr(), Icons.admin_panel_settings_outlined, () => _open(const AdminFinancialOperationsPage())),
            ],
            const SizedBox(height: 22),
            OutlinedButton.icon(onPressed: _logout,
              icon: const Icon(Icons.logout, color: Colors.redAccent),
              label: Text('logout'.tr(), style: const TextStyle(color: Colors.redAccent)),
              style: OutlinedButton.styleFrom(side: const BorderSide(color: Colors.redAccent), padding: const EdgeInsets.symmetric(vertical: 14))),
            const SizedBox(height: 12),
            Center(child: Text('mya_switch_account_footer'.tr(), style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 11))),
          ],
        ),
      ),
    );
  }

  Widget _profileCard() {
    final trimmed = fullName.trim();
    final initial = trimmed.isEmpty || trimmed == '—' ? 'M' : trimmed[0].toUpperCase();
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface, borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.orange.withOpacity(.25))),
      child: Row(children: [
        CircleAvatar(radius: 31, backgroundColor: Colors.orange,
          child: Text(initial, style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontSize: 24))),
        const SizedBox(width: 14),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_profileLoading ? 'loading'.tr() : fullName,
            style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 5),
          Text(email, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant), maxLines: 1, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 3),
          Text(phone, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ])),
        IconButton(tooltip: 'edit'.tr(), onPressed: () => _open(const ProfileEditPage()),
          icon: const Icon(Icons.edit_outlined, color: Colors.orange)),
      ]),
    );
  }

  Widget _section(String title) => Padding(padding: const EdgeInsets.only(bottom: 8, left: 4),
    child: Text(title, style: const TextStyle(color: Colors.orange, fontWeight: FontWeight.bold, fontSize: 15)));

  Widget _tile(String title, IconData icon, VoidCallback onTap, {Widget? trailing}) => Card(
    color: Theme.of(context).colorScheme.surface, margin: const EdgeInsets.only(bottom: 7),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    child: ListTile(onTap: onTap, leading: Icon(icon, color: Colors.orange),
      title: Text(title, style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontWeight: FontWeight.w500)),
      trailing: trailing ?? Icon(Icons.chevron_right, color: Theme.of(context).colorScheme.onSurfaceVariant)),
  );
}
