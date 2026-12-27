import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:uuid/uuid.dart';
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
  bool _pinSecurityReady = false;
  bool _isCheckingPinSecurity = true;
  String? _balanceError;
  bool _isProcessingPin = false;
  String? _pendingRequestKey;



  @override
  void initState() {
    super.initState();
    _checkAuthentication();
    _initializeSecurityAndUserData();
    _fetchWithdrawFee();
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
      if (!mounted) return;
      setState(() {
        _fullNameController.text = data?['fullName']?.toString() ?? '';
        _verifiedPhones = verified;
        _selectedPhone = verified.isNotEmpty ? verified.first : null;
        _accountBalance = (data?['account_balance'] ?? 0).toDouble();
      });
    }
  }

  Future<void> _initializeSecurityAndUserData() async {
    try {
      await FirebaseFunctions.instance.httpsCallable('getWithdrawalPinStatus').call();
      if (!mounted) return;
      setState(() {
        _pinSecurityReady = true;
        _isCheckingPinSecurity = false;
      });
      await _fetchUserData();
    } on FirebaseFunctionsException catch (e) {
      if (!mounted) return;
      setState(() {
        _pinSecurityReady = false;
        _isCheckingPinSecurity = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message ?? 'PIN security is unavailable. Please try again later.')),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _pinSecurityReady = false;
        _isCheckingPinSecurity = false;
      });
    }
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


Future<void> _promptForPin() async {
  if (_isProcessingPin || _isSubmitting) return;
  setState(() => _isProcessingPin = true);
  try {
    String inputPin = '';
    final pin = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: Theme.of(context).colorScheme.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text('enter_pin_title'.tr(), style: TextStyle(color: Theme.of(context).colorScheme.onSurface)),
          content: TextField(
            obscureText: true,
            maxLength: 4,
            keyboardType: TextInputType.number,
            onChanged: (value) => inputPin = value.trim(),
            style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
            decoration: InputDecoration(
              hintText: 'pin_input_hint'.tr(),
              hintStyle: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
              counterText: '',
              filled: true,
              fillColor: Theme.of(context).colorScheme.surfaceContainerLow,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text('cancel'.tr(), style: const TextStyle(color: Colors.orange)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.orange),
              onPressed: () {
                if (!RegExp(r'^\d{4}$').hasMatch(inputPin)) return;
                Navigator.pop(dialogContext, inputPin);
              },
              child: Text('verify'.tr()),
            ),
          ],
        ),
      ),
    );
    if (pin != null && mounted) await _submitWithdraw(pin);
  } finally {
    if (mounted) setState(() => _isProcessingPin = false);
  }
}

Future<void> _submitWithdraw(String pin) async {
  if (!(_formKey.currentState?.validate() ?? false) ||
      _balanceError != null || _isFetchingFee || _feeLoadFailed ||
      _withdrawFeePercent == null) return;

  final user = FirebaseAuth.instance.currentUser;
  if (user == null) {
    if (mounted) setState(() => _isSubmitting = false);
    return;
  }
  setState(() => _isSubmitting = true);
  try {
    final baseAmount = double.parse(_amountController.text.trim());
    final requestId = _pendingRequestKey ??= const Uuid().v4();
    await FirebaseFunctions.instance.httpsCallable('createWithdrawal').call({
      'pin': pin,
      'requestId': requestId,
      'amount': baseAmount,
      'phone': _selectedPhone,
      'fullName': _fullNameController.text.trim(),
      'method': _selectedMethod,
    });

    if (!mounted) return;
    _pendingRequestKey = null;
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: Theme.of(context).colorScheme.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Icon(Icons.check_circle, color: Colors.green, size: 64),
        content: Text(
          'withdrawal_requested_successfully'.tr(),
          textAlign: TextAlign.center,
          style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontWeight: FontWeight.bold),
        ),
        actions: [
          Center(
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.primary,
                foregroundColor: Theme.of(context).colorScheme.onPrimary,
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
  } on FirebaseFunctionsException catch (e) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(e.message ?? 'withdraw_failed_error'.tr()), backgroundColor: Colors.red),
    );
  } catch (e) {
    if (!mounted) return;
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
      backgroundColor: Theme.of(context).colorScheme.surface,
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.primary,
        title: Text('withdraw_funds1'.tr(), style: TextStyle(color: Theme.of(context).colorScheme.onPrimary)),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 400),
          child: _isFetchingFee || _isCheckingPinSecurity
    ? const Center(child: CircularProgressIndicator(color: Colors.orange))
    : !_pinSecurityReady
        ? const Center(child: Text('PIN security is unavailable. Please try again later.', style: TextStyle(color: Colors.redAccent)))
    : _feeLoadFailed || _withdrawFeePercent == null
        ? const Center(child: Text('Withdrawal fee unavailable. Please try again later.', style: TextStyle(color: Colors.redAccent)))
        : Column(

            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${'your_balance'.tr()}: ${_accountBalance.toStringAsFixed(0)} XAF',
                style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 18),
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
    style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
    decoration: InputDecoration(
      labelText: 'enter_phone'.tr(),
      labelStyle: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
      filled: true,
      fillColor: Theme.of(context).colorScheme.surfaceContainerLow,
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
      fillColor: Theme.of(context).colorScheme.surfaceContainerLow,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      labelStyle: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
    ),
    dropdownColor: Theme.of(context).colorScheme.surface,
    style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
  ),

                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _fullNameController,
                      validator: (val) =>
                          val == null || val.isEmpty ? 'required_field'.tr() : null,
                      style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
                      decoration: InputDecoration(
                        labelText: 'full_name'.tr(),
                        labelStyle: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                        filled: true,
                        fillColor: Theme.of(context).colorScheme.surfaceContainerLow,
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

                      style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
                      decoration: InputDecoration(
                        labelText: 'amount'.tr(),
                        labelStyle: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                        filled: true,
                        fillColor: Theme.of(context).colorScheme.surfaceContainerLow,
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
            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 4),
          Text(
            '${tr('total_label1')}: ${total.toStringAsFixed(2)} XAF',
            style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontWeight: FontWeight.bold),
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
                        fillColor: Theme.of(context).colorScheme.surfaceContainerLow,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        labelStyle: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                      ),
                      dropdownColor: Theme.of(context).colorScheme.surface,
                      style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
                    ),
                    const SizedBox(height: 20),
                    ElevatedButton(
  onPressed: (_isSubmitting || _isProcessingPin || !(_formKey.currentState?.validate() ?? false) || _balanceError != null || _isFetchingFee || _feeLoadFailed || _withdrawFeePercent == null || !_pinSecurityReady)
    ? null
    : _promptForPin,

  child: _isSubmitting || _isProcessingPin
      ? CircularProgressIndicator(color: Theme.of(context).colorScheme.onPrimary)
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
