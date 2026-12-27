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
  bool useMoMo = false;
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
          backgroundColor: Theme.of(context).colorScheme.surface,
          title: Text(tr('kyc_required_title'), style: const TextStyle(color: Colors.orange)),
          content: Text(tr('kyc_required_message'), style: TextStyle(color: Theme.of(context).colorScheme.onSurface)),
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
    _processFundTransfer(amount);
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


void _showError(String message) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message), backgroundColor: Colors.red));

void _showLoading([String message = 'transaction_processing']) {
  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (_) => AlertDialog(
      backgroundColor: Theme.of(context).colorScheme.surface,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(color: Colors.orange),
          const SizedBox(height: 16),
          Text(tr(message), style: TextStyle(color: Theme.of(context).colorScheme.onSurface)),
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
        backgroundColor: Theme.of(context).colorScheme.surface,
        title: const Icon(Icons.check_circle, color: Colors.green, size: 64),
        content: Text(message, textAlign: TextAlign.center, style: TextStyle(color: Theme.of(context).colorScheme.onSurface)),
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
      backgroundColor: Theme.of(context).colorScheme.surface,
      appBar: AppBar(
        title: Text(tr('western_union_send_title'), style: TextStyle(color: Theme.of(context).colorScheme.onPrimary)),
        backgroundColor: Theme.of(context).colorScheme.primary,
        iconTheme: IconThemeData(color: Theme.of(context).colorScheme.onPrimary),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
         child: Column(
  children: [
    Card(child: Padding(padding: const EdgeInsets.all(14), child: Row(children: [Icon(Icons.account_balance_wallet, color: Theme.of(context).colorScheme.primary), const SizedBox(width: 10), const Expanded(child: Text('All Western Union sends are paid from your MYA wallet.'))]))),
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
              style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontSize: 16),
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
    style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
    decoration: InputDecoration(
      labelText: tr('recipient_email'),
      labelStyle: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
      filled: true,
      fillColor: Theme.of(context).colorScheme.surfaceContainerLow,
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
          style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontSize: 14),
        ),
        Text(
          '${tr('fee')}: ${(double.parse(amountController.text) * (westernUnionPercentFee / 100)).toStringAsFixed(0)} XAF',
          style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontSize: 14),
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
      foregroundColor: (!useMoMo && !isFundSufficient) ? Theme.of(context).colorScheme.onSurfaceVariant : Theme.of(context).colorScheme.onPrimary,
      padding: const EdgeInsets.symmetric(vertical: 16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      elevation: 4,
    ),
    child: _isSubmitting
        ? const SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2, color: Theme.of(context).colorScheme.onPrimary),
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
        style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontWeight: FontWeight.bold),
      ),
      const SizedBox(height: 10),
      Container(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerLow,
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
            color: selected ? Theme.of(context).colorScheme.onPrimary : Theme.of(context).colorScheme.onSurfaceVariant,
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
      style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
        filled: true,
        fillColor: Theme.of(context).colorScheme.surfaceContainerLow,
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
        dropdownColor: Theme.of(context).colorScheme.surface,
        items: items.map((e) => DropdownMenuItem(value: e, child: Text(e, style: TextStyle(color: Theme.of(context).colorScheme.onSurface)))).toList(),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
          filled: true,
          fillColor: Theme.of(context).colorScheme.surfaceContainerLow,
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
