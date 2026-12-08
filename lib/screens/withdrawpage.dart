import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:easy_localization/easy_localization.dart';

import 'login.dart';
import 'package:mya_switch/widgets/home_controller.dart';

class WithdrawPage extends StatefulWidget {
  const WithdrawPage({super.key});

  @override
  State<WithdrawPage> createState() => _WithdrawPageState();
}

class _WithdrawPageState extends State<WithdrawPage> {
  final _formKey = GlobalKey<FormState>();
  final _fullNameController = TextEditingController();
  final _amountController = TextEditingController();

  String? _selectedMethod;
  String? _selectedPhone;
  List<String> _verifiedPhones = [];
  double _accountBalance = 0.0;
  bool _isSubmitting = false;
  double? _withdrawFeePercent;
  bool _isFetchingFee = true;
  bool _feeLoadFailed = false;
  String? _balanceError;
  bool _isProcessingPin = false;
  int _pinAttempts = 0;



  @override
  void initState() {
    super.initState();
      _pinAttempts = 0;
    _checkAuthentication();
    _fetchUserData();
    _fetchWithdrawFee();
    _loadPinAttempts();
  }

  Future<void> _checkAuthentication() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const LoginPage()),
        );
      });
    }
  }

  Future<void> _fetchUserData() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    final doc = await FirebaseFirestore.instance.collection('users').doc(user.uid).get();
    if (doc.exists) {
      final data = doc.data();
      final verified = List<String>.from(data?['verifiedPhones'] ?? []);
      setState(() {
        _fullNameController.text = data?['fullName']?.toString() ?? '';
        _verifiedPhones = verified;
        _selectedPhone = verified.isNotEmpty ? verified.first : null;
        _accountBalance = (data?['account_balance'] ?? 0).toDouble();
      });
    }
  }

 Future<void> _loadPinAttempts() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _pinAttempts = prefs.getInt('pin_attempts') ?? 0;
    });
  }

  Future<void> _savePinAttempts(int attempts) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('pin_attempts', attempts);
  }

  Future<void> _resetPinAttempts() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('pin_attempts', 0);
    setState(() {
      _pinAttempts = 0;
    });
  }

  Future<void> _fetchWithdrawFee() async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('fees')
          .doc('FiUJtTbIkhH9GFbMdssD')
          .get();

      final raw = doc.data()?['fund_local'];
      if (raw != null && double.tryParse(raw.toString()) != null) {
        if (!mounted) return;
        setState(() {
          _withdrawFeePercent = double.parse(raw.toString());
          _isFetchingFee = false;
        });
      } else {
        throw Exception("Field 'fund_local' not found or invalid.");
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isFetchingFee = false;
        _feeLoadFailed = true;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Failed to load fee: $e")),
      );
    }
  }

  int? _getMaxWithdrawableAmount() {
  if (_withdrawFeePercent == null || _accountBalance == 0) return null;

  final feeRate = _withdrawFeePercent! / 100;
  final rawMax = _accountBalance / (1 + feeRate);
  return rawMax.floor();
}



void _checkAmountValid(String val) {
  final parsed = double.tryParse(val);
  setState(() {
    if (parsed == null) {
      _balanceError = 'invalid_amount'.tr();
    } else {
      final feeRate = (_withdrawFeePercent ?? 0) / 100;
      final fee = parsed * feeRate;
      final total = parsed + fee;

      if (total > _accountBalance) {
        _balanceError = 'insufficient_balance'.tr();
      } else {
        _balanceError = null;
      }
    }
  });
}


void _promptForPin() async {
  if (_isProcessingPin) return;
  setState(() => _isProcessingPin = true);

  final user = FirebaseAuth.instance.currentUser;
  if (user == null) {
    if (mounted) setState(() => _isProcessingPin = false);
    return;
  }

  final userDoc = await FirebaseFirestore.instance.collection('users').doc(user.uid).get();
  final savedPin = userDoc.data()?['pin'];

  if (savedPin == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text("No PIN set. Please set your PIN first.")),
    );
    setState(() => _isProcessingPin = false);
    return;
  }

  String inputPin = '';

  await showDialog(
    context: context,
    barrierDismissible: false,
    builder: (_) => StatefulBuilder(
      builder: (context, setStateDialog) {
        return AlertDialog(
          backgroundColor: Colors.black,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text('enter_pin_title'.tr(), style: TextStyle(color: Colors.white)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                obscureText: true,
                maxLength: 4,
                keyboardType: TextInputType.number,
                onChanged: (val) => inputPin = val.trim(),
                style: TextStyle(color: Colors.white),
                decoration: InputDecoration(
hintText: 'pin_input_hint'.tr(),
                  hintStyle: TextStyle(color: Colors.white54),
                  counterText: '',
                  filled: true,
                  fillColor: Colors.grey[800],
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              child: Text('cancel'.tr(), style: TextStyle(color: Colors.orange)),
              onPressed: () {
                Navigator.pop(context);
                setState(() => _isProcessingPin = false);
              },
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.orange),
child: Text('verify'.tr()),
              onPressed: () async {
                if (inputPin == savedPin) {
                  Navigator.pop(context);
                  await _resetPinAttempts();  // Reset attempts on success
                  _submitWithdraw();
                } else {
                  _pinAttempts++;
                  await _savePinAttempts(_pinAttempts);

                  if (_pinAttempts >= 5) {
                    await FirebaseAuth.instance.signOut();
                    Navigator.pushAndRemoveUntil(
                      context,
                      MaterialPageRoute(builder: (_) => const LoginPage()),
                      (route) => false,
                    );
                  } else {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('${'invalid_pin_attempts'.tr()} ${5 - _pinAttempts}'),
                        backgroundColor: Colors.red,
                      ),
                    );
                  }
                }
              },
            ),
          ],
        );
      },
    ),
  );

  setState(() => _isProcessingPin = false);
}



Future<void> _submitWithdraw() async {
  if (!(_formKey.currentState?.validate() ?? false) || _balanceError != null || _isFetchingFee || _feeLoadFailed || _withdrawFeePercent == null) return;

  setState(() => _isSubmitting = true);

  final user = FirebaseAuth.instance.currentUser;
  if (user == null) return;

  try {
    final baseAmount = double.parse(_amountController.text.trim());
    final feeRate = (_withdrawFeePercent ?? 0) / 100;
    final fee = baseAmount * feeRate;
    final totalAmount = baseAmount + fee;
final enteredName = _fullNameController.text.trim();

// Fetch the registered name from user's Firestore profile
final userDoc = await FirebaseFirestore.instance
    .collection('users')
    .doc(user.uid)
    .get();

final registeredName = userDoc.data()?['fullName']?.toString().trim() ?? '';

final userRef = FirebaseFirestore.instance.collection('users').doc(user.uid);
final withdrawalRef = FirebaseFirestore.instance.collection('withdrawals').doc();
final withdrawalData = {
  'withdrawal_id': withdrawalRef.id,
  'user_id': user.uid,
  'phone': _selectedPhone,
  'full_name': enteredName,        // 👈 the name user entered for this withdrawal
  'registered_name': registeredName, // 👈 from Firestore user profile
  'amount': baseAmount,
  'fee': fee,
  'base_amount': baseAmount,
  'total': totalAmount,
  'currency': 'XAF',
  'fee_percent': _withdrawFeePercent ?? 0,
  'method': _selectedMethod,
  'payment_method': _selectedMethod,
  'status': 'pending',
  'payment_status': 'awaiting_manual_payout',
  'timestamp': FieldValue.serverTimestamp(),
  'created_at': FieldValue.serverTimestamp(),
  'updated_at': FieldValue.serverTimestamp(),
  'approved_by': null,
  'approved_at': null,
  'rejected_by': null,
  'rejected_at': null,
  'rejection_reason': '',
  'paid_at': null,
  'payment_reference': '',
  'credited': false,
  'refunded': false,
  'refund_reference': '',
};

    await FirebaseFirestore.instance.runTransaction((tx) async {
      final snap = await tx.get(userRef);
      final currentBalance = (snap.data()?['account_balance'] ?? 0).toDouble();

      if (currentBalance < totalAmount) {
throw Exception('insufficient_balance_exception'.tr());
      }

      tx.set(withdrawalRef, withdrawalData);
      tx.update(userRef, {'account_balance': currentBalance - totalAmount});
    });

    if (!mounted) return;
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: Colors.black,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Icon(Icons.check_circle, color: Colors.green, size: 64),
        content: Text(
          'withdrawal_requested_successfully'.tr(),
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        actions: [
          Center(
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.orange,
                foregroundColor: Colors.black,
              ),
              onPressed: () {
                Navigator.pop(context);
                Navigator.pushAndRemoveUntil(
                  context,
                  MaterialPageRoute(builder: (_) => const HomeController(initialIndex: 2)),
                  (route) => false,
                );
              },
              child: Text('ok'.tr()),
            ),
          )
        ],
      ),
    );
  } catch (e) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('withdraw_failed_error'.tr(args: [e.toString()]))),
    );
  } finally {
    if (mounted) setState(() => _isSubmitting = false);
  }
}

Map<String, double> _calculateFeeAndTotal(double amount) {
  final feeRate = (_withdrawFeePercent ?? 0) / 100;
  final fee = amount * feeRate;
  final total = amount + fee;
  return {'fee': fee, 'total': total};
}


  @override
  void dispose() {
    _fullNameController.dispose();
    _amountController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
                        final maxWithdraw = _getMaxWithdrawableAmount();

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.orange,
        title: Text('withdraw_funds1'.tr(), style: const TextStyle(color: Colors.black)),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 400),
          child: _isFetchingFee
    ? const Center(child: CircularProgressIndicator(color: Colors.orange))
    : _feeLoadFailed || _withdrawFeePercent == null
        ? const Center(child: Text('Withdrawal fee unavailable. Please try again later.', style: TextStyle(color: Colors.redAccent)))
        : Column(

            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${'your_balance'.tr()}: ${_accountBalance.toStringAsFixed(0)} XAF',
                style: const TextStyle(color: Colors.white70, fontSize: 18),
              ),
              const SizedBox(height: 20),
              Form(
                key: _formKey,
                child: Column(
                  children: [
                   if (_verifiedPhones.isEmpty)
  TextFormField(
    onChanged: (val) => setState(() => _selectedPhone = val.trim()),
    validator: (val) =>
        val == null || val.trim().isEmpty ? 'required_field'.tr() : null,
    style: const TextStyle(color: Colors.white),
    decoration: InputDecoration(
      labelText: 'enter_phone'.tr(),
      labelStyle: const TextStyle(color: Colors.white70),
      filled: true,
      fillColor: Colors.grey,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    ),
    keyboardType: TextInputType.phone,
  )
else
  DropdownButtonFormField<String>(
    value: _selectedPhone,
    items: _verifiedPhones
        .map((number) => DropdownMenuItem(value: number, child: Text(number)))
        .toList(),
    onChanged: (val) => setState(() => _selectedPhone = val),
    validator: (val) => val == null ? 'select_verified_number'.tr() : null,
    decoration: InputDecoration(
      labelText: 'select_phone'.tr(),
      filled: true,
      fillColor: Colors.grey,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      labelStyle: const TextStyle(color: Colors.white70),
    ),
    dropdownColor: Colors.black87,
    style: const TextStyle(color: Colors.white),
  ),

                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _fullNameController,
                      validator: (val) =>
                          val == null || val.isEmpty ? 'required_field'.tr() : null,
                      style: const TextStyle(color: Colors.white),
                      decoration: InputDecoration(
                        labelText: 'full_name'.tr(),
                        labelStyle: const TextStyle(color: Colors.white70),
                        filled: true,
                        fillColor: Colors.grey,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                    Align(
  alignment: Alignment.centerLeft,
  child: Padding(
    padding: const EdgeInsets.only(bottom: 8.0),
    child: Text(
      'full_name_note'.tr(),
      style: const TextStyle(color: Colors.orangeAccent, fontSize: 14),
    ),
  ),
),

                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _amountController,
                      keyboardType: TextInputType.number,
                      onChanged: _checkAmountValid,
                      validator: (val) {
  final amount = double.tryParse(val ?? '');
  if (val == null || val.isEmpty) return 'required_field'.tr();
  if (amount == null || amount < 1000) return 'minimum_withdrawal'.tr(args: ['1000']);
  return null;
},

                      style: const TextStyle(color: Colors.white),
                      decoration: InputDecoration(
                        labelText: 'amount'.tr(),
                        labelStyle: const TextStyle(color: Colors.white70),
                        filled: true,
                        fillColor: Colors.grey,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        errorText: _balanceError,
                      ),
                    ),


if (maxWithdraw != null && maxWithdraw > 0)
  Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Align(
      alignment: Alignment.centerLeft,
      child: Text(
        '${tr('max_withdraw_note')}: $maxWithdraw XAF',
        style: const TextStyle(color: Colors.orangeAccent, fontSize: 13),
      ),
    ),
  ),




              if (!_isFetchingFee &&
    (_withdrawFeePercent ?? 0) > 0 &&
    _amountController.text.isNotEmpty &&
    double.tryParse(_amountController.text) != null)
  Padding(
    padding: const EdgeInsets.only(top: 8.0),
    child: Builder(builder: (_) {
      final amt = double.parse(_amountController.text);
      final values = _calculateFeeAndTotal(amt);
      final fee = values['fee'] ?? 0;
      final total = values['total'] ?? 0;
      final feePercent = _withdrawFeePercent ?? 0;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${tr('fee_label1')} (${feePercent.toStringAsFixed(0)}%): ${fee.toStringAsFixed(2)} XAF',
            style: const TextStyle(color: Colors.white70),
          ),
          const SizedBox(height: 4),
          Text(
            '${tr('total_label1')}: ${total.toStringAsFixed(2)} XAF',
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
          ),
        ],
      );
    }),
  ),


                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      value: _selectedMethod,
                      items: ['MoMo', 'OM']
                          .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                          .toList(),
                      onChanged: (val) => setState(() => _selectedMethod = val),
                      validator: (val) => val == null ? 'select_payment_method'.tr() : null,
                      decoration: InputDecoration(
                        labelText: 'select_method'.tr(),
                        filled: true,
                        fillColor: Colors.grey,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        labelStyle: const TextStyle(color: Colors.white70),
                      ),
                      dropdownColor: Colors.black87,
                      style: const TextStyle(color: Colors.white),
                    ),
                    const SizedBox(height: 20),
                    ElevatedButton(
  onPressed: (_isSubmitting || _isProcessingPin || !(_formKey.currentState?.validate() ?? false) || _balanceError != null || _isFetchingFee || _feeLoadFailed || _withdrawFeePercent == null)
    ? null
    : _promptForPin,

  child: _isSubmitting || _isProcessingPin
      ? const CircularProgressIndicator(color: Colors.black)
      : Text('withdraw'.tr(), style: const TextStyle(fontSize: 16)),
),

                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
// _isFetchingFee  !(_formKey.currentState?.validate() ?? false)