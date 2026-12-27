import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mya_switch/widgets/animated_feedback_dialog.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:uuid/uuid.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'waitingPage_screen.dart';
import 'package:easy_localization/easy_localization.dart';

class BankTransferPage extends StatefulWidget {
  const BankTransferPage({super.key});

  @override
  State<BankTransferPage> createState() => _BankTransferPageState();
}

class _BankTransferPageState extends State<BankTransferPage> {
  final amountController = TextEditingController();
  final noteController = TextEditingController();
  String? _kycStatus;
  bool _loadingAccounts = true;
  bool _savingAccount = false;
  List<Map<String, dynamic>> _bankAccounts = [];
  String? _selectedBankAccountId;

  double amount = 0.0;
  double fee = 0.0;
  double total = 0.0;
  double fixedFee = 0.0;
double percentageFee = 0.0;
double currentBalance = 0.0;
  bool _balanceLoaded = false;
  String? _balanceError;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _walletSubscription;



  User? user;

  String normalizePhoneNumber(String input) {
  String number = input.trim();
  
  // Remove spaces and other non-digit except +
  number = number.replaceAll(RegExp(r'[^\d+]'), '');

  // If it already starts with +237, keep it
  if (number.startsWith('+237')) {
    return number;
  }
  
  // If it starts with 237 (no +), add +  _sendPayment _detectCarrier 
  if (number.startsWith('237')) {
    return '+$number';
  }
  
  // If it starts with 0, replace 0 with +237
  if (number.startsWith('0')) {
    return '+237' + number.substring(1);
  }
  
  // Else add +237 in front
  return '+237$number';
}


  String? _walletRequestId;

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
  _loadBankAccounts();
  amountController.addListener(_updateSummary);
}




void _listenToWalletBalance() {
  final uid = user?.uid;
  if (uid == null) return;
  _walletSubscription = FirebaseFirestore.instance
      .collection('users')
      .doc(uid)
      .snapshots()
      .listen((snapshot) {
    if (!mounted) return;
    if (!snapshot.exists) {
      setState(() {
        _balanceLoaded = true;
        _balanceError = 'Wallet profile not found.';
      });
      return;
    }
    final rawBalance = snapshot.data()?['account_balance'];
    final parsedBalance = rawBalance is num
        ? rawBalance.toDouble()
        : double.tryParse(rawBalance?.toString() ?? '');
    if (parsedBalance == null || !parsedBalance.isFinite || parsedBalance < 0) {
      setState(() {
        _balanceLoaded = true;
        _balanceError = 'Wallet balance is unavailable or invalid.';
      });
      return;
    }
    setState(() {
      currentBalance = parsedBalance;
      _balanceLoaded = true;
      _balanceError = null;
    });
  }, onError: (Object error) {
    if (!mounted) return;
    setState(() {
      _balanceLoaded = true;
      _balanceError = 'Unable to load wallet balance. Please try again.';
    });
  });
}

@override
void dispose() {
  _walletSubscription?.cancel();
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
  if (user == null) {
    _showSnackBar(tr('login_required'));
    return false;
  }
  if (_selectedBankAccount == null || _selectedBankAccount!['status'] != 'approved') {
    _showResultDialog(success: false, message: tr('bank_account_approval_required'));
    return false;
  }
  final amountText = amountController.text.trim();
  final value = double.tryParse(amountText);
  if (value == null || value <= 0 || value != value.roundToDouble()) {
    _showSnackBar(tr('enter_valid_amount'));
    return false;
  }
  if (value < 10000) {
    _showSnackBar(tr('minimum_amount_error'));
    return false;
  }
  if (_kycStatus != 'approved' && value > 10000) {
    _showDialogWarning(title: tr('kyc_required_title'), message: tr('kyc_limit_error'));
    return false;
  }
  return true;
}

  void _showSnackBar(String message) {
    showAnimatedFeedbackDialog(context: context, success: false, message: message);
  }

  Map<String, dynamic>? get _selectedBankAccount {
    for (final account in _bankAccounts) {
      if (account['id'] == _selectedBankAccountId) return account;
    }
    return null;
  }

  Future<void> _loadBankAccounts() async {
    if (user == null) return;
    if (mounted) setState(() => _loadingAccounts = true);
    try {
      final response = await FirebaseFunctions.instance.httpsCallable('listBankAccounts').call();
      final raw = (response.data as Map?)?['accounts'] as List? ?? [];
      final accounts = raw.map((item) => Map<String, dynamic>.from(item as Map)).toList();
      if (!mounted) return;
      setState(() {
        _bankAccounts = accounts;
        if (!_bankAccounts.any((a) => a['id'] == _selectedBankAccountId && a['status'] == 'approved')) {
          final available = _bankAccounts.where((a) => a['status'] == 'approved').toList();
          _selectedBankAccountId = available.isEmpty ? null : available.first['id'] as String;
        }
      });
    } catch (_) {
      if (mounted) _showResultDialog(success: false, message: tr('bank_accounts_load_failed'));
    } finally {
      if (mounted) setState(() => _loadingAccounts = false);
    }
  }

  Future<void> _addBankAccount() async {
    if (_bankAccounts.length >= 5) {
      _showResultDialog(success: false, message: tr('bank_account_limit'));
      return;
    }
    final number = TextEditingController();
    final holder = TextEditingController();
    final phone = TextEditingController();
    final formKey = GlobalKey<FormState>();
    String bank = 'ACCESS BANK';
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, refresh) => AlertDialog(
          backgroundColor: const Color(0xFF171717),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          title: Text(tr('add_bank_account'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
              DropdownButtonFormField<String>(
                value: bank, dropdownColor: const Color(0xFF242424),
                decoration: InputDecoration(labelText: tr('bank_name'), labelStyle: const TextStyle(color: Colors.white70)),
                style: const TextStyle(color: Colors.white),
                items: ['ACCESS BANK', 'UBA BANK'].map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
                onChanged: (v) => refresh(() => bank = v ?? bank),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: number, keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(30)],
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(labelText: tr('bank_number'), labelStyle: const TextStyle(color: Colors.white70)),
                validator: (v) => v == null || !RegExp(r'^[0-9]{6,30}$').hasMatch(v.trim()) ? tr('bank_number_invalid') : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: holder, textCapitalization: TextCapitalization.words,
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(labelText: tr('bankholder_name'), labelStyle: const TextStyle(color: Colors.white70)),
                validator: (v) => v == null || v.trim().isEmpty ? tr('bankholder_name_required') : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: phone, keyboardType: TextInputType.phone, style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(labelText: tr('phone_number'), hintText: '+237 6XX XXX XXX', labelStyle: const TextStyle(color: Colors.white70)),
                validator: (v) => RegExp(r'^\+?237[0-9]{9}$').hasMatch(normalizePhoneNumber(v ?? '')) ? null : tr('phone_number_invalid'),
              ),
            ])),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text(tr('cancel_btn'))),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.orange, foregroundColor: Colors.black),
              onPressed: () {
                if (formKey.currentState?.validate() ?? false) {
                  Navigator.pop(dialogContext, {
                    'bankName': bank, 'accountNumber': number.text.trim(),
                    'accountHolderName': holder.text.trim(), 'phoneNumber': normalizePhoneNumber(phone.text.trim()),
                  });
                }
              },
              child: Text(tr('save_bank_account')),
            ),
          ],
        ),
      ),
    );
    number.dispose(); holder.dispose(); phone.dispose();
    if (result == null || !mounted) return;
    setState(() => _savingAccount = true);
    try {
      await FirebaseFunctions.instance.httpsCallable('addBankAccount').call(result);
      await _loadBankAccounts();
      if (mounted) await showAnimatedFeedbackDialog(
        context: context, success: true, title: tr('bank_account_submitted_title'),
        message: tr('bank_account_submitted_message'));
    } on FirebaseFunctionsException catch (e) {
      if (mounted) _showResultDialog(success: false, message: e.message ?? tr('bank_account_save_failed'));
    } catch (_) {
      if (mounted) _showResultDialog(success: false, message: tr('bank_account_save_failed'));
    } finally {
      if (mounted) setState(() => _savingAccount = false);
    }
  }

  Future<void> _removeBankAccount(Map<String, dynamic> account) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF171717),
        title: Text(tr('remove_bank_account'), style: const TextStyle(color: Colors.white)),
        content: Text(tr('remove_bank_account_confirm'), style: const TextStyle(color: Colors.white70)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('cancel_btn'))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('remove'), style: const TextStyle(color: Colors.redAccent))),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await FirebaseFunctions.instance.httpsCallable('deleteBankAccount').call({'accountId': account['id']});
      if (_selectedBankAccountId == account['id']) _selectedBankAccountId = null;
      await _loadBankAccounts();
      if (mounted) _showResultDialog(success: true, message: tr('bank_account_removed'));
    } on FirebaseFunctionsException catch (e) {
      if (mounted) _showResultDialog(success: false, message: e.message ?? tr('bank_account_remove_failed'));
    }
  }

  Widget _accountStatus(String status) {
    final approved = status == 'approved';
    final rejected = status == 'rejected';
    final color = approved ? Colors.greenAccent : rejected ? Colors.redAccent : Colors.amberAccent;
    final label = approved ? tr('status_approved') : rejected ? tr('status_rejected') : tr('status_pending');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: color.withOpacity(.12), borderRadius: BorderRadius.circular(30), border: Border.all(color: color.withOpacity(.4))),
      child: Text(label, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.bold)),
    );
  }

  Widget _bankAccountSection() {
    final approved = _bankAccounts.where((a) => a['status'] == 'approved').length;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [Color(0xFF242424), Color(0xFF151515)]),
        borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.white10)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.account_balance_rounded, color: Colors.orange, size: 25),
          const SizedBox(width: 10),
          Expanded(child: Text(tr('your_bank_accounts'), style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold))),
          Text('${_bankAccounts.length}/5', style: const TextStyle(color: Colors.white54, fontWeight: FontWeight.bold)),
          IconButton(
            tooltip: tr('refresh'),
            onPressed: _loadingAccounts ? null : _loadBankAccounts,
            icon: const Icon(Icons.refresh_rounded, color: Colors.orange, size: 20),
          ),
        ]),
        const SizedBox(height: 6),
        Text(tr('bank_accounts_description'), style: const TextStyle(color: Colors.white60, fontSize: 12, height: 1.4)),
        const SizedBox(height: 14),
        if (_loadingAccounts)
          const Center(child: Padding(padding: EdgeInsets.all(18), child: CircularProgressIndicator(color: Colors.orange)))
        else if (_bankAccounts.isEmpty)
          Container(width: double.infinity, padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(color: Colors.white.withOpacity(.035), borderRadius: BorderRadius.circular(14)),
            child: Column(children: [
              const Icon(Icons.account_balance_outlined, color: Colors.white38, size: 34),
              const SizedBox(height: 8),
              Text(tr('no_bank_accounts'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
            ]))
        else
          ..._bankAccounts.map((account) {
            final status = String(account['status'] ?? 'pending').toLowerCase();
            final selected = _selectedBankAccountId == account['id'];
            final canSelect = status == 'approved';
            final rawNumber = String(account['accountNumber'] ?? '');
            final masked = rawNumber.length > 4 ? List.filled(rawNumber.length - 4, '•').join() + rawNumber.substring(rawNumber.length - 4) : rawNumber;
            return InkWell(
              onTap: canSelect ? () => setState(() => _selectedBankAccountId = account['id'] as String) : null,
              borderRadius: BorderRadius.circular(14),
              child: Container(
                margin: const EdgeInsets.only(top: 8), padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: selected ? Colors.orange.withOpacity(.10) : Colors.white.withOpacity(.035),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: selected ? Colors.orange : Colors.white12, width: selected ? 1.4 : 1)),
                child: Row(children: [
                  Icon(selected ? Icons.radio_button_checked : Icons.radio_button_off, color: selected ? Colors.orange : Colors.white38),
                  const SizedBox(width: 10),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(String(account['bankName'] ?? ''), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 3),
                    Text(masked, style: const TextStyle(color: Colors.white70, letterSpacing: 1.2)),
                    Text(String(account['accountHolderName'] ?? ''), style: const TextStyle(color: Colors.white54, fontSize: 11)),
                    if (status == 'rejected' && String(account['rejectionReason'] ?? '').isNotEmpty)
                      Text(String(account['rejectionReason']), style: const TextStyle(color: Colors.redAccent, fontSize: 11)),
                  ])),
                  const SizedBox(width: 8),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    _accountStatus(status),
                    if (!canSelect) IconButton(
                      visualDensity: VisualDensity.compact, tooltip: tr('remove'),
                      onPressed: () => _removeBankAccount(account),
                      icon: const Icon(Icons.delete_outline, color: Colors.white54, size: 19)),
                  ]),
                ]),
              ),
            );
          }),
        if (approved == 0 && !_loadingAccounts) ...[
          const SizedBox(height: 10),
          Text(tr('bank_account_approval_required'), style: const TextStyle(color: Colors.amberAccent, fontSize: 12, height: 1.4)),
        ],
        const SizedBox(height: 14),
        SizedBox(width: double.infinity, child: OutlinedButton.icon(
          onPressed: _savingAccount || _bankAccounts.length >= 5 ? null : _addBankAccount,
          icon: const Icon(Icons.add_card_rounded),
          label: Text(_savingAccount ? tr('saving') : tr('add_bank_account')),
          style: OutlinedButton.styleFrom(foregroundColor: Colors.orange, side: const BorderSide(color: Colors.orange), padding: const EdgeInsets.symmetric(vertical: 13)),
        )),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasApprovedAccount = _selectedBankAccount != null && _selectedBankAccount!['status'] == 'approved';
    final insufficient = !_balanceLoaded || _balanceError != null || total > currentBalance;
    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0A),
      appBar: AppBar(
        backgroundColor: Colors.orange,
        title: Text('mtn_to_bank_title'.tr(), style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
        iconTheme: const IconThemeData(color: Colors.black), elevation: 0),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(color: const Color(0xFF1D1D1D), borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.orange.withOpacity(.25))),
            child: Row(children: [
              const Icon(Icons.shield_rounded, color: Colors.orange, size: 25),
              const SizedBox(width: 12),
              Expanded(child: Text(tr('wallet_bank_transfer_note'), style: const TextStyle(color: Colors.white70, height: 1.4, fontSize: 12))),
            ])),

          Container(
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
            decoration: BoxDecoration(color: const Color(0xFF1D1D1D), borderRadius: BorderRadius.circular(14)),
            child: Row(children: [
              const Icon(Icons.account_balance_wallet, color: Colors.orange),
              const SizedBox(width: 10),
              Expanded(child: Text(tr('wallet_balance'), style: const TextStyle(color: Colors.white70))),
              Text('${currentBalance.toStringAsFixed(0)} XAF', style: const TextStyle(color: Colors.orange, fontWeight: FontWeight.bold)),
            ]),
          ),
          if (_balanceError != null) Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_balanceError!, style: const TextStyle(color: Colors.redAccent, fontSize: 12))),
          const SizedBox(height: 18),
          _bankAccountSection(),
          const SizedBox(height: 18),
          _sectionTitle(tr('amount_xaf')),
          _buildInput(amountController, tr('amount_xaf'), keyboard: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(9)]),
          if (_balanceLoaded && _balanceError == null && total > currentBalance) Padding(padding: const EdgeInsets.only(top: 4, left: 8),
            child: Text(tr('insufficient_funds'), style: const TextStyle(color: Colors.redAccent, fontSize: 13))),
          _buildInput(noteController, tr('note_optional')),
          const SizedBox(height: 20),
          _summarybank(amount, fee, total),
          const SizedBox(height: 20),
          SizedBox(width: double.infinity, child: ElevatedButton.icon(
            onPressed: (!hasApprovedAccount || _loadingAccounts || insufficient) ? null : () {
              if (_validateFields()) _sendPayment();
            },
            icon: const Icon(Icons.lock_rounded), label: Text(tr('send_to_bank')),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orange, disabledBackgroundColor: Colors.grey.shade800,
              foregroundColor: Colors.black, disabledForegroundColor: Colors.white38,
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
          )),
          const SizedBox(height: 14),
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

Widget _summarybank(double amount, double fee, double total) {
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
      title: const Text('Confirm wallet debit'),
      content: TextField(controller: controller, keyboardType: TextInputType.number,
        obscureText: true, maxLength: 4,
        decoration: const InputDecoration(labelText: '4-digit PIN')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(dialogContext, controller.text), child: const Text('Confirm')),
      ],
    ),
  );
  controller.dispose();
  return pin;
}

Future<void> _sendPayment() async {
  if (user == null) return;
  final amountValue = double.tryParse(amountController.text.trim()) ?? 0;
  final pin = await _askWalletPin();
  if (pin == null || !mounted) return;
  final uuid = _walletRequestId ??= const Uuid().v4();
  _showLoadingDialog();
  try {
    await FirebaseFunctions.instance.httpsCallable('createWalletFundDebit').call({
      'operation': 'bank_transfer',
      'requestId': uuid,
      'pin': pin,
      'amount': amountValue,
      'details': {
        'bankAccountId': _selectedBankAccountId,
        'note': noteController.text.trim(),
      },
    });
    _walletRequestId = null;
    if (mounted) Navigator.of(context, rootNavigator: true).pop();
    if (!mounted) return;
    await showAnimatedFeedbackDialog(context: context, success: true,
      message: tr('transfer_success'),
      onAction: () {
        if (mounted) Navigator.pushReplacement(context,
          MaterialPageRoute(builder: (_) => const WaitingPage()));
      });
  } on FirebaseFunctionsException catch (e) {
    if (mounted) Navigator.of(context, rootNavigator: true).pop();
    if (mounted) _showResultDialog(success: false, message: e.message ?? e.code);
  } catch (e) {
    if (mounted) Navigator.of(context, rootNavigator: true).pop();
    if (mounted) _showResultDialog(success: false, message: e.toString());
  }
}


// Helper function for normalizing phone numbers Fee)
String _normalizePhoneNumber(String raw) {
  var cleaned = raw.replaceAll(RegExp(r'\D'), '');

  if (cleaned.startsWith('237')) {
    cleaned = cleaned.substring(3);
  }

  // Add back country code if missing (237)
  if (!cleaned.startsWith('237')) {
    cleaned = '237$cleaned';
  }

  return cleaned;
}


void _showLoadingDialog() {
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
            tr('transaction_processing'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white),
          ),
        ],
      ),
    ),
  );
}


  void _showResultDialog({required bool success, required String message}) {
    showAnimatedFeedbackDialog(context: context, success: success, message: message);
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

class _bankNumberFormatter extends TextInputFormatter {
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
