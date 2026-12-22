import 'dart:async';
import 'package:flutter/material.dart';
import 'package:mya_switch/widgets/animated_feedback_dialog.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'waitingPage_screen.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:mya_switch/email_template/mtn_prepaid_template.dart';

class MtnToPrepaidCardPage extends StatefulWidget {
  const MtnToPrepaidCardPage({super.key});

  @override
  State<MtnToPrepaidCardPage> createState() => _MtnToPrepaidCardPageState();
}

class _MtnToPrepaidCardPageState extends State<MtnToPrepaidCardPage> {
  final cardNumberController = TextEditingController();
  final nameController = TextEditingController();
  final expiryController = TextEditingController();
  final cvvController = TextEditingController();
  final amountController = TextEditingController();
  final noteController = TextEditingController();
  String? _kycStatus;


  final List<String> cardTypes = ['Access Prepaid Mastercard', 'UBA Prepaid VISA Card'];
  String? selectedCard;

  double amount = 0.0;
  double fee = 0.0;
  double total = 0.0;
  double fixedFee = 0.0;
double percentageFee = 0.0;
double currentBalance = 0.0;



  User? user;

  bool _isSubmitting = false;
  String? _walletRequestId;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _balanceSubscription;

@override
void initState() {
  super.initState();

  user = FirebaseAuth.instance.currentUser;
  if (user == null) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Navigator.of(context).pop();
    });
    return;
  }

  _fetchKycStatus();
  _fetchTransactionFees();
  _listenToWalletBalance();

  amountController.addListener(_updateSummary);
}



void _listenToWalletBalance() {
  _balanceSubscription = FirebaseFirestore.instance
      .collection('users')
      .doc(user!.uid)
      .snapshots()
      .listen((snapshot) {
    if (!mounted) return;
    final data = snapshot.data();
    setState(() {
      currentBalance = (data?['account_balance'] as num?)?.toDouble() ?? 0;
    });
  });
}

@override
void dispose() {
  _balanceSubscription?.cancel();
  amountController.removeListener(_updateSummary);
  cardNumberController.dispose();
  nameController.dispose();
  expiryController.dispose();
  cvvController.dispose();
  amountController.dispose();
  noteController.dispose();
  super.dispose();
}

void _updateSummary() {
  setState(() {
    amount = double.tryParse(amountController.text) ?? 0;
    fee = fixedFee + (amount * (percentageFee / 100));
    total = amount + fee;
  });
}


bool _validateFields() {
  final cardNum = cardNumberController.text.trim();
  final name = nameController.text.trim();
  final amountText = amountController.text.trim();

  if (user == null) {
    _showSnackBar(tr('login_required'));
    return false;
  }

  if (selectedCard == null) {
    _showSnackBar(tr('select_card'));
    return false;
  }
  if (cardNum.isEmpty) {
    _showSnackBar(tr('card_number_required'));
    return false;
  }
  if (name.isEmpty) {
    _showSnackBar(tr('cardholder_name_required'));
    return false;
  }
  if (amountText.isEmpty || double.tryParse(amountText) == null || double.parse(amountText) <= 0) {
    _showSnackBar(tr('enter_valid_amount'));
    return false;
  }

  final amount = double.parse(amountText);
  if (amount != amount.roundToDouble()) {
    _showSnackBar(tr('enter_valid_amount'));
    return false;
  }
  if (amount < 5000) {
    _showSnackBar(tr('minimum_amount_error')); 
    return false;
  }

  if (_kycStatus != 'approved' && amount > 10000) {
    _showDialogWarning(
      title: tr('kyc_required_title'),
      message: tr('kyc_limit_error'),
    );
    return false;
  }

  return true;
}


  void _showSnackBar(String message) {
    showAnimatedFeedbackDialog(context: context, success: false, message: message);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0A),
      appBar: AppBar(
        backgroundColor: Colors.orange,
        title: Text('mtn_to_card_title'.tr(), style: const TextStyle(color: Colors.black)),
        iconTheme: const IconThemeData(color: Colors.black),
        elevation: 0,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _walletSourceCard(),
            _walletBalanceCard(),
            _sectionTitle(tr('choose_card')),
            _buildDropdown(cardTypes, selectedCard, (val) => setState(() => selectedCard = val)),
            _buildInput(
              cardNumberController,
              tr('card_number'),
              keyboard: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(19),
                _CardNumberFormatter(),
              ],
            ),
            _buildInput(nameController, tr('cardholder_name')),
Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    _buildInput(amountController, tr('amount_xaf'), keyboard: TextInputType.number),

    if (total > currentBalance)
      Padding(
        padding: const EdgeInsets.only(top: 4, left: 8),
        child: Text(
          tr('insufficient_funds'),
          style: const TextStyle(color: Colors.red, fontSize: 14),
        ),
      ),
  ],
),
            _buildInput(noteController, tr('note_optional')),
            const SizedBox(height: 20),
            _summaryCard(amount, fee, total),
            const SizedBox(height: 20),
           ElevatedButton.icon(
  onPressed: (_isSubmitting || total > currentBalance)
      ? null
      : () {
          if (_validateFields()) {
            _sendPayment();
          }
        },
  icon: const Icon(Icons.send),
  label: Text(tr('prepaid_recharge_button')),
  style: ElevatedButton.styleFrom(
    backgroundColor: (_isSubmitting || total > currentBalance)
        ? Colors.grey
        : Colors.orange,
    foregroundColor: (_isSubmitting || total > currentBalance)
        ? Colors.white38
        : Colors.black,
    padding: const EdgeInsets.symmetric(horizontal: 94, vertical: 14),
  ),
),

          ],
        ),
      ),
    );
  }

  Widget _walletSourceCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: const Color(0xFF1B1B1B), borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.orange.withOpacity(0.55))),
      child: Row(children: [
        const CircleAvatar(backgroundColor: Color(0x33FFA500), child: Icon(Icons.account_balance_wallet_rounded, color: Colors.orange)),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('wallet_payment_source'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(tr('wallet_debit_only'), style: const TextStyle(color: Colors.white70, fontSize: 12)),
        ])),
        const Icon(Icons.verified_rounded, color: Colors.orange),
      ]),
    );
  }

  Widget _walletBalanceCard() {
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(color: const Color(0xFF202020), borderRadius: BorderRadius.circular(14)),
        child: Row(children: [
          const Icon(Icons.account_balance_wallet_outlined, color: Colors.orange),
          const SizedBox(width: 10),
          Expanded(child: Text(tr('available_balance'), style: const TextStyle(color: Colors.white70))),
          Text('${currentBalance.toStringAsFixed(0)} XAF', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        ]),
      ),
    );
  }

  Widget _buildInput(
    TextEditingController controller,
    String hint, {
    TextInputType keyboard = TextInputType.text,
    bool obscureText = false,
    List<TextInputFormatter>? inputFormatters,
    Widget? suffixIcon,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: TextField(
        controller: controller,
        keyboardType: keyboard,
        obscureText: obscureText,
        inputFormatters: inputFormatters,
        style: const TextStyle(color: Colors.white),
        decoration: InputDecoration(
          filled: true,
          fillColor: Colors.grey[900],
          hintText: hint,
          hintStyle: const TextStyle(color: Colors.white54),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
          suffixIcon: suffixIcon,
        ),
      ),
    );
  }

  Widget _sectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(top: 20.0, bottom: 8.0),
      child: Text(
        title,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 16,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _buildDropdown(List<String> items, String? value, ValueChanged<String?> onChanged) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: Colors.grey[900],
        borderRadius: BorderRadius.circular(10),
      ),
      child: DropdownButton<String>(
        value: value,
        hint: Text('choose_hint'.tr(), style: const TextStyle(color: Colors.white60)),
        dropdownColor: Colors.black,
        isExpanded: true,
        underline: const SizedBox(),
        icon: const Icon(Icons.keyboard_arrow_down, color: Colors.white),
        style: const TextStyle(color: Colors.white),
        onChanged: onChanged,
        items: items.map((item) => DropdownMenuItem(value: item, child: Text(item))).toList(),
      ),
    );
  }

Widget _summaryCard(double amount, double fee, double total) {
  final double percentPart = amount * (percentageFee / 100);

  return Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.grey[850],
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: Colors.white12),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _summaryRow(tr('summary_amount'), amount),
        _summaryRow(tr('fixed_fee'), fixedFee),
        _summaryRow("${tr('percentage_fee')} (${percentageFee.toStringAsFixed(0)}%)", percentPart),
        const Divider(color: Colors.white24),
        _summaryRow(tr('summary_fee'), fee),
        _summaryRow(tr('summary_total'), total),
      ],
    ),
  );
}


  Widget _summaryRow(String label, double value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: Colors.white70)),
          Text("${value.toStringAsFixed(0)} XAF", style: const TextStyle(color: Colors.orange)),
        ],
      ),
    );
  }








Future<String?> _askWalletPin() async {
  final controller = TextEditingController();
  final pin = await showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text('confirm_wallet_debit'.tr()),
      content: TextField(
        controller: controller, keyboardType: TextInputType.number,
        obscureText: true, maxLength: 4,
        decoration: InputDecoration(labelText: 'four_digit_wallet_pin'.tr()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text('cancel'.tr())),
        TextButton(onPressed: () => Navigator.pop(dialogContext, controller.text), child: Text('confirm'.tr())),
      ],
    ),
  );
  controller.dispose();
  return pin;
}

Future<void> _sendPayment() async {
  if (_isSubmitting || user == null) return;
  final amountValue = double.tryParse(amountController.text.trim()) ?? 0;
  final feeValue = fixedFee + (amountValue * (percentageFee / 100));
  final totalValue = amountValue + feeValue;
  final pin = await _askWalletPin();
  if (pin == null) return;
  final transactionId = _walletRequestId ??= const Uuid().v4();
  final userDoc = FirebaseFirestore.instance.collection('users').doc(user!.uid);
  setState(() => _isSubmitting = true);
  _showfundLoadingDialog();
  try {
    final userSnapshot = await userDoc.get();
    final userFullName = userSnapshot.data()?['fullName']?.toString() ?? '';
    final cardDigits = cardNumberController.text.replaceAll(RegExp(r'\D'), '');
    final maskedCardNumber = cardDigits.length >= 4
        ? '•••• •••• •••• ${cardDigits.substring(cardDigits.length - 4)}'
        : '••••';
    await FirebaseFunctions.instance.httpsCallable('createWalletFundDebit').call({
      'operation': 'prepaid_card',
      'requestId': transactionId,
      'pin': pin,
      'amount': amountValue,
      'details': {
        'card': selectedCard,
        'cardNumber': cardNumberController.text,
        'cardHolder': nameController.text.trim(),
        'note': noteController.text.trim(),
      },
    });
    _walletRequestId = null;

    try {
      await sendMtnPaymentEmail(
        userId: user!.uid,
        userEmail: user?.email,
        fullName: userFullName,
        card: selectedCard,
        cardNumber: maskedCardNumber,
        amount: amountValue,
        fee: feeValue,
        total: totalValue,
        transactionId: transactionId,
        paymentMethod: 'MYA Switch Wallet',
        phone: 'Not required (wallet debit)',
        currency: 'XAF',
        timestamp: DateTime.now(),
      );
    } catch (emailError) {
      debugPrint('Prepaid request email notification failed: $emailError');
    }

    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    await showAnimatedFeedbackDialog(
      context: context,
      success: true,
      title: tr('prepaid_request_title'),
      message: tr('prepaid_request_submitted'),
      onAction: () {
        if (mounted) {
          Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const WaitingPage()));
        }
      },
    );
  } on FirebaseFunctionsException catch (e) {
    if (mounted) {
      Navigator.of(context, rootNavigator: true).pop();
      _showResultDialog(success: false, message: e.message ?? tr('prepaid_request_failed'));
    }
  } catch (e) {
    if (mounted) {
      Navigator.of(context, rootNavigator: true).pop();
      _showResultDialog(success: false, message: e.toString());
    }
  } finally {
    if (mounted) setState(() => _isSubmitting = false);
  }
}


void _showfundLoadingDialog() {
  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (_) => AlertDialog(
      backgroundColor: Colors.black87,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(color: Colors.orange),
          const SizedBox(height: 20),
          Text(
            tr('wallet_debit_processing'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white),
          ),
        ],
      ),
    ),
  );
}


  void _showResultDialog({required bool success, required String message}) {
    showAnimatedFeedbackDialog(
      context: context,
      success: success,
      title: tr('prepaid_request_failed_title'),
      message: message,
    );
  }

  Future<void> _fetchKycStatus() async {
  final uid = user!.uid;
  try {
    final snapshot = await FirebaseFirestore.instance
        .collection('kyc_submissions')
        .where('user_id', isEqualTo: uid)
        .orderBy('timestamp', descending: true)
        .limit(1)
        .get();

    if (snapshot.docs.isNotEmpty) {
      setState(() {
        _kycStatus = snapshot.docs.first['kycstatus'];
      });
    } else {
      setState(() {
        _kycStatus = 'not_submitted';
      });
    }
  } catch (e) {
    print('Error fetching KYC status: $e');
    setState(() {
      _kycStatus = 'unknown';
    });
  }
}

Future<void> _fetchTransactionFees() async {
  try {
    final doc = await FirebaseFirestore.instance
        .collection('fees')
        .doc('FiUJtTbIkhH9GFbMdssD') // Your fixed document ID
        .get();

    if (doc.exists) {
      final data = doc.data()!;
      setState(() {
        fixedFee = double.tryParse(data['fixed'].toString()) ?? 0.0;
        percentageFee = double.tryParse(data['access_uba'].toString()) ?? 0.0;
        _updateSummary(); // update after fetching _updateSummary
      });
    } else {
      print('Fee document not found.');
    }
  } catch (e) {
    print('Error fetching fees: $e');
  }
}


void _showDialogWarning({required String title, required String message}) {
  showDialog(
    context: context,
    builder: (_) => AlertDialog(
      backgroundColor: Colors.black,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text(
        title,
        style: const TextStyle(color: Colors.orange, fontWeight: FontWeight.bold),
      ),
      content: Text(
        message,
        style: const TextStyle(color: Colors.white),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('ok'), style: const TextStyle(color: Colors.orange)),
        ),
      ],
    ),
  );
}


}

class _CardNumberFormatter extends TextInputFormatter {
  // Add spaces every 4 digits for readability: 1234 5678 9012 3456
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    var digitsOnly = newValue.text.replaceAll(RegExp(r'\D'), '');
    final buffer = StringBuffer();
    for (int i = 0; i < digitsOnly.length; i++) {
      if (i != 0 && i % 4 == 0) buffer.write(' ');
      buffer.write(digitsOnly[i]);
    }
    return TextEditingValue(
      text: buffer.toString(),
      selection: TextSelection.collapsed(offset: buffer.length),
    );
  }
}
