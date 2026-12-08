import 'dart:convert';
import 'package:mya_switch/widgets/animated_feedback_dialog.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';
import 'package:easy_localization/easy_localization.dart';


class LocalTransferScreen3 extends StatefulWidget {
  const LocalTransferScreen3({super.key});

  @override
  State<LocalTransferScreen3> createState() => _LocalTransferScreen3State();
}

class _LocalTransferScreen3State extends State<LocalTransferScreen3> {
  final TextEditingController _receiverController = TextEditingController();
  final TextEditingController _receiverNameController = TextEditingController();
  final TextEditingController _senderController = TextEditingController();
  final TextEditingController _amountController = TextEditingController();

  String? _receiverCarrier;
  String? _senderCarrier;
  String _title = 'MYA PAY';
  String? _carrierWarning;
  double? momoOmFeePercentage;
double calculatedFee = 0;
double totalWithFee = 0;


@override
void initState() {
  super.initState();
  _checkIfUserIsLoggedIn();
  _receiverController.addListener(_updateCarriersAndTitle);
  _senderController.addListener(_updateCarriersAndTitle);
  _amountController.addListener(_calculateFeeAndTotal);
  _fetchMomoOmFee();
}

void _fetchMomoOmFee() async {
  final doc = await FirebaseFirestore.instance.collection('fees').doc('FiUJtTbIkhH9GFbMdssD').get();
  final feeString = doc.data()?['momo_om'];
  if (feeString != null) {
    setState(() {
      momoOmFeePercentage = double.tryParse(feeString.toString());
    });
  }
}


void _checkIfUserIsLoggedIn() {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Navigator.pushReplacementNamed(context, '/login');
    });
  }
}

  @override
  void dispose() {
    _receiverController.dispose();
    _receiverNameController.dispose();
    _senderController.dispose();
    _amountController.dispose();
    super.dispose();
  }

  void _calculateFeeAndTotal() {
  final amount = double.tryParse(_amountController.text.trim());
  if (amount != null && momoOmFeePercentage != null) {
    final fee = amount * (momoOmFeePercentage! / 100);
    final total = amount + fee;
    setState(() {
      calculatedFee = fee;
      totalWithFee = total;
    });
  } else {
    setState(() {
      calculatedFee = 0;
      totalWithFee = 0;
    });
  }
}


void _updateCarriersAndTitle() {
  String normalize(String number) {
    final digits = number.replaceAll(RegExp(r'\D'), '');
    return digits.startsWith('237') ? digits.substring(3) : digits;
  }

  final receiver = normalize(_receiverController.text);
  final sender = normalize(_senderController.text);

  final List<String> mtnPrefixes = ['67', '651', '652', '653', '654', '680', '681', '682', '683', '684'];
  final List<String> orangePrefixes = ['69', '655', '656', '657', '658', '659', '685', '686', '687', '688', '689'];

  String? rCarrier;
  String? sCarrier;
  String? warning;

  bool isMtnPrefix(String number) => mtnPrefixes.any((prefix) => number.startsWith(prefix));
  bool isOrangePrefix(String number) => orangePrefixes.any((prefix) => number.startsWith(prefix));

  if (receiver.length >= 2) {
    if (isMtnPrefix(receiver)) {
      rCarrier = 'mtn';
    } else if (isOrangePrefix(receiver)) {
      rCarrier = 'orange';
    }
  }

  if (sender.length >= 2) {
    if (isMtnPrefix(sender)) {
      sCarrier = 'mtn';
    } else if (isOrangePrefix(sender)) {
      sCarrier = 'orange';
    }
  }

  String dynamicTitle = 'MYA PAY';
  if (rCarrier != null && sCarrier != null) {
    if (sCarrier == 'mtn' && rCarrier == 'orange') {
      dynamicTitle = 'MoMo → OM';
    } else if (sCarrier == 'orange' && rCarrier == 'mtn') {
      dynamicTitle = 'OM → MoMo';
    } else if (sCarrier == rCarrier && rCarrier == 'mtn') {
      dynamicTitle = 'MoMo → MoMo';
    } else if (sCarrier == rCarrier && rCarrier == 'orange') {
      dynamicTitle = 'OM → OM';
    }
  }

if ((receiver.isNotEmpty && rCarrier == null) || (sender.isNotEmpty && sCarrier == null)) {
  warning = tr('invalid_number_warning');
}


  setState(() {
    _receiverCarrier = rCarrier;
    _senderCarrier = sCarrier;
    _title = dynamicTitle;
    _carrierWarning = warning;
  });
}



  Future<void> _pickContact(TextEditingController controller) async {
    final permission = await FlutterContacts.requestPermission();
    if (!permission) {
      ScaffoldMessenger.of(context).showSnackBar(
         SnackBar(content: Text('contacts_permission_denied'.tr())),
      );
      return;
    }

    final contacts = await FlutterContacts.getContacts(withProperties: true);
    final phoneContacts = contacts.where((c) => c.phones.isNotEmpty).toList();

    if (phoneContacts.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
         SnackBar(content: Text('no_contacts_found'.tr())),
      );
      return;
    }

    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title:  Text('select_contact'.tr()),
          content: SizedBox(
            width: double.maxFinite,
            height: 400,
            child: ListView.builder(
              itemCount: phoneContacts.length,
              itemBuilder: (context, index) {
                final contact = phoneContacts[index];
                final phone = contact.phones.first.number;
                return ListTile(
                  title: Text(contact.displayName),
                  subtitle: Text(phone),
                  onTap: () {
                    Navigator.pop(context);
                    String number = phone.replaceAll(RegExp(r'\D'), '');
                    if (number.startsWith('237')) {
                      number = number.substring(3);
                    }
                    controller.text = number;
                    if (controller == _receiverController) _receiverNameController.text = contact.displayName;
                  },
                );
              },
            ),
          ),
        );
      },
    );
  }

  String normalizeNumber(String input) {
  final digits = input.replaceAll(RegExp(r'\D'), '');
  if (digits.startsWith('237')) {
    return digits.substring(3);
  }
  return digits;
}


Future<void> _initiatePayment() async {
  String normalizeNumber(String number) {
    final digits = number.replaceAll(RegExp(r'\D'), '');
    return digits.startsWith('237') ? digits.substring(3) : digits;
  }

  String formatNumberWithCountryCode(String number) {
    if (!number.startsWith('237')) {
      return '237$number';
    }
    return number;
  }

  final senderRaw = _senderController.text.trim();
  final receiverRaw = _receiverController.text.trim();
  final receiverName = _receiverNameController.text.trim();
  final amount = double.tryParse(_amountController.text.trim());

  if (senderRaw.isEmpty || receiverRaw.isEmpty || receiverName.isEmpty || amount == null || amount <= 0) {
    ScaffoldMessenger.of(context).showSnackBar(
       SnackBar(content: Text("fill_all_fields".tr())),
    );
    return;
  }

  // Normalize numbers (remove non-digit and country code if present)
  final sender = normalizeNumber(senderRaw);
  final receiver = normalizeNumber(receiverRaw);

if (sender == receiver) {
  final confirm = await showDialog<bool>(
    context: context,
    builder: (_) => AlertDialog(
      title: Text('confirm_same_number_title'.tr()),
      content: Text('confirm_same_number_msg'.tr()),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text('cancel_btn'.tr()),
        ),
        ElevatedButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text('yes_proceed_btn'.tr()),
        ),
      ],
    ),
  );

  if (confirm != true) {
    return;
  }
}


  final formattedSender = formatNumberWithCountryCode(sender);
  final formattedReceiver = formatNumberWithCountryCode(receiver);

final List<String> mtnPrefixes = ['67', '651', '652', '653', '654', '680', '681', '682', '683', '684'];
final List<String> orangePrefixes = ['69', '655', '656', '657', '658', '659', '685', '686', '687', '688', '689'];

bool startsWithAny(String number, List<String> prefixes) {
  return prefixes.any((prefix) => number.startsWith(prefix));
}

final isMTN = startsWithAny(sender, mtnPrefixes);
final isOrange = startsWithAny(sender, orangePrefixes);


  if (!isMTN && !isOrange) {
    ScaffoldMessenger.of(context).showSnackBar(
       SnackBar(content: Text("only_supported_carriers".tr())),
    );
    return;
  }

  if (isOrange) {
    ScaffoldMessenger.of(context).showSnackBar(
       SnackBar(content: Text("om_not_supported".tr())),
    );
    return;
  }

if (momoOmFeePercentage == null) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text("Fee info not loaded. Please try again.")),
  );
  return;
}

final double fee = amount * (momoOmFeePercentage! / 100);
final double total = amount + fee;


  final user = FirebaseAuth.instance.currentUser;
  if (user == null) return;

  final userDoc = await FirebaseFirestore.instance.collection("users").doc(user.uid).get();
final userName = userDoc.data()?['fullName'] ?? 'Unknown';

  final uuid = const Uuid().v4();
  const String apiUser = "be72b69c-537e-48aa-a9ec-7a628a507ed8";
  const String apiKey = "f10c3f09e38944d5bcf978cc634244bb";
  const String subscriptionKey = "ace3604e499848009c3bbe52ad16e50d";
  final String basicAuth = base64Encode(utf8.encode('$apiUser:$apiKey'));

  _showLoadingDialog();

  try {
    // 1. Get token
    final tokenRes = await http.post(
      Uri.parse("https://proxy.momoapi.mtn.com/collection/token/"),
      headers: {
        "Authorization": "Basic $basicAuth",
        "Ocp-Apim-Subscription-Key": subscriptionKey,
        "Content-Type": "application/json"
      },
    );

    final token = jsonDecode(tokenRes.body)["access_token"];
    if (token == null) throw Exception("No token returned");

    // 2. Request to pay
    final payload = {
      "amount": total.toStringAsFixed(0),
      "currency": "XAF",
      "externalId": uuid,
      "payer": {
        "partyIdType": "MSISDN",
        "partyId": formattedSender,  // Use formatted sender with country code
      },
      "payerMessage": "Local Transfer",
      "payeeNote": "Transfer via MYA"
    };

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

    if (payRes.statusCode != 202) {
      Navigator.pop(context); // Close loading
      _showResultDialog(
        success: false,
        message: "Payment request failed: ${payRes.statusCode}",
      );
      return;
    }

    // Save initial pending transaction with formatted numbers
    await FirebaseFirestore.instance.collection("buy_unit").doc(uuid).set({
      "user_id": user.uid,
      "user_name": userName,
      "sender_name": userName,
      "receiver_name": receiverName,
      "sender": formattedSender,
      "receiver": formattedReceiver,
      "amount": amount,
      "fee": fee,
      "total": total,
      "timestamp": FieldValue.serverTimestamp(),
      "status": "pending",
      "transactionId": uuid,
    });

    // 3. Poll for payment status
    bool paymentSuccess = false;
    String failReason = 'Payment failed or timed out.';

    for (int i = 0; i < 6; i++) {
      await Future.delayed(const Duration(seconds: 5));

      final statusRes = await http.get(
        Uri.parse("https://proxy.momoapi.mtn.com/collection/v1_0/requesttopay/$uuid"),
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
          paymentSuccess = true;
          await FirebaseFirestore.instance.collection("buy_unit").doc(uuid).update({
            "status": "successful",
            "updatedAt": FieldValue.serverTimestamp(),
          });
          break;
        } else if (status == "FAILED" || status == "REJECTED") {
          failReason = reason.isNotEmpty ? reason : failReason;
          await FirebaseFirestore.instance.collection("buy_unit").doc(uuid).update({
            "status": "failed",
            "updatedAt": FieldValue.serverTimestamp(),
          });
          break;
        }
      }
    }

    Navigator.pop(context); // Close loading dialog FIUJtTbIkhH9GFbMdssD

    _showResultDialog(
      success: paymentSuccess,
      message: paymentSuccess ? "Payment successful!" : failReason,
    );
  } catch (e) {
    if (mounted) Navigator.pop(context);
    _showResultDialog(success: false, message: e.toString());
  }
}




  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;

    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.tertiary,
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.primary,
        elevation: 0,
        title: Text(
          _title,
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
        systemOverlayStyle: SystemUiOverlayStyle.light,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildInfoCard(),
            const SizedBox(height: 24),
             Text('receiver_number'.tr(), style: TextStyle(fontWeight: FontWeight.w500, color: Colors.white)),
            const SizedBox(height: 8),
            TextField(
              controller: _receiverController,
              keyboardType: TextInputType.number,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                hintText: 'enter_receiver_hint'.tr(),
                hintStyle: const TextStyle(color: Colors.white54),
                prefixIcon: IconButton(
                  icon: Icon(Icons.add, color: Theme.of(context).colorScheme.primary),
                  onPressed: () => _pickContact(_receiverController),
                ),
                suffixIcon: _buildCarrierIcon(_receiverCarrier),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              ),
            ),
            const SizedBox(height: 16),
            const SizedBox(height: 12),
            Text('receiver_name'.tr(), style: const TextStyle(fontWeight: FontWeight.w500, color: Colors.white)),
            const SizedBox(height: 8),
            TextField(
              controller: _receiverNameController,
              textCapitalization: TextCapitalization.words,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                hintText: 'enter_receiver_name'.tr(),
                hintStyle: const TextStyle(color: Colors.white54),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              ),
            ),
            const SizedBox(height: 16),
            Text('sender_number'.tr(), style: TextStyle(fontWeight: FontWeight.w500, color: Colors.white)),
            const SizedBox(height: 8),
            TextField(
              controller: _senderController,
              keyboardType: TextInputType.number,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                hintText: 'enter_sender_hint'.tr(),
                hintStyle: const TextStyle(color: Colors.white54),
                prefixIcon: IconButton(
                  icon: Icon(Icons.add, color: Theme.of(context).colorScheme.primary),
                  onPressed: () => _pickContact(_senderController),
                ),
                suffixIcon: _buildCarrierIcon(_senderCarrier),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              ),
            ),
            if (_carrierWarning != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _carrierWarning!,
                  style: const TextStyle(color: Colors.red, fontSize: 13),
                ),
              ),
            const SizedBox(height: 24),
             Text('amount_label1'.tr(), style: TextStyle(fontWeight: FontWeight.w500, color: Colors.white)),
            const SizedBox(height: 8),
            TextField(
              controller: _amountController,
              keyboardType: TextInputType.number,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                hintText: 'amount_hint'.tr(),
                hintStyle: const TextStyle(color: Colors.white54),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              ),
            ),

            if (momoOmFeePercentage != null && calculatedFee > 0) ...[
  const SizedBox(height: 12),
  Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Text('fee_label'.tr(), style: TextStyle(color: Colors.white70)),
      Text('${calculatedFee.toStringAsFixed(0)} XAF', style: TextStyle(color: Colors.white)),
    ],
  ),
  const SizedBox(height: 6),
  Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Text('total_label'.tr(), style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
      Text('${totalWithFee.toStringAsFixed(0)} XAF', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
    ],
  ),
],

            const SizedBox(height: 24),
            Center(
              child: SizedBox(
                width: screenWidth * 0.6,
                height: 50,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.primary,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _initiatePayment,
                  child: Text('next_btn'.tr(), style: TextStyle(fontSize: 18)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCarrierIcon(String? carrier) {
    if (carrier == 'mtn') {
      return Padding(
        padding: const EdgeInsets.all(8.0),
        child: Image.asset('assets/mtn_logo.png', width: 30, height: 30),
      );
    } else if (carrier == 'orange') {
      return Padding(
        padding: const EdgeInsets.all(8.0),
        child: Image.asset('assets/orange_logo.png', width: 30, height: 30),
      );
    } else {
      return const SizedBox.shrink();
    }
  }

  Widget _buildInfoCard() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.grey.shade100,
        border: Border(left: BorderSide(color: Theme.of(context).colorScheme.primary, width: 4)),
      ),
      child: Row(
        children:  [
          Icon(Icons.attach_money, size: 30),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('transfer_title0'.tr(), style: TextStyle(fontWeight: FontWeight.bold)),
                Text('transfer_subtitle0'.tr(), style: TextStyle(fontSize: 13)),
              ],
            ),
          ),
        ],
      ),
    );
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
        children:  [
          CircularProgressIndicator(color: Colors.orange),
          SizedBox(height: 20),
          Text('processing_msg'.tr(),
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white),
          ),
        ],
      ),
    ),
  );
}

void _showResultDialog({required bool success, required String message}) {
  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (_) => AlertDialog(
      backgroundColor: Colors.black,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Icon(
        success ? Icons.check_circle : Icons.error,
        color: success ? Colors.green : Colors.red,
        size: 64,
      ),
      content: Text(
        success ? '$message 🎉' : 'Payment Failed ❌\n\n$message',
        textAlign: TextAlign.center,
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.bold,
          fontSize: 18,
        ),
      ),
      actions: [
        Center(
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orange,
              foregroundColor: Colors.black,
            ),
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ),
      ],
    ),
  );
}

}
// only_supported_carriers