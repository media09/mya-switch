import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:uuid/uuid.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'waitingPage_screen.dart';
import 'package:easy_localization/easy_localization.dart';


class MtnToBankTransferPage extends StatefulWidget {
  const MtnToBankTransferPage({super.key});

  @override
  State<MtnToBankTransferPage> createState() => _MtnToBankTransferPageState();
}

class _MtnToBankTransferPageState extends State<MtnToBankTransferPage> {
  final phoneController = TextEditingController();
  final bankNumberController = TextEditingController();
  final nameController = TextEditingController();
  final expiryController = TextEditingController();
  final cvvController = TextEditingController();
  final amountController = TextEditingController();
  final noteController = TextEditingController();

  final List<String> bankTypes = ['Access Prepaid Masdterbank', 'UBA Prepaid VISA bank'];
  String? selectedbank;

  double amount = 0.0;
  double fee = 0.0;
  double total = 0.0;

  String? carrier; // 'MTN' or 'ORANGE'
  String? carrierLogo; // asset path

  User? user;

  @override
  void initState() {
    super.initState();

    user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      // Redirect unauthenticated user (optional)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        Navigator.of(context).pop();
      });
    }

    amountController.addListener(_updateSummary);
    phoneController.addListener(() => _detectCarrier(phoneController.text));
  }

  void _detectCarrier(String number) {
    var cleaned = number.replaceAll(RegExp(r'\D'), '');

    if (cleaned.startsWith('237')) {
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
      fee = amount * 0.05;
      total = amount + fee;
    });
  }

  bool _validateFields() {
    final phone = phoneController.text.trim();
    final bankNum = bankNumberController.text.trim();
    final name = nameController.text.trim();
    final amountText = amountController.text.trim();

    if (user == null) {
      _showSnackBar(tr('login_required'));
      return false;
    }
    if (phone.isEmpty) {
      _showSnackBar(tr('phone_required'));
      return false;
    }
    if (carrier != 'MTN') {
      _showSnackBar(tr('only_mtn_supported'));
      return false;
    }
    if (selectedbank == null) {
      _showSnackBar(tr('select_bank'));
      return false;
    }
    if (bankNum.isEmpty) {
      _showSnackBar(tr('bank_number_required'));
      return false;
    }
    if (name.isEmpty) {
      _showSnackBar(tr('bankholder_name_required'));
      return false;
    }
    if (amountText.isEmpty || double.tryParse(amountText) == null || double.parse(amountText) <= 0) {
      _showSnackBar(tr('enter_valid_amount'));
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
         title: Text('mtn_to_bank_title'.tr(), style: TextStyle(color: Colors.black)),
        iconTheme: const IconThemeData(color: Colors.black),
        elevation: 0,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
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
          _sectionTitle(tr('choose_bank')),
            _buildDropdown(bankTypes, selectedbank, (val) => setState(() => selectedbank = val)),
            _buildInput(
              bankNumberController,
              tr('bank_number'),
              keyboard: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(19),
                _bankNumberFormatter(),
              ],
            ),
          _buildInput(nameController, tr('bankholder_name')),
            _buildInput(amountController, tr('amount_xaf'), keyboard: TextInputType.number),
            _buildInput(noteController, tr('note_optional')),
            const SizedBox(height: 20),
            _summarybank(amount, fee, total),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              onPressed: () {
                if (_validateFields()) {
                  _sendPayment();
                }
              },
              icon: const Icon(Icons.send),
            label: Text(tr('send_to_bank')),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.orange,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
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
        hint: Text('choose_hint'.tr(), style: TextStyle(color: Colors.white60)),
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
        _summaryRow(tr('summary_fee'), fee),
        const Divider(color: Colors.white24),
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
    final number = phoneController.text.trim();
    final amountValue = double.tryParse(amountController.text.trim()) ?? 0;
    final fee = amountValue * 0.05;
    final total = amountValue + fee;

    final uuid = const Uuid().v4();
    final String apiUser = "be72b69c-537e-48aa-a9ec-7a628a507ed8";
    final String apiKey = "f10c3f09e38944d5bcf978cc634244bb";
    final String subscriptionKey = "ace3604e499848009c3bbe52ad16e50d";
    final String basicAuth = base64Encode(utf8.encode('$apiUser:$apiKey'));

    final payload = {
      "amount": total.toStringAsFixed(0),
      "currency": "XAF",
      "externalId": uuid,
      "payer": {
        "partyIdType": "MSISDN",
        "partyId": number,
      },
      "payerMessage": "Thank you for your payment",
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
          "Content-Type": "application/json",
        },
        body: jsonEncode(payload),
      );

      if (payRes.statusCode == 202) {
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
            final statusBody = jsonDecode(statusRes.body);
            final status = statusBody['status'];
            final reason = statusBody['reason'] ?? '';

            if (status == "SUCCESSFUL") {
              success = true;

              await FirebaseFirestore.instance.collection("mtn_payments").doc(uuid).set({
                "transactionId": uuid,
                "user_id": user!.uid,
                "phone": phoneController.text.trim(),
                "bank": selectedbank,
                "bankNumber": bankNumberController.text,
                "bankHolder": nameController.text,
                "amount": amount,
                "fee": fee,
                "total": total,
                "note": noteController.text,
                "status": "pending",
                "timestamp": FieldValue.serverTimestamp(),
              });

              break;
            } else if (status == "FAILED" || status == "REJECTED" || status == "TIMEOUT") {
              failReason = reason;
              break;
            }
          } else if (statusRes.statusCode == 404) {
            // Possibly the payment is not yet available, continue waiting
          } else {
            failReason = "Status API returned HTTP ${statusRes.statusCode}";
            break;
          }
        }

        Navigator.pop(context); // close loading dialog if (success)

        if (success) {
          // Show dialog first
          showDialog(
            context: context,
            barrierDismissible: false,
            builder: (_) => AlertDialog(
              backgroundColor: Colors.black,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: const Icon(Icons.check_circle, color: Colors.green, size: 64),
              content: Text(
tr('transfer_success'),                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18),
              ),
              actions: [
                Center(
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(backgroundColor: Colors.orange, foregroundColor: Colors.black),
                    onPressed: () {
                      if (!mounted) return;
                      Navigator.pop(context); // Close dialog first
                      // Now navigate to waiting page
                      Navigator.pushReplacement(
  context,
  MaterialPageRoute(
    builder: (_) => const WaitingPage(),
  ),
);

                    },
                    child: const Text('OK'),
                  ),
                )
              ],
            ),
          );
        } else {
          _showResultDialog(success: false, message: failReason ?? "Transaction not completed");
        }
      } else {
  Navigator.pop(context);
  _showResultDialog(success: false, message: "${tr('request_failed')} ${payRes.statusCode}");
}
} catch (e) {
  Navigator.pop(context);
  _showResultDialog(success: false, message: e.toString());
}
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
            CircularProgressIndicator(color: Colors.orange),
            SizedBox(height: 20),
            Text(
  tr('processing_transaction'),
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white),
            ),
          ],
        ),
      ),
    );
  }

  void _showResultDialog({required bool success, String? message, String? transactionId}) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        backgroundColor: Colors.black,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Icon(success ? Icons.check_circle : Icons.error, color: success ? Colors.green : Colors.red, size: 64),
        content: Text(
  success ? tr('transfer_success') : '${tr('transfer_failed')}\n\n$message',
  textAlign: TextAlign.center,
  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18),
),

        actions: [
          Center(
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.orange, foregroundColor: Colors.black),
              onPressed: () {
                if (!mounted) return;
                Navigator.pop(context); // Close the dialog first

                if (success && transactionId != null) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    Navigator.pushReplacement(
  context,
  MaterialPageRoute(
    builder: (_) => const WaitingPage(),
  ),
);

                  });
                }
              },
child: Text('ok'.tr()),
            ),
          )
        ],
      ),
    );
  }
}

class _bankNumberFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    var digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length > 16) digits = digits.substring(0, 16);

    final buffer = StringBuffer();
    for (int i = 0; i < digits.length; i++) {
      buffer.write(digits[i]);
      if ((i + 1) % 4 == 0 && i != digits.length - 1) {
        buffer.write('-');
      }
    }

    return TextEditingValue(
      text: buffer.toString(),
      selection: TextSelection.collapsed(offset: buffer.length),
    );
  }
}
