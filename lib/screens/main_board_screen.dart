import 'dart:convert';
import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';
import 'package:easy_localization/easy_localization.dart';
import 'login.dart';
import 'mtn_to_prepaid.dart';
import 'westernunionsendpage.dart';
import 'westernunionreceivepage.dart';
import 'withdrawpage.dart';
import 'withdrawalhistorypage.dart';
import 'package:mya_switch/wu_trans/my_transactions_page.dart';
import 'package:mya_switch/prepaid_trans/my_transactions_page.dart';
// ignore: unused_import
import 'package:mya_switch/verto_transfer/SendMoneyHomePage.dart';


class MainBoardScreen extends StatefulWidget {
  const MainBoardScreen({super.key});

  @override
  State<MainBoardScreen> createState() => _MainBoardScreenState();
}

class _MainBoardScreenState extends State<MainBoardScreen> {
  double accountBalance = 0;

    String? carrier;
  String? carrierLogo;


  /* ───────────────────────────  _listenToWesternUnionApprovals LIFECYCLE Something went wrong ────────────────────────── */

@override
void initState() {
  super.initState();
  _secureAccessCheck();
  _fetchAccountBalance();
_listenToWithdrawalChanges();
_listenToWesternUnionChanges();

}

  /* ───────────────────── AUTH / BALANCE HELPERS  ─────────────────── */

Future<void> _secureAccessCheck() async {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) {
    _redirectToLogin('you_need_to_log_in'.tr());
    return;
  }

  final userDoc =
      await FirebaseFirestore.instance.collection('users').doc(user.uid).get();
  if (!userDoc.exists) {
    await FirebaseAuth.instance.signOut();
    _redirectToLogin('access_denied_sign_in_again'.tr());
  }
}


  void _redirectToLogin(String message) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const LoginPage()),
      );
    });
  }

  Future<void> _fetchAccountBalance() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      final doc =
          await FirebaseFirestore.instance.collection('users').doc(user.uid).get();
      final data = doc.data();
      if (data != null && data.containsKey('account_balance')) {
        setState(() {
          accountBalance = (data['account_balance'] as num).toDouble();
        });
      }
    }
  }

  Future<double> _getMoMoFeePercentage() async {
  final doc = await FirebaseFirestore.instance
      .collection('fees')
      .doc('FiUJtTbIkhH9GFbMdssD') // Your actual document ID
      .get();

  if (doc.exists && doc.data()!.containsKey('wallet')) {
    final feeString = doc['wallet'];
    final feeDouble = double.tryParse(feeString.toString());
    if (feeDouble != null) {
      return feeDouble / 100.0; // Convert percentage to decimal
    }
  }
  return 0.02; // Fallback to 5% if not found
}


void _listenToWithdrawalChanges() {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) return;

  FirebaseFirestore.instance
      .collection('withdrawals')
      .where('user_id', isEqualTo: user.uid)
      .where('status', isEqualTo: 'rejected')
      .where('refunded', isEqualTo: false)
      .snapshots()
      .listen((snapshot) async {
    for (final doc in snapshot.docs) {
      final withdrawalRef = doc.reference;
      final userRef = FirebaseFirestore.instance.collection('users').doc(user.uid);

      try {
        await FirebaseFirestore.instance.runTransaction((tx) async {
          final withdrawalSnap = await tx.get(withdrawalRef);
          final userSnap = await tx.get(userRef);

          final withdrawalData = withdrawalSnap.data();
          final userData = userSnap.data();

          if (withdrawalData == null || userData == null) return;

          // Check inside transaction to avoid double-refund due to race conditions
          final alreadyRefunded = withdrawalData['refunded'] as bool? ?? false;
          final status = withdrawalData['status'] as String? ?? '';

          if (alreadyRefunded || status.toLowerCase() != 'rejected') return;

          final totalRefundAmount = (withdrawalData['total'] as num?)?.toDouble() ??
              (((withdrawalData['base_amount'] ?? 0) as num).toDouble() +
                  ((withdrawalData['fee'] ?? 0) as num).toDouble());

          final currentBalance = (userData['account_balance'] ?? 0).toDouble();
          final newBalance = currentBalance + totalRefundAmount;

          tx.update(userRef, {'account_balance': newBalance});
          tx.update(withdrawalRef, {
            'refunded': true,
            'refunded_at': FieldValue.serverTimestamp(),
          });
        });

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Withdrawal of ${doc['total'] ?? doc['base_amount']} XAF was rejected. Funds refunded.',
                style: const TextStyle(color: Colors.white),
              ),
              backgroundColor: Colors.red,
            ),
          );
        }

        await _fetchAccountBalance();
      } catch (e) {
        print('Refund transaction failed: $e');
      }
    }
  });
}




void _listenToWesternUnionChanges() {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) return;

  FirebaseFirestore.instance
      .collection('west_union')
      .where('user_id', isEqualTo: user.uid)
      .where('status', whereIn: ['APPROVED', 'approved'])
      .where('destination', isEqualTo: 'fund')
      .where('credited', isEqualTo: false)
      .snapshots()
      .listen((snapshot) async {
    for (final doc in snapshot.docs) {
      try {
        final docRef = doc.reference;
        final userRef = FirebaseFirestore.instance.collection('users').doc(user.uid);

        await FirebaseFirestore.instance.runTransaction((tx) async {
          final withdrawalSnap = await tx.get(docRef);
          final userSnap = await tx.get(userRef);

          // Safety check in case doc got updated or deleted
          if (!withdrawalSnap.exists) return;

          final withdrawalData = withdrawalSnap.data()!;
          final alreadyCredited = (withdrawalData['credited'] ?? false) as bool;
          if (alreadyCredited) {
            // Already credited, skip
            return;
          }

          final amount = (withdrawalData['amount'] as num).toDouble();

          final currentBalance = (userSnap.data()?['account_balance'] ?? 0).toDouble();

          // Update user balance
          tx.update(userRef, {'account_balance': currentBalance + amount});

          // Mark WU transaction as credited
          tx.update(docRef, {
            'credited': true,
            'credited_at': FieldValue.serverTimestamp(),
          });
        });

        // Notify user only if transaction succeeded
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
  content: Text('western_union_funds_credited'.tr()),
            backgroundColor: Colors.green,
          ),
        );

        // Refresh balance display Access token not received
        await _fetchAccountBalance();
      } catch (e, stack) {
        // Log or handle errors gracefully, avoid app crash
        debugPrint('Error processing Western Union credit: $e\n$stack');
      }
    }
  });
}



  /* ───────────────────────────final fee  FUND MODAL  ───────────────────────── */
void _detectCarrier(String number) {
  var cleaned = number.replaceAll(RegExp(r'\D'), '');

  if (cleaned.startsWith('237')) {
    cleaned = cleaned.substring(3);
  }

  if (cleaned.length == 9 && cleaned.startsWith('6')) {
    final mtnPrefixes = [
      '670', '671', '672', '673', '674', '675', '676', '677', '678', '679',
      '650', '651', '652', '653', '654', '680', '681', '682', '683', '684'
    ];
    final orangePrefixes = [
      '690', '691', '692', '693', '694', '695', '696', '697', '698', '699',
      '655', '656', '657', '658', '659', '685', '686', '687', '688', '689'
    ];

    bool isMtn = mtnPrefixes.any((prefix) => cleaned.startsWith(prefix));
    bool isOrange = orangePrefixes.any((prefix) => cleaned.startsWith(prefix));

    if (isMtn) {
      carrier = 'MTN';
      carrierLogo = 'assets/mtn_logo.png';
    } else if (isOrange) {
      carrier = 'ORANGE';
      carrierLogo = 'assets/orange_logo.png';
    } else {
      carrier = null;
      carrierLogo = null;
    }
  } else {
    carrier = null;
    carrierLogo = null;
  }
}



  Future<void> _showFundModal(BuildContext context) async {
  final numberController = TextEditingController();
  final amountController = TextEditingController();

  double fee = 0;
  double total = 0;

  final user = FirebaseAuth.instance.currentUser;
  if (user == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text("user_not_logged_in".tr())),
    );
    return;
  }

  final feePercentage = await _getMoMoFeePercentage();

  await showDialog(
    context: context,
    barrierDismissible: true,
    builder: (context) {
      return StatefulBuilder(
        builder: (context, setModalState) {
          void _updateFee() {
            final parsed = double.tryParse(amountController.text) ?? 0;
            final f = parsed * feePercentage;
            final t = parsed + f;
            setModalState(() {
              fee = f;
              total = t;
            });
          }

          return Dialog(
            backgroundColor: Colors.black,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(25)),
            child: SingleChildScrollView(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).viewInsets.bottom,
              ),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        const Spacer(),
                        IconButton(
                          icon: const Icon(Icons.close, color: Colors.white),
                          onPressed: () => Navigator.pop(context),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      "add_funds_to_account".tr(),
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 20),
                    TextField(
                      controller: numberController,
                      keyboardType: TextInputType.phone,
                      style: const TextStyle(color: Colors.white),
                      decoration: InputDecoration(
                        hintText: "enter_mtn_number".tr(),
                        hintStyle: const TextStyle(color: Colors.white70),
                        filled: true,
                        fillColor: Colors.grey,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: amountController,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => _updateFee(),
                      style: const TextStyle(color: Colors.white),
                      decoration: InputDecoration(
                        hintText: "enter_amount".tr(),
                        hintStyle: const TextStyle(color: Colors.white70),
                        filled: true,
                        fillColor: Colors.grey,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),

                    // 👇 Display Fee and Total dynamically
                    const SizedBox(height: 8),
                    if (amountController.text.isNotEmpty)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            "${'fee'.tr()}: ${fee.toStringAsFixed(0)} XAF",
                            style: const TextStyle(color: Colors.orangeAccent, fontSize: 14),
                          ),
                          Text(
                            "${'total'.tr()}: ${total.toStringAsFixed(0)} XAF",
                            style: const TextStyle(color: Colors.white70, fontSize: 13),
                          ),
                        ],
                      ),

                    const SizedBox(height: 15),
                    TextField(
                      enabled: false,
                      style: const TextStyle(color: Colors.white),
                      decoration: InputDecoration(
                        hintText: "account".tr(),
                        hintStyle: const TextStyle(color: Colors.white),
                        filled: true,
                        fillColor: Colors.grey,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.orange,
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 40,
                          vertical: 14,
                        ),
                      ),
                      onPressed: () {
                        final phone = numberController.text.trim();
                        final amountText = amountController.text.trim();
                        final parsedAmount = double.tryParse(amountText);

                        if (phone.isEmpty || parsedAmount == null || parsedAmount <= 0) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text("please_fill_all_fields".tr())),
                          );
                          return;
                        }

                        _detectCarrier(phone);

                        if (carrier != 'MTN') {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text("only_mtn_supported".tr())),
                          );
                          return;
                        }

                        Navigator.pop(context);
                        _processMoMoPayment(phone, parsedAmount);
                      },
                      child: Text("fund".tr()),
                    ),
                    const SizedBox(height: 10),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
}



  /* ─────────────────────────  PAYMENT CORE  ───────────────────────── */
Future<void> _processMoMoPayment(String number, double amount) async {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) return;

  final uuid = const Uuid().v4();
  final feePercentage = await _getMoMoFeePercentage();
  final fee = amount * feePercentage;
  final total = amount + fee;

  const apiUser = 'be72b69c-537e-48aa-a9ec-7a628a507ed8';
  const apiKey = 'f10c3f09e38944d5bcf978cc634244bb';
  const subscriptionKey = 'ace3604e499848009c3bbe52ad16e50d';
  final basicAuth = base64Encode(utf8.encode('$apiUser:$apiKey'));

  _showLoadingDialog();

  try {
    /* 1. TOKEN */
    final tokenRes = await http.post(
      Uri.parse('https://proxy.momoapi.mtn.com/collection/token/'),
      headers: {
        'Authorization': 'Basic $basicAuth',
        'Ocp-Apim-Subscription-Key': subscriptionKey,
        'Content-Type': 'application/json',
      },
    );

    final token = jsonDecode(tokenRes.body)['access_token'];
    if (token == null) throw Exception('access_token_not_received'.tr());

    // Clean and ensure number starts with 237
    var cleaned = number.replaceAll(RegExp(r'\D'), '');
    if (cleaned.startsWith('237')) {
      cleaned = cleaned.substring(3);
    }
    final phoneForApi = '237$cleaned';

    final payload = {
      'amount': total.toStringAsFixed(0),
      'currency': 'XAF',
      'externalId': uuid,
      'payer': {'partyIdType': 'MSISDN', 'partyId': phoneForApi},
      'payerMessage': 'Funding Account',
      'payeeNote': 'Fund via MY AFRIQUE',
    };

    final payRes = await http.post(
      Uri.parse('https://proxy.momoapi.mtn.com/collection/v1_0/requesttopay'),
      headers: {
        'Authorization': 'Bearer $token',
        'Ocp-Apim-Subscription-Key': subscriptionKey,
        'X-Target-Environment': 'mtncameroon',
        'X-Reference-Id': uuid,
        'Content-Type': 'application/json',
      },
      body: jsonEncode(payload),
    );

    if (payRes.statusCode != 202) {
      Navigator.pop(context);
      _showResultDialog(
        success: false,
        message: '${'payment_request_failed'.tr()}: ${payRes.statusCode}',
      );
      return;
    }

    /* 3. POLL STATUS */
    final statusUrl = Uri.parse(
        'https://proxy.momoapi.mtn.com/collection/v1_0/requesttopay/$uuid');

    bool success = false;
    String? failReason;
    http.Response? lastStatusRes; // <— store the last response

    for (int i = 0; i < 10; i++) {
      await Future.delayed(const Duration(seconds: 5));
      final statusRes = await http.get(
        statusUrl,
        headers: {
          'Authorization': 'Bearer $token',
          'Ocp-Apim-Subscription-Key': subscriptionKey,
          'X-Target-Environment': 'mtncameroon',
          'X-Reference-Id': uuid,
        },
      );

      lastStatusRes = statusRes; // save the last response

      if (statusRes.statusCode == 200) {
        final body = jsonDecode(statusRes.body);
        final st = body['status'];
        final rsn = body['reason'];

        if (st == 'SUCCESSFUL') {
          success = true;
          break;
        } else if (st == 'FAILED' || st == 'REJECTED' || st == 'TIMEOUT') {
          failReason = rsn;
          break;
        }
      }
    }

    Navigator.pop(context);

    if (success) {
      // ✅ Save successful transaction
      await FirebaseFirestore.instance
          .collection('fund_transactions')
          .doc(uuid)
          .set({
        'user_id': user.uid,
        'amount': amount,
        'fee': fee,
        'total': total,
        'timestamp': FieldValue.serverTimestamp(),
        'transactionId': uuid,
      });

      // ✅ Update balance
      final userDoc =
          FirebaseFirestore.instance.collection('users').doc(user.uid);
      await FirebaseFirestore.instance.runTransaction((tx) async {
        final snap = await tx.get(userDoc);
        final bal = (snap.data()?['account_balance'] ?? 0).toDouble();
        tx.update(userDoc, {'account_balance': bal + amount});
      });
      _fetchAccountBalance();

      _showResultDialog(success: true, message: 'funding_successful'.tr());
    } else {
      // ❌ Save failed attempt for traceability
      try {
        await FirebaseFirestore.instance
            .collection('failed_transactions')
            .doc(uuid)
            .set({
          'transactionId': uuid,
          'user_id': user.uid,
          'amount': amount,
          'fee': fee,
          'total': total,
          'status': 'FAILED',
          'reason': failReason ?? 'Unknown reason',
          'timestamp': FieldValue.serverTimestamp(),
          'raw_response': {
            'status_code': lastStatusRes?.statusCode,
            'body': lastStatusRes?.body,
          },
        });
      } catch (e) {
        debugPrint('Failed to write failed_transactions: $e');
      }

      _showResultDialog(success: false, message: failReason ?? 'transaction_failed'.tr());
    }
  } catch (e) {
    Navigator.pop(context);
    _showResultDialog(success: false, message: e.toString());
  }
}

  /* ──────────────────────────  DIALOGS  ──────────────────────────── */

  void _showLoadingDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog( 
        backgroundColor: Colors.black87,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children:  [
            CircularProgressIndicator(color: Colors.orange),
            SizedBox(height: 20),
            Text('transaction_processing'.tr(),
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white),
            ),
          ],
        ),
      ),
    );
  }

  void _showResultDialog({required bool success, required String message}) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        backgroundColor: Colors.black,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Icon(
          success ? Icons.check_circle : Icons.error,
          color: success ? Colors.green : Colors.red,
          size: 64,
        ),
        content: Text(
          success ? '$message 🎉' : '${'funding_failed'.tr()} ❌\n\n$message',
          textAlign: TextAlign.center,
          style: const TextStyle(
              color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18),
        ),
        actions: [
          Center(
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.orange,
                foregroundColor: Colors.black,
              ),
              onPressed: () => Navigator.pop(context),
child: Text('ok'.tr()),
            ),
          ),
        ],
      ),
    );
  }

  /* ─────────────────────────  UI HELPERS  ────────────────────────── */

  static Widget _buildCircle() => Container(
        width: 40,
        height: 40,
        margin: const EdgeInsets.symmetric(horizontal: 20),
        decoration:
            BoxDecoration(color: Colors.white.withOpacity(0.15), shape: BoxShape.circle),
      );

Widget _buildActionButton(
  IconData? icon,
  String label,
  Color iconColor, {
  required VoidCallback onTap,
  Widget? iconWidget,
}) {
  return GestureDetector(
    onTap: onTap,
    child: Column(
      children: [
        CircleAvatar(
          radius: 28,
          backgroundColor: iconColor.withOpacity(0.15),
          child: iconWidget ??
              Icon(icon, color: iconColor, size: 26),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: const TextStyle(fontSize: 13, color: Colors.white70),
        ),
      ],
    ),
  );
}


  /* ─────────────────────────────  BUILD  ─────────────────────────── */

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.primary,
        elevation: 0,
        title:
Text('prepaid_funds'.tr(), style: const TextStyle(color: Colors.black)),
        actions: [
          IconButton(
            icon: const Icon(Icons.more_vert, color: Colors.black),
            onPressed: () {},
          ),
        ],
      ),
      body: SingleChildScrollView(
        child: Column(
          children: [
            /* ─── TOP CARD ─── */
            Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.only(top: 32, bottom: 90),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primary,
                    borderRadius: const BorderRadius.only(
                      bottomLeft: Radius.circular(28),
                      bottomRight: Radius.circular(28),
                    ),
                  ),
                  child: Column(
                    children: [
                       Text('available_balance'.tr(),
                          style:
                              TextStyle(color: Colors.white70, fontSize: 16)),
                      const SizedBox(height: 4),
                      Text('${accountBalance.toStringAsFixed(0)} XAF',
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 28,
                              fontWeight: FontWeight.bold)),
                      const SizedBox(height: 20),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          SizedBox(width: 10),
                          _buildCircle(),
                          _buildCircle(),
                          SizedBox(width: 10),
                        ],
                      ),
                    ],
                  ),
                ),
                /* FUND CARD */
                Positioned(
                  left: 30,
                  right: 30,
                  bottom: 20,
                  child: Card(
                    elevation: 8,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20)),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          vertical: 16, horizontal: 20),
                      child: Column(
                        children: [
                           Text('skip_the_wait'.tr(),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 12),
                          OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              side: BorderSide(
                                  color:
                                      Theme.of(context).colorScheme.primary,
                                  width: 1.5),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14)),
                              padding: const EdgeInsets.symmetric(
                                  vertical: 12, horizontal: 40),
                            ),
                            onPressed: () => _showFundModal(context),
                            child: Text('fund'.tr(),
                              style: TextStyle(
                                  color: Colors.black,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
           /* const SizedBox(height: 20),
             ─── QUICK ACTIONS ─── */
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [


 /*                 _buildActionButton(
  null,
  'recharge'.tr(),
  Colors.white,
  onTap: () {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const MtnToPrepaidCardPage()));
  },
  
  iconWidget: Image.asset(
    'assets/banks/master_visa.png', // 👈 Use the actual image path and file name
    width: 66,
    height: 66,
  ),
),
*/
                 _buildActionButton(
  null, // no IconData needed Widget _buildActionButton
  'send_money_prepaid'.tr(),
  Colors.white,
  onTap: _showPrepaidOptions,
  iconWidget: Image.asset(
    'assets/banks/master_visa.png',
    width: 66,
    height: 66,
  ),
),


                 _buildActionButton(
  null, // no IconData needed Widget _buildActionButton
  'western_union'.tr(),
  Colors.white,
  onTap: _showWesternUnionOptions,
  iconWidget: Image.asset(
    'assets/banks/western.png',
    width: 66,
    height: 66,
  ),
),



 _buildActionButton(
  null, // no IconData needed Widget _buildActionButton
  'withdrawal'.tr(),
  Colors.white,
  onTap: _showWithdrawOptions,
  iconWidget: Image.asset(
    'assets/banks/withdraw.png',
    width: 66,
    height: 66,
  ),
),


/*
_buildActionButton(
  null, // no IconData needed Widget _buildActionButton
  'transfer'.tr(),
  Colors.white,
  onTap: () {
  Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => SendMoneyHomePage()),
  );
},
  iconWidget: Image.asset(
    'assets/banks/send.png',
    width: 66,
    height: 66,
  ),
),
*/

                ],
              ),
            ),
            const SizedBox(height: 10),
            /* ─── RECENT TX ───  int i =*/
            StreamBuilder<QuerySnapshot>(
             stream: FirebaseFirestore.instance
    .collection('fund_transactions')
    .where('user_id', isEqualTo: FirebaseAuth.instance.currentUser?.uid)
    .where('timestamp', isNotEqualTo: null)
    .orderBy('timestamp', descending: true)
    .limit(3)
    .snapshots(),

              builder: (ctx, snap) {
                if (snap.connectionState == ConnectionState.waiting) {
                  return const CircularProgressIndicator(color: Colors.white);
                }
                if (snap.hasError) {
                  
return Text('no_recent_funding'.tr(),                      style: TextStyle(color: Colors.redAccent));
                }
                if (!snap.hasData || snap.data!.docs.isEmpty) {
                  return  Text('no_recent_funding'.tr(),
                      style: TextStyle(color: Colors.white70));
                }

                final docs = snap.data!.docs;
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFFDFF4FC),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                         Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('recent_transactions'.tr(),
                                style: TextStyle(
                                    color: Colors.black,
                                    fontWeight: FontWeight.bold)),
                            Text('see_all'.tr(),
                                style: TextStyle(color: Colors.black87)),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ListView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: docs.length,
                          itemBuilder: (ctx, i) {
                            final tx = docs[i];
                            final amount = (tx['amount'] as num).toDouble();
                            final fee = (tx['fee'] as num).toDouble();
                            final total = (tx['total'] as num).toDouble();
                            final tsRaw = tx['timestamp'];
                            final ts = tsRaw is Timestamp
                                ? tsRaw.toDate()
                                : DateTime.now();

                            return ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text('${'funded'.tr()}: ${amount.toStringAsFixed(0)} XAF',

                                style: const TextStyle(
                                    color: Colors.black,
                                    fontWeight: FontWeight.w500),
                              ),
                              subtitle: Text('${'fee'.tr()}: ${fee.toStringAsFixed(0)} | ${'total'.tr()}: ${total.toStringAsFixed(0)}'),

                              trailing: Text(
                                '${ts.day}/${ts.month} ${ts.hour}:${ts.minute.toString().padLeft(2, '0')}',
                                style: const TextStyle(fontSize: 12),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
            // const SizedBox(height: 40), if (success)
          ],
        ),
      ),
    );
  }


void _showWesternUnionOptions() {
  showDialog(
    context: context,
    builder: (_) => AlertDialog(
      backgroundColor: Colors.black,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Center(
        child: Text(
          'WESTERN UNION',
          style: const TextStyle(
            color: Colors.orange,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ElevatedButton.icon(
            icon: const Icon(Icons.send),
            label: Text('send_money'.tr()),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orange,
              foregroundColor: Colors.black,
              minimumSize: const Size(double.infinity, 45),
            ),
            onPressed: () {
              Navigator.pop(context); // close dialog
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const WesternUnionSendPage()),
              );
            },
          ),
          const SizedBox(height: 10),
          ElevatedButton.icon(
            icon: const Icon(Icons.download),
            label: Text('receive_money'.tr()),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orange,
              foregroundColor: Colors.black,
              minimumSize: const Size(double.infinity, 45),
            ),
            onPressed: () {
              Navigator.pop(context); // close dialog
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const WesternUnionReceivePage()),
              );
            },
          ),
          const SizedBox(height: 10),
          ElevatedButton.icon(
            icon: const Icon(Icons.view_array),
            label: Text('transaction_status'.tr()),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orange,
              foregroundColor: Colors.black,
              minimumSize: const Size(double.infinity, 45),
            ),
            onPressed: () {
              Navigator.pop(context); // close dialog
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const MyTransactionsPage()),
              );
            },
          ),
        ],
      ),
    ),
  );
}

void _showPrepaidOptions() {
  showDialog(
    context: context,
    builder: (_) => AlertDialog(
      backgroundColor: Colors.black,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Center(
        child: Text(
          'PREPAID CARD',
          style: const TextStyle(
            color: Colors.orange,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ElevatedButton.icon(
            icon: const Icon(Icons.send),
            label: Text('send_money_prepaid'.tr()),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orange,
              foregroundColor: Colors.black,
              minimumSize: const Size(double.infinity, 45),
            ),
            onPressed: () {
              Navigator.pop(context); // close dialog
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const MtnToPrepaidCardPage()),
              );
            },
          ),

          const SizedBox(height: 10),
          ElevatedButton.icon(
            icon: const Icon(Icons.view_array),
            label: Text('transaction_status_prepaid'.tr()),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orange,
              foregroundColor: Colors.black,
              minimumSize: const Size(double.infinity, 45),
            ),
            onPressed: () {
              Navigator.pop(context); // close dialog
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const MyCardTransactionsPage()),
              );
            },
          ),
        ],
      ),
    ),
  );
}


void _showWithdrawOptions() {
  showDialog(
    context: context,
    builder: (_) => AlertDialog(
      backgroundColor: Colors.black,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Center(
        child: Text(
          'Withdraw',
          style: const TextStyle(
            color: Colors.orange,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ElevatedButton.icon(
            icon: const Icon(Icons.send),
            label: Text('withdrawal'.tr()),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orange,
              foregroundColor: Colors.black,
              minimumSize: const Size(double.infinity, 45),
            ),
            onPressed: () {
              Navigator.pop(context); // close dialog
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const WithdrawPage()),
              );
            },
          ),

          const SizedBox(height: 10),
          ElevatedButton.icon(
            icon: const Icon(Icons.view_array),
            label: Text('withdrawal_status'.tr()),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orange,
              foregroundColor: Colors.black,
              minimumSize: const Size(double.infinity, 45),
            ),
            onPressed: () {
              Navigator.pop(context); // close dialog
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const WithdrawalHistoryPage()),
              );
            },
          ),
        ],
      ),
    ),
  );
}


}

