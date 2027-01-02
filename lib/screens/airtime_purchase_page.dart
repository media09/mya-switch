import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import 'package:mya_switch/widgets/animated_feedback_dialog.dart';
import 'package:mya_switch/widgets/wallet_service_navigation.dart';

class AirtimePurchasePage extends StatefulWidget {
  const AirtimePurchasePage({super.key});
  @override
  State<AirtimePurchasePage> createState() => _AirtimePurchasePageState();
}

class _AirtimePurchasePageState extends State<AirtimePurchasePage> {
  final phone = TextEditingController();
  final amount = TextEditingController();
  String carrier = 'MTN';
  bool busy = false;
  String? requestId;
  static const mtn = ['67','650','651','652','653','654','680','681','682','683','684'];
  static const orange = ['69','655','656','657','658','659','685','686','687','688','689'];
  String digits(String value) { var v = value.replaceAll(RegExp(r'\D'), ''); if (v.startsWith('237')) v = v.substring(3); return v; }

  @override
  void initState() { super.initState(); amount.addListener(() => setState(() {})); }

  @override
  void dispose() { phone.dispose(); amount.dispose(); super.dispose(); }

  Future<String?> askPin() async {
    final controller = TextEditingController();
    final value = await showDialog<String>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Confirm wallet payment'),
      content: TextField(controller: controller, keyboardType: TextInputType.number, obscureText: true, maxLength: 4, decoration: const InputDecoration(labelText: '4-digit wallet PIN')),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(ctx, controller.text), child: const Text('Confirm'))],
    ));
    controller.dispose();
    return value;
  }

  Future<void> buy() async {
    if (busy) return;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final number = digits(phone.text);
    final value = double.tryParse(amount.text.trim());
    final prefixes = carrier == 'MTN' ? mtn : orange;
    if (uid == null || number.length != 9 || !prefixes.any(number.startsWith) || value == null || value < 500 || value != value.roundToDouble()) {
      showAnimatedFeedbackDialog(context: context, success: false, message: 'Enter a valid Cameroon $carrier number and a whole XAF amount (minimum 500 XAF).');
      return;
    }
    final pin = await askPin();
    if (pin == null || !mounted) return;
    final id = requestId ??= const Uuid().v4();
    setState(() => busy = true);
    showDialog(context: context, barrierDismissible: false, builder: (_) => const AlertDialog(content: Row(children: [CircularProgressIndicator(), SizedBox(width: 16), Expanded(child: Text('Debiting your MYA wallet...'))])));
    try {
      final result = await FirebaseFunctions.instance.httpsCallable('createWalletFundDebit').call({
        'operation': 'airtime', 'requestId': id, 'pin': pin, 'amount': value,
        'details': {'phone': '237$number', 'carrier': carrier},
      });
      requestId = null;
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
      if (!mounted) return;
      final data = Map<String, dynamic>.from(result.data as Map);
      await showAnimatedFeedbackDialog(context: context, success: true, title: 'Airtime request submitted', message: 'Wallet debit: ${data['total'] ?? value} XAF. The request is pending processing. Reference: $id');
      if (mounted) { phone.clear(); amount.clear(); }
    } on FirebaseFunctionsException catch (e) {
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
      if (mounted) showAnimatedFeedbackDialog(context: context, success: false, message: e.message ?? e.code);
    } catch (e) {
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
      if (mounted) showAnimatedFeedbackDialog(context: context, success: false, message: e.toString());
    } finally { if (mounted) setState(() => busy = false); }
  }

  @override
  Widget build(BuildContext context) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return const Scaffold(body: Center(child: Text('Please sign in again.')));
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(title: const Text('Buy airtime'), centerTitle: true),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance.collection('users').doc(uid).snapshots(),
        builder: (context, snapshot) {
          final balance = (snapshot.data?.data()?['account_balance'] as num?)?.toDouble() ?? 0;
          final value = double.tryParse(amount.text) ?? 0;
          return ListView(padding: const EdgeInsets.all(20), children: [
            Card(child: Padding(padding: const EdgeInsets.all(16), child: Row(children: [
              Icon(Icons.account_balance_wallet, color: theme.colorScheme.primary, size: 28),
              const SizedBox(width: 12),
              const Expanded(child: Text('Buy airtime directly from your MYA wallet. Select your network, enter the phone number and amount, then confirm your purchase.')),
            ]))),
            const WalletServiceNavigation(currentService: 'airtime'),
            const SizedBox(height: 18),
            Text('Available balance: ${balance.toStringAsFixed(0)} XAF', style: theme.textTheme.titleMedium),
            const SizedBox(height: 18),
            DropdownButtonFormField<String>(value: carrier, decoration: const InputDecoration(labelText: 'Mobile network', border: OutlineInputBorder()), items: const [
              DropdownMenuItem(value: 'MTN', child: Text('MTN')),
              DropdownMenuItem(value: 'ORANGE', child: Text('Orange')),
            ], onChanged: (v) => setState(() => carrier = v ?? 'MTN')),
            const SizedBox(height: 16),
            TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Phone number', hintText: '6XXXXXXXX', border: OutlineInputBorder())),
            const SizedBox(height: 16),
            TextField(controller: amount, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Airtime amount (XAF)', border: OutlineInputBorder())),
            const SizedBox(height: 24),
            FilledButton.icon(onPressed: busy || value < 500 || value > balance ? null : buy, icon: const Icon(Icons.phone_android), label: Text(busy ? 'Processing...' : 'Buy airtime from wallet'), style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54))),
          ]);
        },
      ),
    );
  }
}
