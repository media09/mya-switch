import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:uuid/uuid.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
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
  final phoneController = TextEditingController();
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



  String? carrier; // 'MTN' or 'ORANGE' StreamBuilder()
  String? carrierLogo; // asset path 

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


  // Payment method choice: true = Use MoMo/Orange number, false = Use Fund Account
  bool useMoMoNumber = false;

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
  _fetchTransactionFees(); // <--- added here

  amountController.addListener(_updateSummary);
  phoneController.addListener(() => _detectCarrier(phoneController.text));
}



void _detectCarrier(String input) {
  var cleaned = input.trim();

  cleaned = cleaned.replaceAll(RegExp(r'[^\d+]'), '');

  if (cleaned.startsWith('+237')) {
    cleaned = cleaned.substring(4);
  } else if (cleaned.startsWith('237')) {
    cleaned = cleaned.substring(3);
  }

  final mtnPrefixes = ['67', '651', '652', '653', '654', '680', '681', '682', '683', '684'];
  final orangePrefixes = ['69', '655', '656', '657', '658', '659', '685', '686', '687', '688', '689'];

  bool isMtn = mtnPrefixes.any((prefix) => cleaned.startsWith(prefix));
  bool isOrange = orangePrefixes.any((prefix) => cleaned.startsWith(prefix));

  if (isMtn) {
    setState(() {
      carrier = 'MTN';
      carrierLogo = 'assets/mtn_logo.png';
    });
  } else if (isOrange) {
    setState(() {
      carrier = 'ORANGE';
      carrierLogo = 'assets/orange_logo.png';
    });
  } else {
    setState(() {
      carrier = null;
      carrierLogo = null;
    });
  }
}


void _updateSummary() {
  setState(() {
    amount = double.tryParse(amountController.text) ?? 0;
    fee = fixedFee + (amount * (percentageFee / 100));
    total = amount + fee;
  });
}


bool _validateFields() {
  final phone = phoneController.text.trim();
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
  if (amount < 5000) {
    _showSnackBar(tr('minimum_amount_error')); 
    return false;
  }

  if (useMoMoNumber) {
    if (phone.isEmpty) {
      _showSnackBar(tr('phone_required'));
      return false;
    }
    if (carrier != 'MTN') {
      _showSnackBar(tr('only_mtn_supported'));
      return false;
    }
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
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: Colors.red),
    );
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
            _sectionTitle(tr('payment_method')),


Container(
  height: 50,
  decoration: BoxDecoration(
    borderRadius: BorderRadius.circular(12),
    color: Colors.grey[900],
    border: Border.all(color: Colors.orange, width: 1.5),
  ),
  child: Row(
    children: [
      Expanded(
        child: GestureDetector(
          onTap: null, // 🔒 Disabled
        //  onTap: () => setState(() => useMoMoNumber = true),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              color: useMoMoNumber ? Colors.orange : Colors.transparent,
            ),
            alignment: Alignment.center,
            child: Text(
              tr('use_momo_orange_number'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: useMoMoNumber ? Colors.black : Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
      ),
      Expanded(
        child: GestureDetector(
          onTap: () => setState(() => useMoMoNumber = false),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              color: !useMoMoNumber ? Colors.orange : Colors.transparent,
            ),
            alignment: Alignment.center,
            child: Text(
              tr('use_fund_account'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: !useMoMoNumber ? Colors.black : Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
      ),
    ],
  ),
),


            if (useMoMoNumber) ...[
              _sectionTitle(tr('sender_phone_title')),
              _buildInput(
                phoneController,
                tr('phone_number'),
                keyboard: TextInputType.phone,
                suffixIcon: carrierLogo != null
                    ? Padding(
                        padding: const EdgeInsets.all(8.0),
                        child: Image.asset(carrierLogo!, width: 24, height: 24),
                      )
                    : null,
              ),
            ] else ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: StreamBuilder<DocumentSnapshot>(
                  stream: FirebaseFirestore.instance
                      .collection('users')
                      .doc(user!.uid)
                      .snapshots(),
                  builder: (context, snapshot) {
                    double balance = 0;
                    if (snapshot.hasData && snapshot.data!.exists) {
                      final data = snapshot.data!.data() as Map<String, dynamic>;
                      balance = (data['account_balance'] ?? 0).toDouble();
currentBalance = balance;
                    }
                    return Text(
                      '${tr('available_balance')}: ${balance.toStringAsFixed(0)} XAF',
                      style: const TextStyle(color: Colors.white, fontSize: 16),
                    );
                  },
                ),
              ),
            ],
            _sectionTitle(tr('choose_card')),
            _buildDropdown(cardTypes, selectedCard, (val) => setState(() => selectedCard = val)),
            _buildInput(
              cardNumberController,
              tr('card_number'),
              keyboard: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(12),
                _CardNumberFormatter(),
              ],
            ),
            _buildInput(nameController, tr('cardholder_name')),
Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    _buildInput(amountController, tr('amount_xaf'), keyboard: TextInputType.number),

    if (!useMoMoNumber && total > currentBalance)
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
  onPressed: (!useMoMoNumber && total > currentBalance)
      ? null // disable if insufficient fund
      : () {
          if (_validateFields()) {
            _sendPayment();
          }
        },
  icon: const Icon(Icons.send),
  label: Text(tr('send_to_card')),
  style: ElevatedButton.styleFrom(
    backgroundColor: (!useMoMoNumber && total > currentBalance)
        ? Colors.grey // disabled state _buildInput(amountController,
        : Colors.orange,
    foregroundColor: (!useMoMoNumber && total > currentBalance)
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








Future<void> _sendPayment() async {
  final rawNumber = phoneController.text.trim();
  final normalizedNumber = _normalizePhoneNumber(rawNumber);

  final amountValue = double.tryParse(amountController.text.trim()) ?? 0;
  final feeValue = fixedFee + (amountValue * (percentageFee / 100));
  final totalValue = amountValue + feeValue;

  if (!useMoMoNumber) {
    // Using Fund Account
    final userDoc = FirebaseFirestore.instance.collection('users').doc(user!.uid);
    final docSnap = await userDoc.get();
    final currentBalance = (docSnap.data()?['account_balance'] ?? 0).toDouble();

    if (totalValue > currentBalance) {
      _showSnackBar(tr('insufficient_funds'));
      return;
    }

    _showfundLoadingDialog();

    try {
      await FirebaseFirestore.instance.runTransaction((tx) async {
        final freshSnap = await tx.get(userDoc);
        final freshBalance = (freshSnap.data()?['account_balance'] ?? 0).toDouble();

        if (totalValue > freshBalance) {
          throw Exception(tr('insufficient_funds'));
        }

        tx.update(userDoc, {'account_balance': freshBalance - totalValue});

        final uuid = const Uuid().v4();
       final userData = (await FirebaseFirestore.instance.collection('users').doc(user!.uid).get()).data();
final userFullName = userData?['fullName'] ?? '';

await tx.set(
  FirebaseFirestore.instance.collection("mtn_payments").doc(uuid),
  {
    "transactionId": uuid,
    "user_id": user!.uid,
    "user_name": userFullName,
    "phone": normalizedNumber,
    "card": selectedCard,
    "cardNumber": cardNumberController.text,
    "cardHolder": nameController.text,
    "amount": amountValue,
    "fixed_fee": fixedFee,
    "percentage_fee": percentageFee,
    "fee": feeValue,
    "total": totalValue,
    "note": noteController.text,
    "status": "pending",
    "payment_method": "fund_account",
    "timestamp": FieldValue.serverTimestamp(),
  },
);

// ✅ Then trigger the email
try { await sendMtnPaymentEmail(
  userId: user!.uid,
  userEmail: user?.email,
  fullName: userFullName,
  card: selectedCard,
  cardNumber: cardNumberController.text,
  amount: amountValue,
  fee: feeValue,
  total: totalValue,
  transactionId: uuid,
  paymentMethod: 'fund_account',
  phone: normalizedNumber,
  currency: 'XAF',
  timestamp: DateTime.now(), // or use the timestamp saved earlier
);
} catch (e) {
  print("Failed to send email: $e");
}
      });

      Navigator.pop(context); // close loading

      if (!mounted) return;
      await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => AlertDialog(
          backgroundColor: Colors.black,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Icon(Icons.check_circle, color: Colors.green, size: 64),
          content: Text(
            tr('transfer_success'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18),
          ),
          actions: [
            Center(
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: Colors.orange, foregroundColor: Colors.black),
                onPressed: () {
                  Navigator.pop(context);
                  Navigator.pushReplacement(
                    context,
                    MaterialPageRoute(builder: (_) => const WaitingPage()),
                  );
                },
                child: const Text('OK'),
              ),
            )
          ],
        ),
      );
    } catch (e) {
      Navigator.pop(context);
      _showResultDialog(success: false, message: e.toString());
    }

    return;
  }

  // Use MTN MoMo path
  final uuid = const Uuid().v4();
 final userData = (await FirebaseFirestore.instance.collection('users').doc(user!.uid).get()).data();
final userFullName = userData?['fullName'] ?? '';
  const String apiUser = "be72b69c-537e-48aa-a9ec-7a628a507ed8";
  const String apiKey = "f10c3f09e38944d5bcf978cc634244bb";
  const String subscriptionKey = "ace3604e499848009c3bbe52ad16e50d";
  final String basicAuth = base64Encode(utf8.encode('$apiUser:$apiKey'));

  final payload = {
    "amount": totalValue.toStringAsFixed(0),
    "currency": "XAF",
    "externalId": uuid,
    "payer": {
      "partyIdType": "MSISDN",
      "partyId": normalizedNumber,
    },
    "payerMessage": "Payment to MY AFRIQUE",
    "payeeNote": "Payment to MY AFRIQUE"
  };

  _showLoadingDialog();

  try {
    final tokenRes = await http.post(
      Uri.parse("https://proxy.momoapi.mtn.com/collection/token/"),
      headers: {
        "Authorization": "Basic $basicAuth",
        "Ocp-Apim-Subscription-Key": subscriptionKey,
        "Content-Type": "application/json"
      },
    );

    final token = jsonDecode(tokenRes.body)["access_token"];
    if (token == null) throw Exception("Access token not received");

    final payRes = await http.post(
      Uri.parse("https://proxy.momoapi.mtn.com/collection/v1_0/requesttopay"),
      headers: {
        "Authorization": "Bearer $token",
        "Ocp-Apim-Subscription-Key": subscriptionKey,
        "X-Target-Environment": "mtncameroon",
        "X-Reference-Id": uuid,
        "Content-Type": "application/json"
      },
      body: jsonEncode(payload),
    );

    if (payRes.statusCode != 202) {
      Navigator.pop(context);
      _showResultDialog(success: false, message: '${tr('payment_request_failed')}: ${payRes.statusCode}');
      return;
    }

    final statusUrl = Uri.parse("https://proxy.momoapi.mtn.com/collection/v1_0/requesttopay/$uuid");

    bool success = false;
    String? failReason;

    for (int i = 0; i < 6; i++) {
      await Future.delayed(const Duration(seconds: 5));
      final statusRes = await http.get(
        statusUrl,
        headers: {
          "Authorization": "Bearer $token",
          "Ocp-Apim-Subscription-Key": subscriptionKey,
          "X-Target-Environment": "mtncameroon",
          "X-Reference-Id": uuid,
        },
      );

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
      await FirebaseFirestore.instance.collection("mtn_payments").doc(uuid).set({
        "transactionId": uuid,
        "user_id": user!.uid,
        "phone": normalizedNumber,
        "card": selectedCard,
        "bank": "access",
        "cardNumber": cardNumberController.text,
        "cardHolder": nameController.text,
        "amount": amountValue,
        "fixed_fee": fixedFee,
        "percentage_fee": percentageFee,
        "fee": feeValue,
        "total": totalValue,
        "note": noteController.text,
        "status": "pending",
        "payment_method": "mtn_momo",
        "timestamp": FieldValue.serverTimestamp(),
      });

      // ✅ Then trigger the email
try { await sendMtnPaymentEmail(
  userId: user!.uid,
  userEmail: user?.email,
  fullName: userFullName,
  card: selectedCard,
  cardNumber: cardNumberController.text,
  amount: amountValue,
  fee: feeValue,
  total: totalValue,
  transactionId: uuid,
  paymentMethod: 'fund_account',
  phone: normalizedNumber,
  currency: 'XAF',
  timestamp: DateTime.now(), // or use the timestamp saved earlier
);
} catch (e) {
  print("Failed to send email: $e");
}

      if (!mounted) return;
      await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => AlertDialog(
          backgroundColor: Colors.black,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Icon(Icons.check_circle, color: Colors.green, size: 64),
          content: Text(
            tr('transfer_success'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18),
          ),
          actions: [
            Center(
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: Colors.orange, foregroundColor: Colors.black),
                onPressed: () {
                  Navigator.pop(context);
                  Navigator.pushReplacement(
                    context,
                    MaterialPageRoute(builder: (_) => const WaitingPage()),
                  );
                },
                child: const Text('OK'),
              ),
            )
          ],
        ),
      );
    } else {
      _showResultDialog(success: false, message: failReason ?? tr('payment_failed'));
    }
  } catch (e) {
    Navigator.pop(context);
    _showResultDialog(success: false, message: e.toString());
  }
}


// Helper function for normalizing phone numbers Fee) fund_transaction_processing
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
            tr('fund_transaction_processing1'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white),
          ),
        ],
      ),
    ),
  );
}


  void _showResultDialog({required bool success, required String message}) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: Colors.black,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Icon(
          success ? Icons.check_circle : Icons.error,
          color: success ? Colors.green : Colors.red,
          size: 64,
        ),
        content: Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18),
        ),
        actions: [
          Center(
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.orange, foregroundColor: Colors.black),
              onPressed: () => Navigator.pop(context),
              child: const Text('OK'),
            ),
          )
        ],
      ),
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
