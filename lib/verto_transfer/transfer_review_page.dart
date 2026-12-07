import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:uuid/uuid.dart';

import 'transfer_success_page.dart';
import 'transfer_failed_page.dart';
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

  _amountController =
      TextEditingController(text: widget.sendAmount.toString());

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

  if (widget.isQuickSend) {
    if (_feePercent == null) {
  return;
}

_dynamicFee = amount * _feePercent!;

    // 🔥 FULL conversion BEFORE fee (THIS WAS MISSING)
    _dynamicConvertedBeforeFee = amount * widget.exchangeRate;

    // what user pays
    _dynamicTotal = amount;

    // net after fee
    final netAmount = amount - _dynamicFee;

    // receiver gets AFTER fee
    _dynamicReceiveAmount = netAmount * widget.exchangeRate;
  } else {
    _dynamicFee = widget.fee;
    _dynamicTotal = amount;
    _dynamicReceiveAmount = widget.receiveAmount;

    // 🔥 keep original
    _dynamicConvertedBeforeFee = widget.convertedBeforeFee;
  }

  setState(() {});
}

Future<void> _checkIfUserHasPin() async {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) return;

  try {
    final doc = await FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid)
        .get();

    _hasPin = doc.data()?['pin'] != null;
  } catch (e) {
    _hasPin = false;
  }

  if (mounted) {
    setState(() => _checkingPin = false);
  }
}

Future<void> _loadTransferFee() async {
  try {
    final feeDoc = await FirebaseFirestore.instance
        .collection('fees')
        .doc('FiUJtTbIkhH9GFbMdssD')
        .get();

    if (!feeDoc.exists) {
      throw Exception("fee_doc_not_found");
    }

    final feeData = feeDoc.data()!;
    final feeValue = feeData['money_transfer_fee'];

    if (feeValue == null) {
      throw Exception("fee_not_found");
    }

    final parsedFee =
        double.tryParse(feeValue.toString());

    if (parsedFee == null || parsedFee <= 0) {
      throw Exception("invalid_fee");
    }

    // 🔥 Convert % to decimal
    _feePercent = parsedFee / 100;

    _recalculate();
  } catch (e) {
    print("🔥 FEE ERROR: $e");

    _feePercent = null;
  }

  if (mounted) {
    setState(() => _isFetchingFee = false);
  }
}

Future<bool> _showPinDialog() async {
  final TextEditingController pinController = TextEditingController();
  final user = FirebaseAuth.instance.currentUser;

  if (user == null) return false;

  bool verified = false;

  await showDialog(
    context: context,
    barrierDismissible: false,
    builder: (_) => AlertDialog(
      backgroundColor: Colors.black,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      title: const Text(
        "Enter PIN",
        style: TextStyle(color: Colors.white),
        textAlign: TextAlign.center,
      ),
      content: TextField(
        controller: pinController,
        keyboardType: TextInputType.number,
        obscureText: true,
        maxLength: 4,
        style: const TextStyle(color: Colors.white),
        decoration: const InputDecoration(
          hintText: "****",
          hintStyle: TextStyle(color: Colors.white38),
          counterText: "",
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            Navigator.pop(context);
          },
          child: const Text(
            "Cancel",
            style: TextStyle(color: Colors.white70),
          ),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.orange,
          ),
          onPressed: () async {
            final enteredPin = pinController.text.trim();

            if (enteredPin.length != 4) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text("Enter a valid 4-digit PIN"),
                  backgroundColor: Colors.red,
                ),
              );
              return;
            }

            final doc = await FirebaseFirestore.instance
                .collection('users')
                .doc(user.uid)
                .get();

            final savedPin = doc.data()?['pin'];

            if (savedPin == enteredPin) {
              verified = true;
              Navigator.pop(context);
            } else {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text("Incorrect PIN"),
                  backgroundColor: Colors.red,
                ),
              );
            }
          },
          child: const Text(
            "Confirm",
            style: TextStyle(color: Colors.black),
          ),
        ),
      ],
    ),
  );

  return verified;
}

  Future<void> _processTransfer() async {
    if (_isProcessing) return;

    if (_feePercent == null) {
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(
      content: Text("Transfer fee unavailable"),
      backgroundColor: Colors.red,
    ),
  );
  return;
}

    setState(() => _isProcessing = true);

    final user = FirebaseAuth.instance.currentUser;

if (user == null) {
  setState(() => _isProcessing = false);
  return;
}

    final enteredAmount = widget.isQuickSend
    ? double.tryParse(_amountController.text) ?? 0
    : widget.sendAmount;

if (enteredAmount < 5000) {
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(
      content: Text("Minimum amount is 5000"),
      backgroundColor: Colors.red,
    ),
  );

  setState(() => _isProcessing = false);
  return;
}

    final total = widget.isQuickSend
    ? _dynamicTotal
    : widget.sendAmount;
    final txId = const Uuid().v4();

    final userRef =
        FirebaseFirestore.instance.collection('users').doc(user.uid);

    _showLoading();

    try {
      await FirebaseFirestore.instance.runTransaction((tx) async {
        final snap = await tx.get(userRef);

        if (!snap.exists) {
          throw Exception("user_not_found");
        }

        final balance =
            (snap.data()?['account_balance'] ?? 0).toDouble();

        if (balance < total) {
          throw Exception("insufficient_balance");
        }

        // ✅ Deduct balance safely
        tx.update(userRef, {
          'account_balance': balance - total,
        });

        // ✅ Save SUCCESS transaction
        tx.set(
          FirebaseFirestore.instance.collection('transactions').doc(txId),
          {
            "transactionId": txId,
            "user_id": user.uid,
            "country": widget.country,
            "payout_method": widget.payoutMethod, 
            "send_amount": enteredAmount,
            "full_conversion": widget.isQuickSend
    ? _dynamicConvertedBeforeFee
    : widget.convertedBeforeFee,
            "receive_amount": widget.isQuickSend
    ? _dynamicReceiveAmount
    : widget.receiveAmount,

"fee": widget.isQuickSend
    ? _dynamicFee
    : widget.fee,
            "total": total,
            "exchange_rate": widget.exchangeRate,
            "send_currency": widget.sendCurrency,
            "receive_currency": widget.receiveCurrency,
            "recipient_details": widget.recipientDetails,
            "status": "pending",
            "failure_reason": null,
            "timestamp": FieldValue.serverTimestamp(),
          },
        );
      });

      await _saveRecipient(user.uid);

      Navigator.pop(context);

      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => TransferSuccessPage(
              transactionId: txId,
sendAmount: enteredAmount,
convertedBeforeFee: widget.isQuickSend
    ? _dynamicConvertedBeforeFee
    : widget.convertedBeforeFee,
receiveAmount: widget.isQuickSend
    ? _dynamicReceiveAmount
    : widget.receiveAmount,
  total: total,
  currency: widget.sendCurrency,
  country: widget.country,
  method: widget.payoutMethod,
  recipient: widget.recipientDetails,
          ),
        ),
      );
    } catch (e) {
      Navigator.pop(context);

      String reason = "unknown_error";

      if (e.toString().contains("insufficient_balance")) {
        reason = "insufficient_balance";
      } else if (e.toString().contains("user_not_found")) {
        reason = "user_not_found";
      }

      // ✅ ALWAYS SAVE FAILURE
      await FirebaseFirestore.instance
          .collection('transactions')
          .doc(txId)
          .set({
        "transactionId": txId,
        "user_id": user.uid,
        "country": widget.country,
        "payout_method": widget.payoutMethod,
        "send_amount": enteredAmount,
        "full_conversion": widget.isQuickSend
    ? _dynamicConvertedBeforeFee
    : widget.convertedBeforeFee,
        "receive_amount": widget.isQuickSend
    ? _dynamicReceiveAmount
    : widget.receiveAmount,

"fee": widget.isQuickSend
    ? _dynamicFee
    : widget.fee,
        "total": total,
        "exchange_rate": widget.exchangeRate,
        "send_currency": widget.sendCurrency,
        "receive_currency": widget.receiveCurrency,
        "recipient_details": widget.recipientDetails,
        "status": "failed",
        "failure_reason": reason,
        "timestamp": FieldValue.serverTimestamp(),
      });

      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => TransferFailedPage(
             transactionId: txId,
  reason: reason,
sendAmount: enteredAmount,
convertedBeforeFee: widget.isQuickSend
    ? _dynamicConvertedBeforeFee
    : widget.convertedBeforeFee,
receiveAmount: widget.isQuickSend
    ? _dynamicReceiveAmount
    : widget.receiveAmount,
  total: total,
  currency: widget.sendCurrency,
  country: widget.country,
  method: widget.payoutMethod,
  recipient: widget.recipientDetails,
          ),
        ),
      );
    }

    setState(() => _isProcessing = false);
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
    final double total = widget.isQuickSend
    ? _dynamicTotal
    : widget.sendAmount;
    final displaySend = widget.isQuickSend
    ? (double.tryParse(_amountController.text) ?? 0)
    : widget.sendAmount;

final displayReceive = widget.isQuickSend
    ? _dynamicReceiveAmount
    : widget.receiveAmount;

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
        '${widget.sendAmount} ${widget.sendCurrency}',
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
  widget.isQuickSend
      ? _dynamicConvertedBeforeFee
      : widget.convertedBeforeFee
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
    final verified = await _showPinDialog();

    if (!verified) return;

    await _processTransfer();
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