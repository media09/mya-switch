import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:uuid/uuid.dart';

import 'transfer_success_page.dart';
import 'package:flutter/services.dart';
import 'package:mya_switch/user_data/updatepinpage.dart';

class TransferReviewPage extends StatefulWidget {
  final String country;
  final String payoutMethod;
  final double sendAmount;
  final String sendCurrency;
  final String receiveCurrency;
  final double exchangeRate;
  final double fee;
  final double receiveAmount;
  final double convertedBeforeFee;
  final Map<String, String> recipientDetails;
  final bool isQuickSend;

  const TransferReviewPage({
    super.key,
    required this.country,
    required this.payoutMethod,
    required this.sendAmount,
    required this.sendCurrency,
    required this.receiveCurrency,
    required this.exchangeRate,
    required this.fee,
    required this.recipientDetails,
    required this.receiveAmount,
    required this.convertedBeforeFee,
    this.isQuickSend = false,
  });

  @override
  State<TransferReviewPage> createState() => _TransferReviewPageState();
}

class _TransferReviewPageState extends State<TransferReviewPage> {
  bool _isProcessing = false;
  String? _requestId;

  late TextEditingController _amountController;

double _dynamicFee = 0;
double _dynamicReceiveAmount = 0;
double _dynamicTotal = 0;
double _dynamicConvertedBeforeFee = 0;
bool _hasPin = false;
bool _checkingPin = true;
double? _feePercent;
bool _isFetchingFee = true;

@override
void initState() {
  super.initState();
  _checkIfUserHasPin();

  _amountController = TextEditingController(
    text: widget.isQuickSend ? '' : widget.sendAmount.toStringAsFixed(0),
  );

  _loadTransferFee();
}

@override
void dispose() {
  _amountController.dispose();
  super.dispose();
}

String format2NoRound(double value) {
  final str = value.toStringAsFixed(10); // ensure enough precision
  final parts = str.split('.');

  if (parts.length < 2) return value.toString();

  final decimals = parts[1].substring(0, 2); // cut, not round
  return '${parts[0]}.$decimals';
}

void _recalculate() {
  final amount = double.tryParse(_amountController.text) ?? 0;
  if (_feePercent == null || !amount.isFinite || amount <= 0) {
    _dynamicFee = 0;
    _dynamicTotal = 0;
    _dynamicConvertedBeforeFee = 0;
    _dynamicReceiveAmount = 0;
  } else {
    final roundDown2 = (double value) => (value * 100).floor() / 100;
    _dynamicFee = (amount * _feePercent!).floorToDouble();
    _dynamicTotal = amount;
    _dynamicConvertedBeforeFee = roundDown2(amount * widget.exchangeRate);
    _dynamicReceiveAmount =
        roundDown2((amount - _dynamicFee) * widget.exchangeRate);
  }
  if (mounted) setState(() {});
}

Future<void> _checkIfUserHasPin() async {
  try {
    final result = await FirebaseFunctions.instance
        .httpsCallable('getWithdrawalPinStatus')
        .call();
    final data = Map<String, dynamic>.from(result.data as Map);
    _hasPin = data['hasPin'] == true;
  } catch (e) {
    _hasPin = false;
    debugPrint('Verto PIN status unavailable: $e');
  }

  if (mounted) setState(() => _checkingPin = false);
}

Future<void> _loadTransferFee() async {
  try {
    final feeDoc = await FirebaseFirestore.instance
        .collection('fees')
        .doc('FiUJtTbIkhH9GFbMdssD')
        .get();
    final feeValue = feeDoc.data()?['money_transfer_fee'];
    final parsedFee = feeValue == null ? null : double.tryParse(feeValue.toString());
    if (!feeDoc.exists || parsedFee == null ||
        !parsedFee.isFinite || parsedFee < 0 || parsedFee >= 100) {
      throw Exception("invalid_transfer_fee");
    }
    _feePercent = parsedFee / 100;
    _recalculate();
  } catch (e) {
    debugPrint("Verto fee unavailable: $e");
    _feePercent = null;
  }

  if (mounted) setState(() => _isFetchingFee = false);
}

Future<String?> _showPinDialog() async {
  final pinController = TextEditingController();
  String? enteredPin;

  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text('confirm_transfer_pin'.tr(), textAlign: TextAlign.center),
      content: TextField(
        controller: pinController,
        keyboardType: TextInputType.number,
        obscureText: true,
        maxLength: 4,
        autofocus: true,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: const InputDecoration(
          hintText: "••••",
          counterText: "",
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: Text('cancel'.tr()),
        ),
        ElevatedButton(
          onPressed: () {
            final value = pinController.text.trim();
            if (!RegExp(r'^\d{4}$').hasMatch(value)) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('enter_four_digit_pin'.tr())), 
              );
              return;
            }
            enteredPin = value;
            Navigator.pop(dialogContext);
          },
          child: Text('confirm'.tr()),
        ),
      ],
    ),
  );

  pinController.dispose();
  return enteredPin;
}

  Future<void> _processTransfer(String pin) async {
    if (_isProcessing) return;

    final enteredAmount = widget.isQuickSend
        ? (double.tryParse(_amountController.text.trim()) ?? 0)
        : widget.sendAmount;
    if (!enteredAmount.isFinite || enteredAmount < 5000 ||
        enteredAmount > 100000000 || enteredAmount != enteredAmount.roundToDouble()) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('enter_valid_transfer_amount'.tr()),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    if (_feePercent == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('transfer_fee_unavailable'.tr()), backgroundColor: Colors.red),
      );
      return;
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    _requestId ??= const Uuid().v4();
    final requestId = _requestId!;
    setState(() => _isProcessing = true);
    _showLoading();
    var loadingVisible = true;

    try {
      final response = await FirebaseFunctions.instance
          .httpsCallable('createVertoTransfer')
          .call({
        'pin': pin,
        'requestId': requestId,
        'amount': enteredAmount.round(),
        'country': widget.country,
        'payoutMethod': widget.payoutMethod,
        'recipientDetails': widget.recipientDetails,
      });
      final result = Map<String, dynamic>.from(response.data as Map);
      final transactionId = (result['transactionId'] ?? requestId).toString();
      final sendAmount = (result['sendAmount'] as num?)?.toDouble() ?? enteredAmount;
      final total = (result['total'] as num?)?.toDouble() ?? sendAmount;
      final fullConversion =
          (result['fullConversion'] as num?)?.toDouble() ?? _dynamicConvertedBeforeFee;
      final receiveAmount =
          (result['receiveAmount'] as num?)?.toDouble() ?? _dynamicReceiveAmount;
      final receiveCurrency =
          (result['receiveCurrency'] ?? widget.receiveCurrency).toString();
      final transferStatus = (result['status'] ?? 'pending').toString().toLowerCase();

      if (loadingVisible && mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        loadingVisible = false;
      }

      // A shortcut failure must never undo or misreport a transfer already committed by the server.
      try {
        await _saveRecipient(user.uid);
      } catch (e) {
        debugPrint('Verto recipient shortcut could not be saved: $e');
      }

      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => TransferSuccessPage(
            transactionId: transactionId,
            sendAmount: sendAmount,
            fee: (result['fee'] as num?)?.toDouble() ?? _dynamicFee,
            status: transferStatus,
            refunded: result['refunded'] == true,
            convertedBeforeFee: fullConversion,
            receiveAmount: receiveAmount,
            total: total,
            currency: widget.sendCurrency,
            receiveCurrency: receiveCurrency,
            country: widget.country,
            method: widget.payoutMethod,
            recipient: widget.recipientDetails,
          ),
        ),
      );
    } on FirebaseFunctionsException catch (e) {
      if (loadingVisible && mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        loadingVisible = false;
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.message ?? 'transfer_failed_code'.tr(namedArgs: {'code': e.code})), 
            backgroundColor: Colors.red,
            duration: const Duration(seconds: 5),
          ),
        );
      }
    } catch (e) {
      if (loadingVisible && mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        loadingVisible = false;
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('unable_confirm_transfer_retry'.tr()),
            backgroundColor: Colors.red,
            duration: Duration(seconds: 5),
          ),
        );
      }
      debugPrint('Verto transfer submission error: $e');
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  String _recipientFieldLabel(String field) {
    switch (field) {
      case 'Bank Name': return 'bank_name'.tr();
      case 'Account Number': return 'account_number'.tr();
      case 'Beneficiary Name': return 'beneficiary_name'.tr();
      case 'Provider': return 'provider'.tr();
      case 'Phone Number': return 'phone_number_label'.tr();
      case 'Wallet ID': return 'wallet_id'.tr();
      case 'Wallet Address': return 'wallet_address'.tr();
      case 'Network': return 'network'.tr();
      default: return field;
    }
  }

  Future<void> _saveRecipient(String uid) async {
    final recipientsRef =
        FirebaseFirestore.instance.collection('recipients');

    final query = await recipientsRef
        .where('user_id', isEqualTo: uid)
        .where('details', isEqualTo: widget.recipientDetails)
        .limit(1)
        .get();

    if (query.docs.isNotEmpty) {
      final doc = query.docs.first;
      await doc.reference.update({
        "last_used": FieldValue.serverTimestamp(),
        "usage_count": FieldValue.increment(1),
      });
    } else {
      await recipientsRef.add({
        "user_id": uid,
        "country": widget.country,
        "payout_method": widget.payoutMethod,
        "details": widget.recipientDetails,
        "last_used": FieldValue.serverTimestamp(),
        "usage_count": 1,
      });
    }
  }

  void _showLoading() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        backgroundColor: Colors.black,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: Colors.orange),
            SizedBox(height: 20),
            Text('processing_transaction'.tr(),
                style: TextStyle(color: Colors.white)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final Color darkBg = const Color(0xFF0F0F10);
    final Color accentOrange = const Color(0xFFFF7A00);
    final double total = _dynamicTotal;
    final displaySend = double.tryParse(_amountController.text) ?? 0;
    final displayReceive = _dynamicReceiveAmount;

    return Scaffold(
      backgroundColor: darkBg,
      appBar: AppBar(
        title: Text('transfer_review'.tr()),
        backgroundColor: darkBg,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: _isFetchingFee || _feePercent == null
    ? const Center(
        child: CircularProgressIndicator(
          color: Colors.orange,
        ),
      )
    : SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ✅ EVERYTHING BELOW IS YOUR ORIGINAL UI (UNCHANGED)

            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF1E1E1F),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('transfer_summary'.tr(),
                      style: TextStyle(color: Colors.white70, fontSize: 14)),
                  const SizedBox(height: 12),
                  Text(
                    '${format2NoRound(displaySend)} ${widget.sendCurrency} → ${format2NoRound(displayReceive)} ${widget.receiveCurrency}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'to_country'.tr(namedArgs: {'country': widget.country}),
                    style: const TextStyle(color: Colors.white70),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 24),

            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF1E1E1F),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                children: [
                  widget.isQuickSend
    ? Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('amount_to_send'.tr(),
                style: TextStyle(color: Colors.white70)),
            SizedBox(
              width: 200,
              child: 
             TextField(
  controller: _amountController,
  keyboardType: TextInputType.number,
  inputFormatters: [
    FilteringTextInputFormatter.digitsOnly,
  ],
  style: const TextStyle(
    color: Colors.white,
    fontSize: 18,
    fontWeight: FontWeight.bold,
  ),
  decoration: InputDecoration(
    hintText: 'enter_amount'.tr(),
    hintStyle: const TextStyle(
      color: Colors.white38,
      fontSize: 16,
    ),

    filled: true,
    fillColor: Colors.black26,

    prefixIcon: const Icon(
      Icons.edit,
      color: Colors.orange,
    ),

    suffixText: widget.sendCurrency,
    suffixStyle: const TextStyle(
      color: Colors.orange,
      fontWeight: FontWeight.bold,
    ),

    contentPadding: const EdgeInsets.symmetric(
      horizontal: 14,
      vertical: 16,
    ),

    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(
        color: Colors.orange,
        width: 1.5,
      ),
    ),

    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(
        color: Colors.orange,
        width: 2,
      ),
    ),
  ),
  onChanged: (_) => _recalculate(),
),
            ),
          ],
        ),
      )
      
    : _reviewRow(
        'amount_to_send'.tr(),
        '${displaySend} ${widget.sendCurrency}',
      ),
                  _reviewRow(
  'exchange_rate'.tr(),
  '1 ${widget.sendCurrency} = ${widget.exchangeRate.toStringAsFixed(5)} ${widget.receiveCurrency}',
),
                  _reviewRow(
  'transfer_fee'.tr(),
  '${format2NoRound(_dynamicFee)} ${widget.sendCurrency}',
),
                  const Divider(color: Colors.white24, height: 24),
                  _reviewRow(
  'total_you_pay'.tr(),
  '${format2NoRound(total)} ${widget.sendCurrency}',
  bold: true,
),
                  _reviewRow(
  'full_conversion'.tr(),
  '${format2NoRound(
  _dynamicConvertedBeforeFee
)} ${widget.receiveCurrency}',
  bold: true,
  highlight: true,
),

  _reviewRow(
  'recipient_gets'.tr(),
  '${format2NoRound(_dynamicReceiveAmount)} ${widget.receiveCurrency}',
  bold: true,
  highlight: true,
  color: accentOrange,
),
                ],
              ),
            ),

          

            const SizedBox(height: 24),

            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF1E1E1F),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('recipient_details_title'.tr(),
                      style: TextStyle(color: Colors.white70, fontSize: 14)),
                  const SizedBox(height: 12),

                  ...widget.recipientDetails.entries.map((entry) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(_recipientFieldLabel(entry.key),
                                style:
                                    const TextStyle(color: Colors.white54)),
                            Flexible(
                              child: Text(
                                entry.value,
                                textAlign: TextAlign.end,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      )),

                  const SizedBox(height: 12),

                  Text(
                    'payout_method'.tr() + ': ${_formatMethod(widget.payoutMethod)}',
                    style: TextStyle(color: accentOrange),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 40),

            if (_checkingPin)
  const Center(
    child: CircularProgressIndicator(color: Colors.orange),
  )
else if (!_hasPin)
  Column(
    children: [
      const Text(
        'set_up_pin_before_transfer'.tr(),
        textAlign: TextAlign.center,
        style: TextStyle(color: Colors.redAccent),
      ),
      const SizedBox(height: 12),
      ElevatedButton(
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.orange,
        ),
        onPressed: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => const UpdatePinPage(),
            ),
          ).then((_) {
            _checkIfUserHasPin(); // refresh after coming back
          });
        },
        child: const Text(
          'set_pin'.tr(),
          style: TextStyle(color: Colors.black),
        ),
      ),
      const SizedBox(height: 20),
    ],
  ),

            SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton(
                onPressed: (_checkingPin ||
        !_hasPin ||
        _isProcessing ||
        (widget.isQuickSend && (displaySend < 5000 || displaySend > 100000000)))
    ? null
    : () async {
    final pin = await _showPinDialog();

    if (pin == null) return;

    await _processTransfer(pin);
  },
                style: ElevatedButton.styleFrom(
                  backgroundColor:
                      _isProcessing ? Colors.grey : accentOrange,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text(
                  'confirm_and_send'.tr(),
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),

            const SizedBox(height: 16),

            const Center(
              child: Text(
                'delivery_estimate'.tr(), 
                style: TextStyle(color: Colors.white54, fontSize: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _reviewRow(String label, String value,
      {bool bold = false, bool highlight = false, Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style: const TextStyle(color: Colors.white70, fontSize: 14)),
          Text(
            value,
            style: TextStyle(
              color: color ?? (highlight ? Colors.orangeAccent : Colors.white),
              fontWeight: bold ? FontWeight.bold : FontWeight.normal,
              fontSize: 14,
            ),
          ),
        ],
      ),
    );
  }

  String _formatMethod(String method) {
    switch (method) {
      case 'bank':
      case 'bank_transfer':
        return 'Bank Transfer';
      case 'momo':
      case 'mobile_money':
      case 'mtn_momo':
        return 'Mobile Money';
      case 'om':
      case 'orange_money':
        return 'Orange Money';
      case 'wallet':
        return 'Wallet / Crypto';
      default:
        return method.toUpperCase();
    }
  }
}
