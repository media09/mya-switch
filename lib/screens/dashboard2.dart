import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:easy_localization/easy_localization.dart';

 
class DashboardPage extends StatefulWidget {
  final Function(int) onTabChange;

  const DashboardPage({Key? key, required this.onTabChange}) : super(key: key);

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  String userName = '';
  String bankAmount = '0 XAF';
  String unitAmount = '0 XAF';
  String omAmount = '0 XAF';
  String momoAmount = '0 XAF';

  @override
  void initState() {
    super.initState();
    _checkAuthAndFetchData();
  }

  Future<void> _checkAuthAndFetchData() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      Navigator.of(context).pushReplacementNamed('/login');
      return;
    }

    final userDoc = await FirebaseFirestore.instance.collection('users').doc(user.uid).get();
    if (userDoc.exists) {
      setState(() {
        userName = userDoc['fullName'] ?? 'User';
      });
    }

    await _fetchLastAmounts(user.uid);
  }

Future<void> _fetchLastAmounts(String uid) async {
  final bank = await FirebaseFirestore.instance
      .collection('bank_transfers')
      .where('user_id', isEqualTo: uid)
      .orderBy('timestamp', descending: true)
      .limit(1)
      .get();

  print('Bank docs: ${bank.docs.length}');
  if (bank.docs.isNotEmpty) print('Bank amount: ${bank.docs.first['amount']}');

  final fundTransactions = await FirebaseFirestore.instance
      .collection('fund_transactions')
      .where('user_id', isEqualTo: uid)
      .orderBy('timestamp', descending: true)
      .limit(1)
      .get();

  print('Fund docs: ${fundTransactions.docs.length}');
  if (fundTransactions.docs.isNotEmpty)
    print('Fund amount: ${fundTransactions.docs.first['amount']}');

  final om = await FirebaseFirestore.instance
      .collection('om')
      .where('user_id', isEqualTo: uid)
      .orderBy('timestamp', descending: true)
      .limit(1)
      .get();

  print('OM docs: ${om.docs.length}');
  if (om.docs.isNotEmpty) print('OM amount: ${om.docs.first['amount']}');

  final momo = await FirebaseFirestore.instance
      .collection('momo')
      .where('user_id', isEqualTo: uid)
      .orderBy('timestamp', descending: true)
      .limit(1)
      .get();

  print('Momo docs: ${momo.docs.length}');
  if (momo.docs.isNotEmpty) print('Momo amount: ${momo.docs.first['amount']}');

  setState(() {
    bankAmount = _formatAmount(bank);
    unitAmount = _formatAmount(fundTransactions);
    omAmount = _formatAmount(om);
    momoAmount = _formatAmount(momo);
  });
}



  String _formatAmount(QuerySnapshot snapshot) {
    if (snapshot.docs.isNotEmpty) {
      final data = snapshot.docs.first.data() as Map<String, dynamic>;
      final amount = (data['amount'] as num?) ?? 0;
      return '${amount.toStringAsFixed(0)} XAF';
    }
    return '0 XAF';
  }

  void _showServiceUnavailableDialog() {
  showDialog(
    context: context,
    builder: (context) => AlertDialog(
      title: Text("service_unavailable".tr()),
      content: Text("service_unavailable_msg".tr()),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text("ok".tr()),
        ),
      ],
    ),
  );
}


  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.primary,
        elevation: 0,
        automaticallyImplyLeading: false,
        title: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Image.asset('assets/images/mya.png', width: 50, height: 50),
            Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Text("dashboard_yello".tr(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 20, color: Colors.black)),

                const SizedBox(height: 2),
                Text(userName,
                    style: const TextStyle(fontSize: 16, color: Colors.black)),
              ],
            ),
            const Icon(Icons.notifications_none,
                color: Colors.black, size: 28),
          ],
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildActionButton(
  "om_to_camtel".tr(),
  filled: true,
  onTap: () {
    _showServiceUnavailableDialog();
  },
),
const SizedBox(height: 12),
_buildActionButton(
  "momo_to_camtel".tr(),
  filled: true,
  onTap: () {
    _showServiceUnavailableDialog();
  },
),

                  const SizedBox(height: 12),
                  _buildActionButton(
                    "momo_to_om".tr()
,
                    filled: true,
                    onTap: () {
                      widget.onTabChange(1);
                    },
                  ),
                  const SizedBox(height: 12),
                  _buildActionButton(
                    "mtn_unit_to_orange_unit".tr()
,
                    filled: true,
                    onTap: () {
                      widget.onTabChange(7);
                    },
                  ),
                ],
              ),
            ),

            Container(
              alignment: Alignment.centerLeft,
              margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
              child: Text(
  'last_transactions'.tr(),
  style: const TextStyle(
    fontSize: 22,
    fontWeight: FontWeight.bold,
    color: Colors.white,
  ),
)
,
            ),

            Expanded(
              child: GridView.count(
                crossAxisCount: 2,
                childAspectRatio: 1.2,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                crossAxisSpacing: 16,
                mainAxisSpacing: 16,
                children: [
                 _buildBalanceCard(Icons.wallet, 'BANK'.tr(), bankAmount, '0'),
_buildBalanceCard(Icons.attach_money, 'Fund'.tr(), unitAmount, '0'),
_buildBalanceCard(Icons.account_balance_wallet_outlined, 'OM'.tr(), omAmount, '0'),
_buildBalanceCard(Icons.account_balance_wallet_outlined, 'MOMO'.tr(), momoAmount, '0'),

                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActionButton(String label, {bool filled = false, VoidCallback? onTap}) {
    return ElevatedButton(
      onPressed: onTap,
      style: ElevatedButton.styleFrom(
        backgroundColor: filled ? const Color.fromARGB(255, 0, 0, 0) : Colors.white,
        side: const BorderSide(color: Color(0xFF1EBBFF), width: 1.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        padding: const EdgeInsets.symmetric(vertical: 14),
        elevation: 0,
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.bold,
          color: filled ? Colors.white : Colors.black,
        ),
      ),
    );
  }

  Widget _buildBalanceCard(IconData icon, String title, String value, String bonus) {
    return Container(
      decoration: BoxDecoration(
        color: const Color.fromARGB(255, 13, 13, 13),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Stack(
        children: [
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              height: 10,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primary,
                borderRadius: const BorderRadius.only(
                  bottomLeft: Radius.circular(16),
                  bottomRight: Radius.circular(16),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                Row(
                  children: [
                    Icon(icon, color: Colors.white, size: 20),
                    const SizedBox(width: 8),
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                Text(
  '${'bonus'.tr()}: $bonus',
  style: const TextStyle(
    fontSize: 12,
    color: Colors.white,
  ),
)
,
              ],
            ),
          ),
        ],
      ),
    );
  }
}
