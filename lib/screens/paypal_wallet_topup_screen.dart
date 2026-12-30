import 'dart:async';
import 'dart:ui' as ui;
import 'package:cloud_functions/cloud_functions.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

class PayPalWalletTopUpScreen extends StatefulWidget {
  const PayPalWalletTopUpScreen({super.key});

  @override
  State<PayPalWalletTopUpScreen> createState() => _PayPalWalletTopUpScreenState();
}

class _PayPalWalletTopUpScreenState extends State<PayPalWalletTopUpScreen> {
  static const MethodChannel _native = MethodChannel('com.myafrique.mya_switch/paypal');
  static const EventChannel _events = EventChannel('com.myafrique.mya_switch/paypal_events');
  static const int _rate = 656;

  final TextEditingController _amountController = TextEditingController();
  StreamSubscription<dynamic>? _subscription;
  double _feePercent = 2;
  bool _loading = false;
  bool _configLoaded = false;
  String? _error;
  String? _requestId;
  String? _paypalOrderId;
  int _creditedXaf = 0;
  double _totalXaf = 0;
  String _amountUsd = '0.00';
  double _feeXaf = 0;
  int _amountXaf = 0;
  bool _serverQuoteReady = false;

  int get _inputXaf => int.tryParse(_amountController.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
  double get _previewFee => _inputXaf * _feePercent / 100;
  double get _previewTotal => _inputXaf + _previewFee;
  int get _previewUsdCents => _previewTotal <= 0 ? 0 : (_previewTotal * 100 / _rate).ceil();

  @override
  void initState() {
    super.initState();
    _subscription = _events.receiveBroadcastStream().listen(
      _onNativeEvent,
      onError: (Object error) {
        if (mounted) setState(() { _loading = false; _error = error.toString(); });
      },
    );
    _loadConfig();
  }

  Future<void> _loadConfig() async {
    try {
      final response = await FirebaseFunctions.instance
          .httpsCallable('paypalGetMobileConfig').call();
      final config = Map<String, dynamic>.from(response.data as Map);
      _feePercent = (config['feePercent'] as num?)?.toDouble() ?? 2;
      await _native.invokeMethod<void>('prepare', {
        'clientId': config['clientId'],
        'merchantId': config['merchantId'],
        'environment': config['environment'],
        'returnUrl': config['returnUrl'],
        'cancelUrl': config['cancelUrl'],
        'fallbackSchemeUrl': config['fallbackSchemeUrl'],
      });
      if (mounted) setState(() { _configLoaded = true; _error = null; });
      // Do not auto-capture pending orders when opening the top-up screen.
      // Capture is only initiated after the matching PayPal SDK success event.
    } on PlatformException catch (error) {
      if (mounted) setState(() { _error = error.message ?? 'PayPal configuration failed'; });
    } catch (error) {
      if (mounted) setState(() { _error = error.toString(); });
    }
  }

  void _onNativeEvent(dynamic event) {
    if (!mounted || event is! Map) return;
    final status = event['status']?.toString();
    if (status == 'button_clicked') {
      unawaited(_startPayment());
      return;
    }
    if (status == 'success') {
      final orderId = event['orderId']?.toString();
      final requestId = _requestId;
      final expectedOrderId = _paypalOrderId;
      if (orderId == null || requestId == null || expectedOrderId == null ||
          orderId != expectedOrderId) {
        setState(() {
          _loading = false;
          _error = 'PayPal returned an order that does not match this top-up. No wallet credit was requested.';
        });
        debugPrint('Ignoring mismatched PayPal success event: returned=$orderId expected=$expectedOrderId');
        return;
      }
      unawaited(_capturePayment(requestId, orderId));
    } else if (status == 'resume_pending') {
      setState(() { _loading = false; });
      _showMessage('paypal_checkout_resumed'.tr());
    } else if (status == 'cancelled') {
      setState(() { _loading = false; _requestId = null; _paypalOrderId = null; });
      _showMessage('paypal_cancelled'.tr());
    } else if (status == 'error') {
      setState(() { _loading = false; _error = event['message']?.toString() ?? 'PayPal checkout failed'; });
    }
  }

  Future<void> _startPayment() async {
    if (_loading || !_configLoaded) return;
    final amount = _inputXaf;
    if (amount <= 0) {
      setState(() => _error = 'enter_valid_amount'.tr());
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() { _loading = true; _error = null; });
    final requestId = const Uuid().v4();
    _requestId = requestId;
    try {
      await _native.invokeMethod<void>('createSession');
      String clientMetadataId = '';
      try {
        clientMetadataId = await _native.invokeMethod<String>('collectDeviceData') ?? '';
      } catch (error) {
        debugPrint('PayPal device data collection skipped: $error');
      }
      final create = await FirebaseFunctions.instance
          .httpsCallable('paypalCreateTopUpOrder').call({
        'requestId': requestId,
        'amountXaf': amount,
        'clientMetadataId': clientMetadataId,
      });
      final data = Map<String, dynamic>.from(create.data as Map);
      _feePercent = (data['feePercent'] as num).toDouble();
      _amountXaf = (data['amountXaf'] as num).round();
      _feeXaf = (data['feeXaf'] as num).toDouble();
      _totalXaf = (data['totalXaf'] as num).toDouble();
      _creditedXaf = _amountXaf;
      _amountUsd = data['amountUsd'].toString();
      _paypalOrderId = data['orderId'].toString();
      _serverQuoteReady = true;
      if (mounted) setState(() {});
      await _native.invokeMethod<void>('startCheckout', {
        'orderId': data['orderId'].toString(),
      });
    } on PlatformException catch (error) {
      if (mounted) setState(() { _loading = false; _error = error.message ?? 'PayPal could not be opened.'; });
    } on FirebaseFunctionsException catch (error) {
      if (mounted) setState(() { _loading = false; _error = error.message ?? 'Payment could not be created.'; });
    } catch (error) {
      if (mounted) setState(() { _loading = false; _error = error.toString(); });
    }
  }

  Future<void> _capturePayment(String requestId, String orderId) async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final response = await FirebaseFunctions.instance
          .httpsCallable('paypalCaptureTopUpOrder').call({
        'requestId': requestId,
        'orderId': orderId,
      });
      final data = Map<String, dynamic>.from(response.data as Map);
      if (data['credited'] == true && mounted) {
        setState(() { _loading = false; _requestId = null; _paypalOrderId = null; });
        _showSuccess();
      } else if (mounted) {
        setState(() { _loading = false; _error = 'paypal_confirmation_pending'.tr(); });
      }
    } on FirebaseFunctionsException catch (error) {
      if (mounted) setState(() { _loading = false; _error = error.message ?? 'paypal_confirmation_pending'.tr(); });
    } catch (error) {
      if (mounted) setState(() { _loading = false; _error = error.toString(); });
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  void _showSuccess() {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        icon: const Icon(Icons.check_circle_rounded, color: Colors.green, size: 54),
        title: Text('paypal_topup_success_title'.tr()),
        content: Text('paypal_topup_success_message'.tr(args: [_creditedXaf.toString()])),
        actions: [
          FilledButton(
            onPressed: () {
              Navigator.pop(dialogContext);
              Navigator.pop(context, true);
            },
            child: Text('done'.tr()),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _amountController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cents = _previewUsdCents;
    final usd = '${(cents ~/ 100)}.${(cents % 100).toString().padLeft(2, '0')}';
    return Scaffold(
      appBar: AppBar(
        leadingWidth: 174,
        leading: Padding(
          padding: const EdgeInsetsDirectional.only(start: 12, top: 8, bottom: 8),
          child: FilledButton.icon(
            onPressed: _loading ? null : () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.arrow_back_rounded, size: 18),
            label: Text(
              'back_to_topup'.tr(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFFFB52E),
              foregroundColor: const Color(0xFF101B2A),
              disabledBackgroundColor: const Color(0xFF6E5B36),
              disabledForegroundColor: Colors.white70,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              minimumSize: const Size(0, 40),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              elevation: 2,
            ),
          ),
        ),
        title: Text('paypal_wallet_topup'.tr()),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [Color(0xFF123B75), Color(0xFF0875B9)]),
                borderRadius: BorderRadius.circular(24),
                boxShadow: [BoxShadow(color: Colors.blue.withOpacity(.18), blurRadius: 22, offset: const Offset(0, 10))],
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    const Icon(Icons.account_balance_wallet_rounded, color: Colors.white, size: 34),
                    const Spacer(),
                    _buildWalletBalanceDisplay(theme),
                  ],
                ),
                const SizedBox(height: 12),
                Text('paypal_topup_intro'.tr(), style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Text('paypal_topup_intro_subtitle'.tr(), style: const TextStyle(color: Colors.white70)),
              ]),
            ),
            const SizedBox(height: 24),
            Text('paypal_amount_xaf'.tr(), style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            TextField(
              controller: _amountController,
              enabled: !_loading,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged: (_) => setState(() { _error = null; _serverQuoteReady = false; }),
              decoration: InputDecoration(
                suffixText: 'XAF',
                hintText: 'paypal_amount_hint'.tr(),
                prefixIcon: const Icon(Icons.payments_outlined),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
              ),
            ),
            const SizedBox(height: 18),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              child: _inputXaf > 0 ? Container(
                key: ValueKey(_inputXaf),
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest.withOpacity(.55),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: theme.colorScheme.outlineVariant),
                ),
                child: Column(children: [
                  _breakdownRow('paypal_wallet_credit'.tr(), '${_serverQuoteReady ? _amountXaf : _inputXaf} XAF'),
                  const SizedBox(height: 10),
                  _breakdownRow('paypal_wallet_fee'.tr(args: [_feePercent.toStringAsFixed(2)]), '${(_serverQuoteReady ? _feeXaf : _previewFee).toStringAsFixed(2)} XAF'),
                  const Divider(height: 24),
                  _breakdownRow('paypal_total_xaf'.tr(), '${(_serverQuoteReady ? _totalXaf : _previewTotal).toStringAsFixed(2)} XAF', bold: true),
                  const SizedBox(height: 10),
                  _breakdownRow('paypal_exchange_rate'.tr(), '1 USD = $_rate XAF'),
                  const SizedBox(height: 10),
                  _breakdownRow('paypal_total_usd'.tr(), '${_serverQuoteReady ? _amountUsd : usd}', bold: true, accent: true),
                  const SizedBox(height: 8),
                  Text('paypal_rounding_note'.tr(), style: theme.textTheme.bodySmall, textAlign: TextAlign.center),
                ]),
              ) : const SizedBox.shrink(),
            ),
            const SizedBox(height: 16),
            if (_error != null) Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: theme.colorScheme.errorContainer, borderRadius: BorderRadius.circular(12)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_error!, style: TextStyle(color: theme.colorScheme.onErrorContainer)),
                if (_requestId != null && _paypalOrderId != null)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: _loading ? null : () => _capturePayment(_requestId!, _paypalOrderId!),
                      icon: const Icon(Icons.refresh_rounded),
                      label: Text('paypal_check_again'.tr()),
                    ),
                  ),
              ]),
            ),
            const SizedBox(height: 14),
            Text('paypal_pay_securely'.tr(), textAlign: TextAlign.center, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            SizedBox(
              height: 58,
              child: _loading
                  ? const Center(
                      child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)),
                    )
                  : Opacity(
                      opacity: _configLoaded && _inputXaf > 0 ? 1 : .45,
                      child: IgnorePointer(
                        ignoring: !_configLoaded || _inputXaf <= 0,
                        child: const AndroidView(
                          viewType: 'mya_switch/paypal_button',
                          layoutDirection: ui.TextDirection.ltr,
                        ),
                      ),
                    ),
            ),
            const SizedBox(height: 12),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(Icons.verified_user_outlined, size: 16, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: 6),
              Flexible(child: Text('paypal_secure_payment_note'.tr(), style: theme.textTheme.bodySmall, textAlign: TextAlign.center)),
            ]),
            if (!_configLoaded && _error == null) const Padding(
              padding: EdgeInsets.only(top: 18),
              child: Center(child: CircularProgressIndicator()),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWalletBalanceDisplay(ThemeData theme) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return const SizedBox.shrink();
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('users').doc(uid).snapshots(),
      builder: (context, snapshot) {
        final rawBalance = snapshot.data?.data()?['account_balance'];
        final balance = rawBalance is num ? rawBalance.toDouble() : 0.0;
        return Text(
          snapshot.hasError ? '—' : '${balance.toStringAsFixed(0)} XAF',
          textAlign: TextAlign.end,
          style: theme.textTheme.titleMedium?.copyWith(
            color: Colors.white,
            fontWeight: FontWeight.w800,
          ),
        );
      },
    );
  }

  Widget _breakdownRow(String label, String value, {bool bold = false, bool accent = false}) {
    final color = accent ? const Color(0xFF0070BA) : Theme.of(context).colorScheme.onSurface;
    return Row(children: [
      Expanded(child: Text(label, style: TextStyle(fontWeight: bold ? FontWeight.w700 : FontWeight.w400))),
      Text(value, style: TextStyle(color: color, fontWeight: bold ? FontWeight.w800 : FontWeight.w600)),
    ]);
  }
}
