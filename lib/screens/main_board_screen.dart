import 'package:mya_switch/widgets/animated_feedback_dialog.dart';
import 'package:mya_switch/screens/paypal_wallet_topup_screen.dart';
import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:mya_switch/theme.dart';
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


class _WalletTopUpDialog extends StatefulWidget {
  final double feePercentage;
  final bool Function(String phone) isMtnNumber;

  const _WalletTopUpDialog({
    required this.feePercentage,
    required this.isMtnNumber,
  });

  @override
  State<_WalletTopUpDialog> createState() => _WalletTopUpDialogState();
}

class _WalletTopUpDialogState extends State<_WalletTopUpDialog> {
  final TextEditingController _numberController = TextEditingController();
  final TextEditingController _amountController = TextEditingController();

  double _fee = 0;
  double _total = 0;

  @override
  void dispose() {
    _numberController.dispose();
    _amountController.dispose();
    super.dispose();
  }

  void _updateFee() {
    final parsed = double.tryParse(_amountController.text) ?? 0;
    final fee = parsed * widget.feePercentage;
    setState(() {
      _fee = fee;
      _total = parsed + fee;
    });
  }

  void _submit() {
    final phone = _numberController.text.trim();
    final amountText = _amountController.text.trim();
    final parsedAmount = double.tryParse(amountText);

    if (phone.isEmpty || parsedAmount == null || parsedAmount <= 0) {
      showAnimatedFeedbackDialog(
        context: context,
        success: false,
        message: "please_fill_all_fields".tr(),
      );
      return;
    }

    if (parsedAmount != parsedAmount.roundToDouble()) {
      showAnimatedFeedbackDialog(
        context: context,
        success: false,
        message: "enter_valid_amount".tr(),
      );
      return;
    }

    if (!widget.isMtnNumber(phone)) {
      showAnimatedFeedbackDialog(
        context: context,
        success: false,
        message: "only_mtn_supported".tr(),
      );
      return;
    }

    Navigator.pop(context, {
      'phone': phone,
      'amount': parsedAmount,
    });
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Theme.of(context).colorScheme.surface,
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
                    icon: Icon(
                      Icons.close,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                    onPressed: () {
                      FocusScope.of(context).unfocus();
                      Navigator.pop(context);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                "add_funds_to_account".tr(),
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 20),
              TextField(
                controller: _numberController,
                keyboardType: TextInputType.phone,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface,
                ),
                decoration: InputDecoration(
                  hintText: "enter_mtn_number".tr(),
                  hintStyle: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  filled: true,
                  fillColor: Theme.of(context).colorScheme.surfaceContainerLow,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _amountController,
                keyboardType: TextInputType.number,
                onChanged: (_) => _updateFee(),
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface,
                ),
                decoration: InputDecoration(
                  hintText: "enter_amount".tr(),
                  hintStyle: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  filled: true,
                  fillColor: Theme.of(context).colorScheme.surfaceContainerLow,
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(
                      color: Theme.of(context).colorScheme.outline,
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(
                      color: Theme.of(context).colorScheme.primary,
                      width: 1.8,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              if (_amountController.text.isNotEmpty)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "${'wallet_credit_amount'.tr()}: ${double.tryParse(_amountController.text)?.toStringAsFixed(0) ?? '0'} XAF",
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurface,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      "${'fee'.tr()}: ${_fee.toStringAsFixed(0)} XAF",
                      style: const TextStyle(
                        color: Colors.orangeAccent,
                        fontSize: 14,
                      ),
                    ),
                    Text(
                      "${'total'.tr()}: ${_total.toStringAsFixed(0)} XAF",
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              // The former disabled "account" field is intentionally hidden.
              // It was display-only and is not part of the top-up request.
              const SizedBox(height: 20),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.primary,
                  foregroundColor: Theme.of(context).colorScheme.onPrimary,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 40,
                    vertical: 14,
                  ),
                ),
                onPressed: _submit,
                child: Text("fund".tr()),
              ),
              const SizedBox(height: 10),
            ],
          ),
        ),
      ),
    );
  }
}

class MainBoardScreen extends StatefulWidget {
  const MainBoardScreen({super.key});

  @override
  State<MainBoardScreen> createState() => _MainBoardScreenState();
}

class _MainBoardScreenState extends State<MainBoardScreen> {
  double accountBalance = 0;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _balanceSubscription;

    String? carrier;
  String? carrierLogo;


  /* ───────────────────────────  _listenToWesternUnionApprovals LIFECYCLE Something went wrong ────────────────────────── */

@override
void initState() {
  super.initState();
  _secureAccessCheck();
  _fetchAccountBalance();
  unawaited(_reconcilePendingWalletTopUps());
  unawaited(_reconcilePendingPayPalTopUps());
  final uid = FirebaseAuth.instance.currentUser?.uid;
  if (uid != null) {
    _balanceSubscription = FirebaseFirestore.instance.collection('users').doc(uid).snapshots().listen((snapshot) {
      final value = snapshot.data()?['account_balance'];
      if (mounted && value is num) setState(() => accountBalance = value.toDouble());
    });
  }

}

  @override
  void dispose() {
    _balanceSubscription?.cancel();
    super.dispose();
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
      showAnimatedFeedbackDialog(context: context, success: false, message: message, onAction: () {
        if (mounted) Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const LoginPage()));
      });
    });
  }

  Future<void> _fetchAccountBalance() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      final doc =
          await FirebaseFirestore.instance.collection('users').doc(user.uid).get();
      if (!mounted) return;
      final data = doc.data();
      if (data != null && data['account_balance'] is num) {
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
  return 0.02; // Preserve the existing 2% fallback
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



  Future<void> _showTopUpMethodSelector(BuildContext context) async {
    if (FirebaseAuth.instance.currentUser == null) {
      showAnimatedFeedbackDialog(context: context, success: false, message: "user_not_logged_in".tr());
      return;
    }
    final selected = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 42, height: 4, decoration: BoxDecoration(color: Theme.of(context).colorScheme.outlineVariant, borderRadius: BorderRadius.circular(8))),
            const SizedBox(height: 20),
            Text('select_topup_method'.tr(), style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 18),
            _topUpMethodTile(context: sheetContext, icon: Icons.phone_android_rounded, title: 'mtn_mobile_money'.tr(), subtitle: 'mtn_existing_flow'.tr(), color: const Color(0xFFFFC400), onTap: () => Navigator.pop(sheetContext, 'mtn')),
            const SizedBox(height: 12),
            if (defaultTargetPlatform == TargetPlatform.android)
              _topUpMethodTile(context: sheetContext, icon: Icons.payments_rounded, title: 'paypal'.tr(), subtitle: 'paypal_wallet_topup_subtitle'.tr(), color: const Color(0xFF0070BA), onTap: () => Navigator.pop(sheetContext, 'paypal')),
          ]),
        ),
      ),
    );
    if (!mounted || selected == null) return;
    if (selected == 'mtn') {
      await _showFundModal(context);
    } else if (selected == 'paypal') {
      await Navigator.push(context, MaterialPageRoute(builder: (_) => const PayPalWalletTopUpScreen()));
      if (mounted) await _fetchAccountBalance();
    }
  }

  Widget _topUpMethodTile({required BuildContext context, required IconData icon, required String title, required String subtitle, required Color color, required VoidCallback onTap}) {
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerHighest.withOpacity(.45),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            Container(width: 48, height: 48, decoration: BoxDecoration(color: color.withOpacity(.14), borderRadius: BorderRadius.circular(14)), child: Icon(icon, color: color, size: 27)),
            const SizedBox(width: 14),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              const SizedBox(height: 3),
              Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
            ])),
            Icon(Icons.arrow_forward_ios_rounded, size: 16, color: Theme.of(context).colorScheme.onSurfaceVariant),
          ]),
        ),
      ),
    );
  }

  Future<void> _showFundModal(BuildContext context) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      showAnimatedFeedbackDialog(
        context: context,
        success: false,
        message: "user_not_logged_in".tr(),
      );
      return;
    }

    final feePercentage = await _getMoMoFeePercentage();
    if (!mounted) return;

    final topUpDetails = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: true,
      builder: (_) => _WalletTopUpDialog(
        feePercentage: feePercentage,
        isMtnNumber: (phone) {
          _detectCarrier(phone);
          return carrier == 'MTN';
        },
      ),
    );

    // The dialog owns and disposes its controllers with its widget lifecycle.
    // Start provider processing only after the dialog has fully closed.
    if (!mounted || topUpDetails == null) return;
    await _processMoMoPayment(
      topUpDetails['phone'] as String,
      (topUpDetails['amount'] as num).toDouble(),
    );
  }

  /* ─────────────────────────  PAYMENT CORE  ───────────────────────── */
Future<void> _reconcilePendingWalletTopUps() async {
  final uid = FirebaseAuth.instance.currentUser?.uid;
  if (uid == null) return;
  try {
    final pending = await FirebaseFirestore.instance
        .collection('fund_transactions')
        .where('user_id', isEqualTo: uid)
        .limit(20)
        .get();
    final functions = FirebaseFunctions.instance;
    for (final transaction in pending.docs) {
      final status = (transaction.data()['status'] ?? '')
          .toString()
          .toUpperCase();
      if (status != 'PENDING' && status != 'INITIATING') continue;
      try {
        await functions
            .httpsCallable('checkWalletTopUp')
            .call({'requestId': transaction.id});
      } catch (error) {
        debugPrint('Pending wallet top-up reconciliation deferred: $error');
      }
    }
  } catch (error) {
    debugPrint('Could not load pending wallet top-ups: $error');
  }
}

Future<void> _reconcilePendingPayPalTopUps() async {
  final functions = FirebaseFunctions.instance;
  try {
    final response = await functions.httpsCallable('paypalListPendingTopUps').call();
    final data = Map<String, dynamic>.from(response.data as Map);
    final items = (data['items'] as List? ?? const []);
    var creditedAny = false;
    for (final raw in items) {
      final item = Map<String, dynamic>.from(raw as Map);
      final requestId = item['requestId']?.toString();
      final orderId = item['orderId']?.toString();
      if (requestId == null || orderId == null) continue;
      try {
        final settled = await functions.httpsCallable('paypalCaptureTopUpOrder').call({
          'requestId': requestId,
          'orderId': orderId,
        });
        final result = Map<String, dynamic>.from(settled.data as Map);
        if (result['credited'] == true) creditedAny = true;
      } catch (error) {
        debugPrint('PayPal top-up $requestId remains pending: $error');
      }
    }
    if (creditedAny && mounted) await _fetchAccountBalance();
  } catch (error) {
    debugPrint('PayPal pending top-up recovery deferred: $error');
  }
}

Future<void> _refreshWalletTopUp(String requestId) async {
  _showLoadingDialog();
  var loadingDialogOpen = true;
  void closeLoadingDialog() {
    if (loadingDialogOpen && mounted) {
      loadingDialogOpen = false;
      Navigator.of(context, rootNavigator: true).pop();
    }
  }

  try {
    final result = await FirebaseFunctions.instance
        .httpsCallable('checkWalletTopUp')
        .call({'requestId': requestId});
    final status = ((result.data as Map)['status'] ?? 'PENDING').toString()
        .toUpperCase();
    closeLoadingDialog();
    if (!mounted) return;
    if (status == 'SUCCESSFUL') {
      await _fetchAccountBalance();
      _showResultDialog(success: true, message: 'funding_successful'.tr());
    } else if (status == 'FAILED') {
      _showResultDialog(success: false, message: 'wallet_topup_failed'.tr());
    } else {
      _showPendingTopUpDialog(requestId);
    }
  } catch (error) {
    closeLoadingDialog();
    if (!mounted) return;
    _showPendingTopUpDialog(requestId);
  }
}

void _showPendingTopUpDialog(String requestId) {
  showAnimatedFeedbackDialog(
    context: context,
    success: false,
    title: 'wallet_topup_pending_title'.tr(),
    message: 'wallet_topup_pending'.tr(),
    buttonLabel: 'wallet_topup_check_again'.tr(),
    onAction: () => unawaited(_refreshWalletTopUp(requestId)),
  );
}

Future<void> _resolveWalletTopUpAfterStartError(
    String requestId, String fallbackMessage) async {
  try {
    final result = await FirebaseFunctions.instance
        .httpsCallable('checkWalletTopUp')
        .call({'requestId': requestId});
    final status = ((result.data as Map)['status'] ?? 'PENDING').toString()
        .toUpperCase();
    if (!mounted) return;
    if (status == 'SUCCESSFUL') {
      await _fetchAccountBalance();
      _showResultDialog(success: true, message: 'funding_successful'.tr());
    } else if (status == 'FAILED') {
      _showResultDialog(success: false, message: 'wallet_topup_failed'.tr());
    } else {
      _showPendingTopUpDialog(requestId);
    }
  } catch (_) {
    if (mounted) {
      _showResultDialog(success: false, message: fallbackMessage);
    }
  }
}

Future<void> _processMoMoPayment(String number, double amount) async {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) {
    _showResultDialog(success: false, message: 'user_not_logged_in'.tr());
    return;
  }

  final requestId = const Uuid().v4();
  _showLoadingDialog();
  var loadingDialogOpen = true;

  void closeLoadingDialog() {
    if (loadingDialogOpen && mounted) {
      loadingDialogOpen = false;
      Navigator.of(context, rootNavigator: true).pop();
    }
  }

  try {
    final functions = FirebaseFunctions.instance;
    final startTopUp = functions.httpsCallable('startWalletTopUp');
    final startResult = await startTopUp.call({
      'requestId': requestId,
      'phone': number,
      'amount': amount,
    });

    var status = ((startResult.data as Map)['status'] ?? 'PENDING').toString()
        .toUpperCase();

    // A payment that is not confirmed within this screen's wait window remains
    // pending. It must never be recorded as failed solely because polling ended.
    for (var attempt = 0; attempt < 10 &&
        status != 'SUCCESSFUL' && status != 'FAILED'; attempt++) {
      await Future.delayed(const Duration(seconds: 5));
      try {
        final checkTopUp = functions.httpsCallable('checkWalletTopUp');
        final checkResult = await checkTopUp.call({'requestId': requestId});
        status = ((checkResult.data as Map)['status'] ?? 'PENDING').toString()
            .toUpperCase();
      } catch (error) {
        debugPrint('Wallet top-up status check is still pending: $error');
        status = 'PENDING';
      }
    }

    closeLoadingDialog();
    if (!mounted) return;

    if (status == 'SUCCESSFUL') {
      await _fetchAccountBalance();
      _showResultDialog(
        success: true,
        message: 'funding_successful'.tr(),
      );
    } else if (status == 'FAILED') {
      _showResultDialog(
        success: false,
        message: 'wallet_topup_failed'.tr(),
      );
    } else {
      _showPendingTopUpDialog(requestId);
    }
  } on FirebaseFunctionsException catch (error) {
    closeLoadingDialog();
    if (!mounted) return;
    final message = error.message?.trim().isNotEmpty == true
        ? error.message!
        : 'service_unavailable_msg'.tr();
    await _resolveWalletTopUpAfterStartError(requestId, message);
  } catch (error) {
    closeLoadingDialog();
    if (!mounted) return;
    debugPrint('Wallet top-up error: $error');
    await _resolveWalletTopUpAfterStartError(
      requestId,
      'service_unavailable_msg'.tr(),
    );
  }
}

  /* ──────────────────────────  DIALOGS  ──────────────────────────── */

  void _showLoadingDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog( 
        backgroundColor: Theme.of(context).colorScheme.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children:  [
            CircularProgressIndicator(color: Colors.orange),
            SizedBox(height: 20),
            Text('transaction_processing'.tr(),
              textAlign: TextAlign.center,
              style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
            ),
          ],
        ),
      ),
    );
  }

  void _showResultDialog({required bool success, required String message}) {
    showAnimatedFeedbackDialog(context: context, success: success, message: message);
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
          style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ],
    ),
  );
}


  /* ─────────────────────────────  BUILD  ─────────────────────────── */

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.primary,
        elevation: 0,
        title:
Text('prepaid_funds'.tr(), style: TextStyle(color: Theme.of(context).colorScheme.onPrimary)),
        actions: [
          IconButton(
            icon: Icon(Icons.more_vert, color: Theme.of(context).colorScheme.onPrimary),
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
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: SizedBox(
                          width: double.infinity,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '${accountBalance.toStringAsFixed(0)} XAF',
                              maxLines: 1,
                              softWrap: false,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 28,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      ),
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
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: Theme.of(context).colorScheme.primary,
                                foregroundColor: Theme.of(context).colorScheme.onPrimary,
                                minimumSize: const Size.fromHeight(54),
                                elevation: 4,
                                shadowColor: Theme.of(context).colorScheme.primary.withOpacity(.35),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                textStyle: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 17,
                                ),
                              ),
                              onPressed: () => _showTopUpMethodSelector(context),
                              icon: const Icon(Icons.add_circle_outline, size: 22),
                              label: Text('fund'.tr()),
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
                  return CircularProgressIndicator(color: Theme.of(ctx).colorScheme.primary);
                }
                if (snap.hasError) {
                  
return Text('no_recent_funding'.tr(),                      style: TextStyle(color: Colors.redAccent));
                }
                if (!snap.hasData || snap.data!.docs.isEmpty) {
                  return  Text('no_recent_funding'.tr(),
                      style: TextStyle(color: Theme.of(ctx).colorScheme.onSurfaceVariant));
                }

                final docs = snap.data!.docs;
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surface,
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
                                    color: Theme.of(context).colorScheme.onSurface,
                                    fontWeight: FontWeight.bold)),
                            Text('see_all'.tr(),
                                style: TextStyle(color: Theme.of(context).colorScheme.primary)),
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

                                style: TextStyle(
                                    color: Theme.of(ctx).colorScheme.onSurface,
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
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Center(
        child: Text(
          'WESTERN UNION',
          style: TextStyle(
            color: Theme.of(context).colorScheme.primary,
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
              backgroundColor: Theme.of(context).colorScheme.primary,
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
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
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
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
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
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
      backgroundColor: Theme.of(context).colorScheme.surface,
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
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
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
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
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
      backgroundColor: Theme.of(context).colorScheme.surface,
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
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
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
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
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

