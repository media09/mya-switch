import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:mya_switch/widgets/animated_feedback_dialog.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:file_picker/file_picker.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:mya_switch/theme.dart';
import 'bank_transfer_history_page.dart';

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

    // The dialog owns its controllers and disposes them when its route is removed.
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => const _AddBankAccountDialog(),
    );

    if (result == null || !mounted) return;

    setState(() => _savingAccount = true);
    String? uploadedCertificatePath;
    try {
      final localPath = result.remove('certificateLocalPath');
      if (localPath == null || localPath.isEmpty) {
        throw Exception(tr('bank_certificate_required'));
      }
      final certificateFile = File(localPath);
      if (!await certificateFile.exists()) {
        throw Exception(tr('bank_certificate_upload_failed'));
      }
      final fileSize = await certificateFile.length();
      if (fileSize <= 0 || fileSize > 10 * 1024 * 1024) {
        throw Exception(tr('bank_certificate_size_error'));
      }
      final extension = (result['certificateFileName'] ?? '').split('.').last.toLowerCase();
      final contentType = extension == 'pdf' ? 'application/pdf' :
          extension == 'png' ? 'image/png' : 'image/jpeg';
      final uid = user!.uid;
      uploadedCertificatePath = 'users/$uid/bank_account_certificates/${const Uuid().v4()}.$extension';
      await FirebaseStorage.instance.ref(uploadedCertificatePath!).putFile(
        certificateFile,
        SettableMetadata(
          contentType: contentType,
          customMetadata: {'uid': uid, 'documentType': 'bank_account_certificate'},
        ),
      );
      result['certificateStoragePath'] = uploadedCertificatePath!;
      result['certificateContentType'] = contentType;
      result['certificateSize'] = fileSize.toString();
      await FirebaseFunctions.instance.httpsCallable('addBankAccount').call(result);
      await _loadBankAccounts();
      if (mounted) {
        await showAnimatedFeedbackDialog(
          context: context,
          success: true,
          title: tr('bank_account_submitted_title'),
          message: tr('bank_account_submitted_message'),
        );
      }
    } on FirebaseFunctionsException catch (e) {
      if (uploadedCertificatePath != null) {
        try { await FirebaseStorage.instance.ref(uploadedCertificatePath).delete(); } catch (_) {}
      }
      if (mounted) {
        _showResultDialog(
          success: false,
          message: e.message ?? tr('bank_account_save_failed'),
        );
      }
    } catch (error) {
      if (uploadedCertificatePath != null) {
        try { await FirebaseStorage.instance.ref(uploadedCertificatePath).delete(); } catch (_) {}
      }
      if (mounted) {
        _showResultDialog(
          success: false,
          message: error.toString().contains('Exception: ')
              ? error.toString().replaceFirst('Exception: ', '')
              : tr('bank_certificate_upload_failed'),
        );
      }
    } finally {
      if (mounted) setState(() => _savingAccount = false);
    }
  }

  Future<void> _removeBankAccount(Map<String, dynamic> account) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Theme.of(ctx).colorScheme.surface,
        title: Text(tr('remove_bank_account'), style: TextStyle(color: Theme.of(ctx).colorScheme.onSurface)),
        content: Text(tr('remove_bank_account_confirm'), style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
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
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(20), border: Border.all(color: Theme.of(context).dividerColor)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.account_balance_rounded, color: Theme.of(context).colorScheme.primary, size: 25),
          const SizedBox(width: 10),
          Expanded(child: Text(tr('your_bank_accounts'), style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontSize: 17, fontWeight: FontWeight.bold))),
          Text('${_bankAccounts.length}/5', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontWeight: FontWeight.bold)),
          IconButton(
            tooltip: tr('refresh'),
            onPressed: _loadingAccounts ? null : _loadBankAccounts,
            icon: Icon(Icons.refresh_rounded, color: Theme.of(context).colorScheme.primary, size: 20),
          ),
        ]),
        const SizedBox(height: 6),
        Text(tr('bank_accounts_description'), style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12, height: 1.4)),
        const SizedBox(height: 14),
        if (_loadingAccounts)
          const Center(child: Padding(padding: EdgeInsets.all(18), child: CircularProgressIndicator(color: Colors.orange)))
        else if (_bankAccounts.isEmpty)
          Container(width: double.infinity, padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(14)),
            child: Column(children: [
              Icon(Icons.account_balance_outlined, color: Theme.of(context).colorScheme.onSurfaceVariant, size: 34),
              const SizedBox(height: 8),
              Text(tr('no_bank_accounts'), textAlign: TextAlign.center, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
            ]))
        else
          ..._bankAccounts.map((account) {
            final status = (account['status'] ?? 'pending').toString().toLowerCase();
            final selected = _selectedBankAccountId == account['id'];
            final canSelect = status == 'approved';
            final rawNumber = (account['accountNumber'] ?? '').toString();
            final masked = rawNumber.length > 4 ? List.filled(rawNumber.length - 4, '•').join() + rawNumber.substring(rawNumber.length - 4) : rawNumber;
            return InkWell(
              onTap: canSelect ? () => setState(() => _selectedBankAccountId = account['id'] as String) : null,
              borderRadius: BorderRadius.circular(14),
              child: Container(
                margin: const EdgeInsets.only(top: 8), padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: selected ? Theme.of(context).colorScheme.primary.withOpacity(.10) : Theme.of(context).colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: selected ? Theme.of(context).colorScheme.primary : Theme.of(context).dividerColor, width: selected ? 1.4 : 1)),
                child: Row(children: [
                  Icon(selected ? Icons.radio_button_checked : Icons.radio_button_off, color: selected ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.onSurfaceVariant),
                  const SizedBox(width: 10),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text((account['bankName'] ?? '').toString(), style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 3),
                    Text(masked, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, letterSpacing: 1.2)),
                    Text((account['accountHolderName'] ?? '').toString(), style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 11)),
                    if (status == 'rejected' && (account['rejectionReason'] ?? '').toString().isNotEmpty)
                      Text((account['rejectionReason'] ?? '').toString(), style: const TextStyle(color: Colors.redAccent, fontSize: 11)),
                  ])),
                  const SizedBox(width: 8),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    _accountStatus(status),
                    if (!canSelect) IconButton(
                      visualDensity: VisualDensity.compact, tooltip: tr('remove'),
                      onPressed: () => _removeBankAccount(account),
                      icon: Icon(Icons.delete_outline, color: Theme.of(context).colorScheme.onSurfaceVariant, size: 19)),
                  ]),
                ]),
              ),
            );
          }),
        if (approved == 0 && !_loadingAccounts) ...[
          const SizedBox(height: 10),
          Text(tr('bank_account_approval_required'), style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 12, height: 1.4)),
        ],
        const SizedBox(height: 14),
        SizedBox(width: double.infinity, child: OutlinedButton.icon(
          onPressed: _savingAccount || _bankAccounts.length >= 5 ? null : _addBankAccount,
          icon: const Icon(Icons.add_card_rounded),
          label: Text(_savingAccount ? tr('saving') : tr('add_bank_account')),
          style: OutlinedButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.primary, side: BorderSide(color: Theme.of(context).colorScheme.primary), padding: const EdgeInsets.symmetric(vertical: 13)),
        )),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasApprovedAccount = _selectedBankAccount != null && _selectedBankAccount!['status'] == 'approved';
    final insufficient = !_balanceLoaded || _balanceError != null || total > currentBalance;
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: Colors.orange,
        title: Text('mtn_to_bank_title'.tr(), style: TextStyle(color: Theme.of(context).colorScheme.onPrimary, fontWeight: FontWeight.bold)),
        iconTheme: IconThemeData(color: Theme.of(context).colorScheme.onPrimary), elevation: 0),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.orange.withOpacity(.25))),
            child: Row(children: [
              Icon(Icons.shield_rounded, color: Theme.of(context).colorScheme.primary, size: 25),
              const SizedBox(width: 12),
              Expanded(child: Text(tr('wallet_bank_transfer_note'), style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, height: 1.4, fontSize: 12))),
            ])),

          Container(
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
            decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface, borderRadius: BorderRadius.circular(14)),
            child: Row(children: [
              Icon(Icons.account_balance_wallet, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 10),
              Expanded(child: Text(tr('wallet_balance'), style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant))),
              Text('${currentBalance.toStringAsFixed(0)} XAF', style: TextStyle(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.bold)),
            ]),
          ),
          if (_balanceError != null) Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_balanceError!, style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 12))),
          const SizedBox(height: 18),
          _bankAccountSection(),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const BankTransferHistoryPage(),
                ),
              ),
              icon: const Icon(Icons.history_rounded),
              label: Text(tr('bank_transfer_history_button')),
              style: OutlinedButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.primary,
                side: BorderSide(color: Theme.of(context).colorScheme.primary),
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),
          const SizedBox(height: 18),
          _sectionTitle(tr('amount_xaf')),
          _buildInput(amountController, tr('amount_xaf'), keyboard: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(9)]),
          if (_balanceLoaded && _balanceError == null && total > currentBalance) Padding(padding: const EdgeInsets.only(top: 4, left: 8),
            child: Text(tr('insufficient_funds'), style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 13))),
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
              backgroundColor: Theme.of(context).colorScheme.primary, disabledBackgroundColor: Theme.of(context).disabledColor,
              foregroundColor: Theme.of(context).colorScheme.onPrimary, disabledForegroundColor: Theme.of(context).colorScheme.onSurfaceVariant,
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
        style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
        decoration: InputDecoration(
          filled: true,
          fillColor: Theme.of(context).colorScheme.surfaceContainerLow,
          hintText: hint,
          hintStyle: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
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
        style: TextStyle(
          color: Theme.of(context).colorScheme.onSurface,
          fontSize: 16,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

Widget _summarybank(double amount, double fee, double total) {
  final double percentPart = amount * (percentageFee / 100);

  return Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: Theme.of(context).dividerColor),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _summaryRow(tr('summary_amount'), amount),
        _summaryRow(tr('fixed_fee'), fixedFee),
        _summaryRow("${tr('percentage_fee')} (${percentageFee.toStringAsFixed(0)}%)", percentPart),
        Divider(color: Theme.of(context).dividerColor),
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
          Text(label, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
          Text("${value.toStringAsFixed(0)} XAF", style: TextStyle(color: Theme.of(context).colorScheme.primary)),
        ],
      ),
    );
  }








Future<String?> _askWalletPin() {
  // The dialog owns its controller until its route is fully removed.
  // Disposing it immediately after showDialog returns can race the reverse
  // transition and cause a transient Flutter framework error.
  return showDialog<String>(
    context: context,
    builder: (_) => const _WalletPinDialog(),
  );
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
        if (mounted) {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => const BankTransferHistoryPage(),
            ),
          );
        }
      });
  } on FirebaseFunctionsException catch (e) {
    if (mounted) Navigator.of(context, rootNavigator: true).pop();
    if (mounted) _showResultDialog(success: false, message: e.message ?? e.code);
  } catch (e) {
    if (mounted) Navigator.of(context, rootNavigator: true).pop();
    if (mounted) _showResultDialog(success: false, message: e.toString());
  }
}


void _showLoadingDialog() {
  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (_) => AlertDialog(
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(color: Colors.orange),
          const SizedBox(height: 20),
          Text(
            tr('bank_transfer_processing'),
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
  showAnimatedFeedbackDialog(
    context: context,
    success: false,
    title: title,
    message: message,
  );
}


}

/// Self-contained wallet PIN dialog.
///
/// The TextEditingController is disposed with the dialog widget, after the
/// route transition has completed, rather than as soon as showDialog returns.
class _WalletPinDialog extends StatefulWidget {
  const _WalletPinDialog();

  @override
  State<_WalletPinDialog> createState() => _WalletPinDialogState();
}

class _WalletPinDialogState extends State<_WalletPinDialog> {
  final _pinController = TextEditingController();

  @override
  void dispose() {
    _pinController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Confirm wallet debit'),
      content: TextField(
        controller: _pinController,
        keyboardType: TextInputType.number,
        obscureText: true,
        maxLength: 4,
        decoration: const InputDecoration(labelText: '4-digit PIN'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(_pinController.text),
          child: const Text('Confirm'),
        ),
      ],
    );
  }
}

/// Self-contained Add Bank Account dialog.
///
/// Keeping the form controllers inside the dialog prevents the page from
/// disposing them while the dialog's route is still being torn down.
class _AddBankAccountDialog extends StatefulWidget {
  const _AddBankAccountDialog();

  @override
  State<_AddBankAccountDialog> createState() => _AddBankAccountDialogState();
}

class _AddBankAccountDialogState extends State<_AddBankAccountDialog> {
  final _formKey = GlobalKey<FormState>();
  final _numberController = TextEditingController();
  final _holderController = TextEditingController();
  final _phoneController = TextEditingController();

  String _bank = 'ACCESS BANK';
  PlatformFile? _certificateFile;
  bool _pickingCertificate = false;

  Future<void> _pickCertificate() async {
    setState(() => _pickingCertificate = true);
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png'],
        allowMultiple: false,
      );
      if (result != null && result.files.isNotEmpty) {
        final file = result.files.single;
        if (file.path == null) {
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('bank_certificate_upload_failed'))));
        } else if (mounted) {
          setState(() => _certificateFile = file);
        }
      }
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('bank_certificate_upload_failed'))));
    } finally {
      if (mounted) setState(() => _pickingCertificate = false);
    }
  }

  String _normalizePhoneNumber(String input) {
    var number = input.trim().replaceAll(RegExp(r'[^\d+]'), '');

    if (number.startsWith('+237')) return number;
    if (number.startsWith('237')) return '+$number';
    if (number.startsWith('0')) return '+237${number.substring(1)}';
    return '+237$number';
  }

  @override
  void dispose() {
    _numberController.dispose();
    _holderController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_certificateFile?.path == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('bank_certificate_required'))));
      return;
    }

    Navigator.of(context).pop(<String, String>{
      'bankName': _bank,
      'accountNumber': _numberController.text.trim(),
      'accountHolderName': _holderController.text.trim(),
      'phoneNumber': _normalizePhoneNumber(_phoneController.text.trim()),
      'certificateLocalPath': _certificateFile!.path!,
      'certificateFileName': _certificateFile!.name,
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return AlertDialog(
      backgroundColor: colors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      title: Text(
        tr('add_bank_account'),
        style: TextStyle(color: colors.onSurface, fontWeight: FontWeight.bold),
      ),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                value: _bank,
                dropdownColor: colors.surface,
                decoration: InputDecoration(
                  labelText: tr('bank_name'),
                  labelStyle: TextStyle(color: colors.onSurfaceVariant),
                ),
                style: TextStyle(color: colors.onSurface),
                items: const ['ACCESS BANK', 'UBA BANK']
                    .map((value) => DropdownMenuItem<String>(
                          value: value,
                          child: Text(value),
                        ))
                    .toList(),
                onChanged: (value) {
                  if (value != null) setState(() => _bank = value);
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _numberController,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(30),
                ],
                style: TextStyle(color: colors.onSurface),
                decoration: InputDecoration(
                  labelText: tr('bank_number'),
                  labelStyle: TextStyle(color: colors.onSurfaceVariant),
                ),
                validator: (value) =>
                    value == null || !RegExp(r'^[0-9]{6,30}$').hasMatch(value.trim())
                        ? tr('bank_number_invalid')
                        : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _holderController,
                textCapitalization: TextCapitalization.words,
                style: TextStyle(color: colors.onSurface),
                decoration: InputDecoration(
                  labelText: tr('bankholder_name'),
                  labelStyle: TextStyle(color: colors.onSurfaceVariant),
                ),
                validator: (value) =>
                    value == null || value.trim().isEmpty
                        ? tr('bankholder_name_required')
                        : null,
              ),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(tr('bank_certificate_label'), style: TextStyle(color: colors.onSurface, fontWeight: FontWeight.w600)),
              ),
              const SizedBox(height: 6),
              OutlinedButton.icon(
                onPressed: _pickingCertificate ? null : _pickCertificate,
                icon: _pickingCertificate
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : Icon(_certificateFile == null ? Icons.upload_file_rounded : Icons.description_rounded),
                label: Text(_certificateFile?.name ?? tr('bank_certificate_choose')),
                style: OutlinedButton.styleFrom(
                  foregroundColor: colors.primary,
                  minimumSize: const Size(double.infinity, 48),
                  alignment: Alignment.centerLeft,
                ),
              ),
              const SizedBox(height: 4),
              Text(tr('bank_certificate_hint'), style: TextStyle(color: colors.onSurfaceVariant, fontSize: 11)),
              const SizedBox(height: 12),
              TextFormField(
                controller: _phoneController,
                keyboardType: TextInputType.phone,
                style: TextStyle(color: colors.onSurface),
                decoration: InputDecoration(
                  labelText: tr('phone_number'),
                  hintText: '+237 6XX XXX XXX',
                  labelStyle: TextStyle(color: colors.onSurfaceVariant),
                ),
                validator: (value) =>
                    RegExp(r'^\+?237[0-9]{9}$')
                            .hasMatch(_normalizePhoneNumber(value ?? ''))
                        ? null
                        : tr('phone_number_invalid'),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('cancel_btn')),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: colors.primary,
            foregroundColor: colors.onPrimary,
          ),
          onPressed: _submit,
          child: Text(tr('save_bank_account')),
        ),
      ],
    );
  }
}

