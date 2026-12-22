
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:uuid/uuid.dart';
import 'package:mya_switch/widgets/animated_feedback_dialog.dart';

class AirtimePurchasePage extends StatefulWidget {
  const AirtimePurchasePage({super.key});

  @override
  State<AirtimePurchasePage> createState() =>
      _AirtimePurchasePageState();
}

class _AirtimePurchasePageState extends State<AirtimePurchasePage> {
  final phone = TextEditingController();
  final amount = TextEditingController();

  String carrier = 'MTN';
  bool busy = false;
  String? requestId;

  BuildContext? _loadingDialogContext;

  static const mtn = [
    '67', '650', '651', '652', '653', '654',
    '680', '681', '682', '683', '684',
  ];

  static const orange = [
    '69', '655', '656', '657', '658', '659',
    '685', '686', '687', '688', '689',
  ];

  String digits(String value) {
    var v = value.replaceAll(RegExp(r'\D'), '');
    if (v.startsWith('237')) {
      v = v.substring(3);
    }
    return v;
  }

  void _onAmountChanged() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    amount.addListener(_onAmountChanged);
  }

  @override
  void dispose() {
    amount.removeListener(_onAmountChanged);
    phone.dispose();
    amount.dispose();
    super.dispose();
  }

  Future<String?> askPin() {
    return showDialog<String>(
      context: context,
      builder: (_) => const _AirtimePinDialog(),
    );
  }

  void _showLoadingDialog() {
    _loadingDialogContext = null;

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        _loadingDialogContext = dialogContext;

        return const AlertDialog(
          content: Row(
            children: [
              CircularProgressIndicator(),
              SizedBox(width: 16),
              Expanded(
                child: Text('airtime_debiting_wallet'.tr()),
              ),
            ],
          ),
        );
      },
    );
  }

  void _closeLoadingDialog() {
    final dialogContext = _loadingDialogContext;
    _loadingDialogContext = null;

    if (dialogContext == null || !dialogContext.mounted) {
      return;
    }

    final route = ModalRoute.of(dialogContext);

    if (route?.isCurrent == true) {
      Navigator.of(dialogContext).pop();
    }
  }

  Future<void> buy() async {
    if (busy) return;

    final uid = FirebaseAuth.instance.currentUser?.uid;
    final number = digits(phone.text);
    final value = double.tryParse(amount.text.trim());

    final prefixes = carrier == 'MTN' ? mtn : orange;

    if (uid == null ||
        number.length != 9 ||
        !prefixes.any(number.startsWith) ||
        value == null ||
        value < 50 ||
        value != value.roundToDouble()) {
      showAnimatedFeedbackDialog(
        context: context,
        success: false,
        message:
            'airtime_invalid_details'.tr(namedArgs: {'carrier': carrier}),
      );
      return;
    }

    final pin = await askPin();

    if (pin == null || !mounted) return;

    final id = requestId ??= const Uuid().v4();

    setState(() => busy = true);

    _showLoadingDialog();

    try {
      final result = await FirebaseFunctions.instance
          .httpsCallable('createWalletFundDebit')
          .call({
        'operation': 'airtime',
        'requestId': id,
        'pin': pin,
        'amount': value,
        'details': {
          'phone': '237$number',
          'carrier': carrier,
        },
      });

      requestId = null;

      _closeLoadingDialog();

      if (!mounted) return;

      final data = Map<String, dynamic>.from(result.data as Map);

      await showAnimatedFeedbackDialog(
        context: context,
        success: true,
        title: 'airtime_request_submitted'.tr(),
        message:
            'airtime_wallet_debit_result'.tr(namedArgs: {'total': '${data['total'] ?? value}'}) + ' ' +
            'airtime_pending_reference'.tr(namedArgs: {'reference': id}),
      );

      if (mounted) {
        phone.clear();
        amount.clear();
      }
    } on FirebaseFunctionsException catch (e) {
      _closeLoadingDialog();

      if (mounted) {
        showAnimatedFeedbackDialog(
          context: context,
          success: false,
          message: e.message ?? e.code,
        );
      }
    } catch (e) {
      _closeLoadingDialog();

      if (mounted) {
        showAnimatedFeedbackDialog(
          context: context,
          success: false,
          message: e.toString(),
        );
      }
    } finally {
      _closeLoadingDialog();

      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final uid = FirebaseAuth.instance.currentUser?.uid;

    if (uid == null) {
      return const Scaffold(
        body: Center(
          child: Text('please_sign_in_again'.tr()),
        ),
      );
    }

    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        title: Text('buy_airtime'.tr()),
        centerTitle: true,
      ),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .snapshots(),
        builder: (context, snapshot) {
          final balance = (snapshot.data
                      ?.data()?['account_balance'] as num?)
                  ?.toDouble() ??
              0;

          final value = double.tryParse(amount.text) ?? 0;

          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Icon(
                        Icons.account_balance_wallet,
                        color: theme.colorScheme.primary,
                        size: 28,
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Text(
                          'airtime_wallet_only_info'.tr()
                          '',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                'available_balance_xaf'.tr(namedArgs: {'balance': balance.toStringAsFixed(0)}),
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 18),
              DropdownButtonFormField<String>(
                value: carrier,
                decoration: const InputDecoration(
                  labelText: 'mobile_network'.tr(),
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'MTN',
                    child: Text('MTN'),
                  ),
                  DropdownMenuItem(
                    value: 'ORANGE',
                    child: Text('Orange'),
                  ),
                ],
                onChanged: busy
                    ? null
                    : (v) => setState(() {
                          carrier = v ?? 'MTN';
                        }),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: phone,
                enabled: !busy,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'phone_number'.tr(),
                  hintText: '6XXXXXXXX',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: amount,
                enabled: !busy,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'airtime_amount_xaf'.tr(),
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: busy || value < 50 || value > balance
                    ? null
                    : buy,
                icon: const Icon(Icons.phone_android),
                label: Text(
                  busy ? 'processing'.tr() : 'buy_airtime_from_wallet'.tr(),
                ),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(54),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _AirtimePinDialog extends StatefulWidget {
  const _AirtimePinDialog();

  @override
  State<_AirtimePinDialog> createState() =>
      _AirtimePinDialogState();
}

class _AirtimePinDialogState extends State<_AirtimePinDialog> {
  final TextEditingController controller = TextEditingController();

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('confirm_wallet_payment'.tr()),
      content: TextField(
        controller: controller,
        keyboardType: TextInputType.number,
        obscureText: true,
        maxLength: 4,
        decoration: const InputDecoration(
          labelText: 'four_digit_wallet_pin'.tr(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('cancel'.tr()),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, controller.text),
          child: Text('confirm'.tr()),
        ),
      ],
    );
  }
}
