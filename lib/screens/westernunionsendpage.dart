import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';
import 'package:easy_localization/easy_localization.dart';
import 'waitingPage_screen.dart';
import 'package:mya_switch/email_template/wu_send_template.dart';


class WesternUnionSendPage extends StatefulWidget {
  const WesternUnionSendPage({super.key});

  @override
  State<WesternUnionSendPage> createState() => _WesternUnionSendPageState();
}

class _WesternUnionSendPageState extends State<WesternUnionSendPage> {
  final _formKey = GlobalKey<FormState>();
  final User? user = FirebaseAuth.instance.currentUser;
  final amountController = TextEditingController();
  final nameController = TextEditingController();
  final countryController = TextEditingController(text: 'United States');
  final cityController = TextEditingController();
  final phoneController = TextEditingController();
  final emailController = TextEditingController();
  String? selectedReason;
  String? selectedRelation;
  bool useMoMo = true;
  double balance = 0;
  String? kycStatus;
  String? carrier;
  bool _isSubmitting = false;
  String? _walletRequestId;
  double westernUnionPercentFee = 0;
  bool get isAmountValid {
  final amt = double.tryParse(amountController.text) ?? 0;
  return amt >= 10000;
}


@override
void initState() {
  super.initState();
  _checkKycStatus();
  _fetchBalance();
  _fetchWesternUnionFee();
  amountController.addListener(() => setState(() {}));
}

Future<void> _fetchWesternUnionFee() async {
  final doc = await FirebaseFirestore.instance
      .collection('fees')
      .doc('FiUJtTbIkhH9GFbMdssD')
      .get();
  if (doc.exists) {
    final data = doc.data();
    setState(() {
      westernUnionPercentFee = double.tryParse(data?['western_union'].toString() ?? '0') ?? 0;
    });
  }
}


  Future<void> _checkKycStatus() async {
    final uid = user?.uid;
    if (uid == null) return;
    final snapshot = await FirebaseFirestore.instance
        .collection('kyc_submissions')
        .where('user_id', isEqualTo: uid)
        .orderBy('timestamp', descending: true)
        .limit(1)
        .get();

    if (snapshot.docs.isNotEmpty && snapshot.docs.first['kycstatus'] == 'approved') {
      setState(() => kycStatus = 'approved');
    } else {
      showDialog(
        context: context,
        builder: (_) => AlertDialog(
          backgroundColor: Colors.black,
          title: Text(tr('kyc_required_title'), style: const TextStyle(color: Colors.orange)),
          content: Text(tr('kyc_required_message'), style: const TextStyle(color: Colors.white)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('ok'), style: const TextStyle(color: Colors.orange)),
            )
          ],
        ),
      ).then((_) => Navigator.pop(context));
    }
  }

  Future<void> _fetchBalance() async {
    if (user == null) return;
    final doc = await FirebaseFirestore.instance.collection('users').doc(user!.uid).get();
    if (doc.exists) {
      setState(() => balance = (doc['account_balance'] ?? 0).toDouble());
    }
  }
  bool get isFundSufficient {
  final amount = double.tryParse(amountController.text) ?? 0;
  final fee = amount * (westernUnionPercentFee / 100);
  final total = amount + fee;
  return total <= balance;
}


void _submit() {
  if (_isSubmitting) return;
  if (!_formKey.currentState!.validate()) return;

  if (!isAmountValid) {
    _showError(tr('min_transfer_amount_error')); // Make sure to add this key in your translations
    return;
  }

  final enteredAmount = double.tryParse(amountController.text) ?? 0;
  if (enteredAmount != enteredAmount.roundToDouble()) {
    _showError(tr('enter_valid_amount'));
    return;
  }

  setState(() {
    _isSubmitting = true;
  });

  final amount = double.tryParse(amountController.text) ?? 0;
  if (useMoMo) {
    _processMoMoPayment(amount);
  } else {
    if (amount + amount * (westernUnionPercentFee / 100) > balance) {
      _showError(tr('insufficient_funds'));
      setState(() {
        _isSubmitting = false;
      });
      return;
    }
    _processFundTransfer(amount);
  }
}

Future<String?> _getUserFullName() async {
  if (user == null) return null;
  final doc = await FirebaseFirestore.instance.collection('users').doc(user!.uid).get();
  if (doc.exists) {
    return doc.data()?['fullName'] as String?;
  }
  return null;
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

Future<void> _processFundTransfer(double amount) async {
  final pin = await _askWalletPin();
  if (pin == null) {
    if (mounted) setState(() => _isSubmitting = false);
    return;
  }
  final uuid = _walletRequestId ??= const Uuid().v4();
  try {
    _showLoading('fund_transaction_processing');
    await FirebaseFunctions.instance.httpsCallable('createWalletFundDebit').call({
      'operation': 'western_union_send',
      'requestId': uuid,
      'pin': pin,
      'amount': amount,
      'details': {
        'recipientName': nameController.text.trim(),
        'country': countryController.text.trim(),
        'city': cityController.text.trim(),
        'phone': phoneController.text.trim(),
        'email': emailController.text.trim(),
        'reason': selectedReason ?? '',
        'relation': selectedRelation ?? '',
      },
    });
    _walletRequestId = null;

    if (!mounted) return;
    Navigator.pop(context);
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const WaitingPage()));
  } on FirebaseFunctionsException catch (e) {
    if (mounted) Navigator.pop(context);
    if (mounted) _showError(e.message ?? 'Transaction could not be submitted.');
  } catch (e) {
    if (mounted) Navigator.pop(context);
    if (mounted) _showError(e.toString());
  } finally {
    if (mounted) setState(() => _isSubmitting = false);
  }

}


Future<void> _processMoMoPayment(double amount) async {
  final currentUser = user;
  if (currentUser == null) {
    _showError('login_required'.tr());
    if (mounted) setState(() => _isSubmitting = false);
    return;
  }

  final uuid = const Uuid().v4();
  final fee = amount * (westernUnionPercentFee / 100);
  final total = amount + fee;
  String? userName;
  Map<String, dynamic> profile = <String, dynamic>{};
  try {
    userName = await _getUserFullName();
    final profileSnapshot = await FirebaseFirestore.instance
        .collection('users')
        .doc(currentUser.uid)
        .get();
    profile = profileSnapshot.data() ?? <String, dynamic>{};
  } catch (error) {
    debugPrint('Optional sender profile lookup failed: $error');
  }

  _showLoading('momo_transaction_processing');
  var loadingOpen = true;
  void closeLoading() {
    if (loadingOpen && mounted) {
      loadingOpen = false;
      Navigator.of(context, rootNavigator: true).pop();
    }
  }

  try {
    final functions = FirebaseFunctions.instance;
    final startResult = await functions
        .httpsCallable('startMtnCollectionPayment')
        .call({
      'requestId': uuid,
      'phone': phoneController.text.trim(),
      'amount': total,
      'service': 'western_union_send',
      'baseAmount': amount,
      'payerMessage': 'Western Union Send',
      'payeeNote': 'Western Union Transfer',
    });

    var status = ((startResult.data as Map)['status'] ?? 'PENDING').toString()
        .toUpperCase();
    var failReason = '';

    for (var attempt = 0;
        attempt < 6 && !['SUCCESSFUL', 'FAILED', 'REJECTED', 'TIMEOUT'].contains(status);
        attempt++) {
      await Future.delayed(const Duration(seconds: 5));
      try {
        final checkResult = await functions
            .httpsCallable('checkMtnCollectionPayment')
            .call({'requestId': uuid});
        final result = Map<String, dynamic>.from(checkResult.data as Map);
        status = (result['status'] ?? 'PENDING').toString().toUpperCase();
        failReason = (result['reason'] ?? '').toString();
      } catch (error) {
        debugPrint('MTN service payment status is still pending: $error');
        status = 'PENDING';
      }
    }

    closeLoading();
    if (!mounted) return;

    if (status == 'SUCCESSFUL') {
      final transactionData = {
        'transactionId': uuid,
        'user_id': currentUser.uid,
        'user_name': userName ?? '',
        'sender_name': userName ?? '',
        'sender_phone': profile['phone']?.toString() ?? '',
        'sender_email': currentUser.email ?? '',
        'recipient_name': nameController.text.trim(),
        'receiver_name': nameController.text.trim(),
        'recipient_country': countryController.text,
        'recipient_city': cityController.text,
        'recipient_phone': phoneController.text,
        'recipient_email': emailController.text,
        'reason': selectedReason,
        'relation': selectedRelation,
        'type': 'send',
        'amount': amount,
        'fee': fee,
        'total': total,
        'currency': 'XAF',
        'fee_percent': westernUnionPercentFee,
        'payment_method': 'momo',
        'payment_status': 'successful',
        'payment_reference': uuid,
        'payout_amount': amount,
        'payout_currency': 'XAF',
        'timestamp': FieldValue.serverTimestamp(),
        'created_at': FieldValue.serverTimestamp(),
        'updated_at': FieldValue.serverTimestamp(),
        'status': 'pending',
      };

      final completion = await FirebaseFunctions.instance
          .httpsCallable('completeMtnWesternUnionSend')
          .call({
        'requestId': uuid,
        'service': 'western_union_send',
        'amount': amount,
        'total': total,
        'details': {
          'recipientName': nameController.text.trim(),
          'country': countryController.text,
          'city': cityController.text,
          'phone': phoneController.text.trim(),
          'email': emailController.text.trim(),
          'reason': selectedReason,
          'relation': selectedRelation,
        },
      });
      final completionData =
          Map<String, dynamic>.from(completion.data as Map);
      transactionData['fee'] = completionData['fee'] ?? fee;
      transactionData['total'] = completionData['total'] ?? total;
      transactionData['fee_percent'] = westernUnionPercentFee;

      if (completionData['duplicateRequest'] != true) {
        try {
          final emailHtml = westernUnionSendEmailTemplate(
          userName: userName ?? 'User',
          transactionData: transactionData,
        );
        await FirebaseFirestore.instance.collection('mail').add({
          'to': currentUser.email,
          'message': {
            'subject': 'Western Union Send - Transaction Submitted',
            'html': emailHtml,
          },
        });
        } catch (error) {
          debugPrint('Western Union notification email failed: $error');
        }
      }

      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const WaitingPage()),
      );
    } else if (['FAILED', 'REJECTED', 'TIMEOUT'].contains(status)) {
      _showError(failReason.isNotEmpty ? failReason : 'transaction_failed'.tr());
    } else {
      _showError('Payment confirmation is pending. Do not submit the payment again until its status is confirmed.');
    }
  } on FirebaseFunctionsException catch (error) {
    closeLoading();
    if (mounted) _showError(error.message ?? 'payment_request_failed'.tr());
  } catch (error) {
    closeLoading();
    if (mounted) _showError('payment_request_failed'.tr());
    debugPrint('Western Union MTN payment error: $error');
  } finally {
    if (mounted) setState(() => _isSubmitting = false);
  }
}

  void _showError(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), backgroundColor: Colors.red));
  }

void _showLoading([String message = 'transaction_processing']) {
  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (_) => AlertDialog(
      backgroundColor: Colors.black,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(color: Colors.orange),
          const SizedBox(height: 16),
          Text(tr(message), style: const TextStyle(color: Colors.white)),
        ],
      ),
    ),
  );
}

/* column void _processMoMoPayment () onPressed: _isSubmitting
  void _showSuccess(String message) { _submit  
    showDialog(
      context: context, amountController 
      builder: (_) => AlertDialog(
        backgroundColor: Colors.black,
        title: const Icon(Icons.check_circle, color: Colors.green, size: 64),
        content: Text(message, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('ok'), style: const TextStyle(color: Colors.orange)),
          )
        ],
      ),
    );
  }
*/
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text(tr('western_union_send_title'), style: const TextStyle(color: Colors.black)),
        backgroundColor: Colors.orange,
        iconTheme: const IconThemeData(color: Colors.black),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
         child: Column(
  children: [
    _buildRadioSwitch(),
    if (!useMoMo)
  Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        StreamBuilder<DocumentSnapshot>(
          stream: FirebaseFirestore.instance.collection('users').doc(user!.uid).snapshots(),
          builder: (context, snapshot) {
            double liveBalance = balance;
            if (snapshot.hasData && snapshot.data!.exists) {
              final data = snapshot.data!.data() as Map<String, dynamic>;
              liveBalance = (data['account_balance'] ?? 0).toDouble();
            }
            return Text(
              '${tr('available_balance')}: ${liveBalance.toStringAsFixed(0)} XAF',
              style: const TextStyle(color: Colors.white, fontSize: 16),
            );
          },
        ),
        const SizedBox(height: 4),
        Builder(
          builder: (context) {
            final entered = double.tryParse(amountController.text.trim()) ?? 0;
            final exceeds = entered > balance;
            return exceeds
                ? Text(
                    tr('insufficient_funds'),
                    style: const TextStyle(color: Colors.redAccent, fontSize: 14),
                  )
                : const SizedBox.shrink();
          },
        )
      ],
    ),
  ),

    if (useMoMo)
      _buildTextField(phoneController, tr('momo_number'), keyboard: TextInputType.phone),
_buildTextField(
  amountController,
  tr('amount_xaf'),
  keyboard: TextInputType.number,
  validator: (val) {
    if (val == null || val.isEmpty) return tr('field_required');
    final value = double.tryParse(val);
    if (value == null) return tr('invalid_number');
    if (value < 10000) return tr('min_transfer_amount_error');
    return null;
  },
),
    _buildTextField(nameController, tr('recipient_name')),
    _buildTextField(countryController, tr('recipient_country')),
    _buildTextField(cityController, tr('recipient_city')),
    _buildDropdown(tr('reason_for_transfer'), [
      tr('reason_family'),
      tr('reason_study'),
      tr('reason_medical'),
      tr('reason_services'),
      tr('reason_other'),
    ], selectedReason, (val) => setState(() => selectedReason = val)),
    _buildDropdown(tr('relation_with_recipient'), [
      tr('relation_parent'),
      tr('relation_friend'),
      tr('relation_partner'),
      tr('relation_other'),
    ], selectedRelation, (val) => setState(() => selectedRelation = val)),
    if (!useMoMo)
      _buildTextField(phoneController, tr('recipient_phone'), keyboard: TextInputType.phone),
Padding(
  padding: const EdgeInsets.symmetric(vertical: 8),
  child: TextFormField(
    controller: emailController,
    keyboardType: TextInputType.emailAddress,
    style: const TextStyle(color: Colors.white),
    decoration: InputDecoration(
      labelText: tr('recipient_email'),
      labelStyle: const TextStyle(color: Colors.white60),
      filled: true,
      fillColor: Colors.grey[900],
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
    ),
    validator: (val) {
      if (val == null || val.isEmpty) {
        return tr('field_required');
      }
      final emailRegex = RegExp(r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$');
      if (!emailRegex.hasMatch(val.trim())) {
        return tr('invalid_email');
      }
      return null;
    },
  ),
),

if (amountController.text.isNotEmpty && double.tryParse(amountController.text) != null)
  Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${tr('amount_wu')}: ${double.parse(amountController.text).toStringAsFixed(0)} XAF',
          style: const TextStyle(color: Colors.white, fontSize: 14),
        ),
        Text(
          '${tr('fee')}: ${(double.parse(amountController.text) * (westernUnionPercentFee / 100)).toStringAsFixed(0)} XAF',
          style: const TextStyle(color: Colors.white, fontSize: 14),
        ),
        Text(
          '${tr('total')}: ${(double.parse(amountController.text) * (1 + (westernUnionPercentFee / 100))).toStringAsFixed(0)} XAF',
          style: const TextStyle(color: Colors.orange, fontWeight: FontWeight.bold, fontSize: 15),
        ),
      ],
    ),
  ),

    const SizedBox(height: 20),
SizedBox(
  width: double.infinity,
  child: ElevatedButton(
    onPressed: _isSubmitting || (!useMoMo && !isFundSufficient) ? null : _submit,
    style: ElevatedButton.styleFrom(
      backgroundColor: (!useMoMo && !isFundSufficient) ? Colors.grey : Colors.orange,
      foregroundColor: (!useMoMo && !isFundSufficient) ? Colors.white38 : Colors.black,
      padding: const EdgeInsets.symmetric(vertical: 16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      elevation: 4,
    ),
    child: _isSubmitting
        ? const SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
          )
        : Text(
            tr('send_money'),
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 16,
            ),
          ),
  ),
),


  ],
),

        ),
      ),
    );
  }

Widget _buildRadioSwitch() {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        tr('fund_source'),
        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
      ),
      const SizedBox(height: 10),
      Container(
        decoration: BoxDecoration(
          color: Colors.grey[900],
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.orange),
        ),
        child: Row(
          children: [
            _buildSwitchOption(
              label: tr('use_fund_account'),
              selected: !useMoMo,
              onTap: () => setState(() => useMoMo = false),
            ),
            _buildSwitchOption(
              label: tr('use_momo_orange_number'),
              selected: useMoMo,
              onTap: () => setState(() => useMoMo = true),
            ),
          ],
        ),
      ),
    ],
  );
}
Widget _buildSwitchOption({
  required String label,
  required bool selected,
  required VoidCallback onTap,
}) {
  return Expanded(
    child: GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          color: selected ? Colors.orange : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.black : Colors.white70,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    ),
  );
}


Widget _buildTextField(
  TextEditingController controller,
  String label, {
  TextInputType keyboard = TextInputType.text,
  String? Function(String?)? validator,
}) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: TextFormField(
      controller: controller,
      keyboardType: keyboard,
      style: const TextStyle(color: Colors.white),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: Colors.white60),
        filled: true,
        fillColor: Colors.grey[900],
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
      ),
      validator: validator ?? (val) => val == null || val.isEmpty ? tr('field_required') : null,
    ),
  );
}


  Widget _buildDropdown(String label, List<String> items, String? selected, ValueChanged<String?> onChanged) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: DropdownButtonFormField<String>(
        value: selected,
        onChanged: onChanged,
        dropdownColor: Colors.black,
        items: items.map((e) => DropdownMenuItem(value: e, child: Text(e, style: const TextStyle(color: Colors.white)))).toList(),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: const TextStyle(color: Colors.white60),
          filled: true,
          fillColor: Colors.grey[900],
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
        ),
      ),
    );
  }

  @override
void dispose() {
  amountController.dispose();
  nameController.dispose();
  countryController.dispose();
  cityController.dispose();
  phoneController.dispose();
  emailController.dispose();
  super.dispose();
}

}
