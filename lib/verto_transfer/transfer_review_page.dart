import 'package:flutter/material.dart';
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
      title: const Text("Confirm transfer PIN", textAlign: TextAlign.center),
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
          child: const Text("Cancel"),
        ),
        ElevatedButton(
          onPressed: () {
            final value = pinController.text.trim();
            if (!RegExp(r'^\d{4}$').hasMatch(value)) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text("Enter your 4-digit PIN")),
              );
              return;
            }
            enteredPin = value;
            Navigator.pop(dialogContext);
          },
          child: const Text("Confirm"),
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
        const SnackBar(
          content: Text("Enter a valid amount of at least 5,000 XAF."),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    if (_feePercent == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Transfer fee unavailable."), backgroundColor: Colors.red),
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
            content: Text(e.message ?? "Transfer could not be completed (${e.code})."),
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
          const SnackBar(
            content: Text("Unable to confirm the transfer. Please retry without changing the amount."),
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
      builder: (_) => const AlertDialog(
        backgroundColor: Colors.black,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: Colors.orange),
            SizedBox(height: 20),
            Text("Processing transaction...",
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

    return Scaffold(
      backgroundColor: darkBg,
      appBar: AppBar(
        title: const Text('Review Transfer'),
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
                  const Text('Transfer Summary',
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
                    'To: ${widget.country}',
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
            const Text('Amount to send',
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
    hintText: "Enter amount",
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
        'Amount to send',
        '${displaySend} ${widget.sendCurrency}',
      ),
                  _reviewRow(
  'Exchange rate',
  '1 ${widget.sendCurrency} = ${widget.exchangeRate.toStringAsFixed(5)} ${widget.receiveCurrency}',
),
                  _reviewRow(
  'Transfer fee',
  '${format2NoRound(_dynamicFee)} ${widget.sendCurrency}',
),
                  const Divider(color: Colors.white24, height: 24),
                  _reviewRow(
  'Total you pay',
  '${format2NoRound(total)} ${widget.sendCurrency}',
  bold: true,
),
                  _reviewRow(
  'Full conversion',
  '${format2NoRound(
  _dynamicConvertedBeforeFee
)} ${widget.receiveCurrency}',
  bold: true,
  highlight: true,
),

  _reviewRow(
  'Recipient gets',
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
                  const Text('Recipient Details',
                      style: TextStyle(color: Colors.white70, fontSize: 14)),
                  const SizedBox(height: 12),

                  ...widget.recipientDetails.entries.map((entry) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(entry.key,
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
                    'Payout Method: ${_formatMethod(widget.payoutMethod)}',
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
        "Set up a PIN code before you can make a transfer",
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
          "Set PIN",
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
                  'Confirm & Send',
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
                'Transfers are typically delivered within 1–24 hours.',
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


// final user = FirebaseAuth.instance.currentUser;
// if (user == null) return;).hasMatch(value)) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text("Enter your 4-digit PIN")),
              );
              return;
            }
            enteredPin = value;
            Navigator.pop(dialogContext);
          },
          child: const Text("Confirm"),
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
        const SnackBar(
          content: Text("Enter a valid amount of at least 5,000 XAF."),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    if (_feePercent == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Transfer fee unavailable."), backgroundColor: Colors.red),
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
            content: Text(e.message ?? "Transfer could not be completed (${e.code})."),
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
          const SnackBar(
            content: Text("Unable to confirm the transfer. Please retry without changing the amount."),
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
      builder: (_) => const AlertDialog(
        backgroundColor: Colors.black,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: Colors.orange),
            SizedBox(height: 20),
            Text("Processing transaction...",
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
        title: const Text('Review Transfer'),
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
                  const Text('Transfer Summary',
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
                    'To: ${widget.country}',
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
            const Text('Amount to send',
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
    hintText: "Enter amount",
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
        'Amount to send',
        '${displaySend} ${widget.sendCurrency}',
      ),
                  _reviewRow(
  'Exchange rate',
  '1 ${widget.sendCurrency} = ${widget.exchangeRate.toStringAsFixed(5)} ${widget.receiveCurrency}',
),
                  _reviewRow(
  'Transfer fee',
  '${format2NoRound(_dynamicFee)} ${widget.sendCurrency}',
),
                  const Divider(color: Colors.white24, height: 24),
                  _reviewRow(
  'Total you pay',
  '${format2NoRound(total)} ${widget.sendCurrency}',
  bold: true,
),
                  _reviewRow(
  'Full conversion',
  '${format2NoRound(
  _dynamicConvertedBeforeFee
)} ${widget.receiveCurrency}',
  bold: true,
  highlight: true,
),

  _reviewRow(
  'Recipient gets',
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
                  const Text('Recipient Details',
                      style: TextStyle(color: Colors.white70, fontSize: 14)),
                  const SizedBox(height: 12),

                  ...widget.recipientDetails.entries.map((entry) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(entry.key,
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
                    'Payout Method: ${_formatMethod(widget.payoutMethod)}',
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
        "Set up a PIN code before you can make a transfer",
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
          "Set PIN",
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
        (widget.isQuickSend && displaySend < 5000))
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
                  'Confirm & Send',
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
                'Transfers are typically delivered within 1–24 hours.',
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
        return 'Bank Transfer';
      case 'momo':
        return 'Mobile Money';
      case 'wallet':
        return 'Wallet / Crypto';
      default:
        return method.toUpperCase();
    }
  }
}


// final user = FirebaseAuth.instance.currentUser;
// if (user == null) return;