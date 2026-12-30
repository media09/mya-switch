import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/services.dart';
import '../verto_transfer/SendMoneyHomePage.dart';

class TransferSuccessPage extends StatefulWidget {
  final String transactionId;
  final double sendAmount;
  final double fee;
  final String status;
  final bool refunded;
  final double convertedBeforeFee;
  final double receiveAmount;
  final double total;
  final String currency;
  final String receiveCurrency;
  final String country;
  final String method;
  final Map<String, String> recipient;

  const TransferSuccessPage({
    super.key,
    required this.transactionId,
    required this.sendAmount,
    required this.fee,
    this.status = 'pending',
    this.refunded = false,
    required this.convertedBeforeFee,
    required this.receiveAmount,
    required this.total,
    required this.currency,
    required this.receiveCurrency,
    required this.country,
    required this.method,
    required this.recipient,
  });

  @override
  State<TransferSuccessPage> createState() => _TransferSuccessPageState();
}

class _TransferSuccessPageState extends State<TransferSuccessPage>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _scale;
  late Animation<double> _fade;

  @override
  void initState() {
    super.initState();

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );

    _scale = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutBack,
    );

    _fade = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeIn,
    );

    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _row(String label, String value,
      {bool highlight = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style: const TextStyle(color: Colors.white70)),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                color: highlight ? Colors.orange : Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _statusLabel(String status) {
    switch (status.toLowerCase()) {
      case 'pending': return 'transfer_status_pending'.tr();
      case 'processing': return 'transfer_status_processing'.tr();
      case 'success': return 'transfer_status_success'.tr();
      case 'failed': return 'transfer_status_failed'.tr();
      default: return status;
    }
  }

  String _formatMethod(String method) {
    switch (method) {
      case 'bank':
      case 'bank_transfer':
        return 'bank_transfer_method'.tr();
      case 'momo':
      case 'mobile_money':
      case 'mtn_momo':
        return 'mobile_money_method'.tr();
      case 'om':
      case 'orange_money':
        return 'orange_money_method'.tr();
      case 'wallet':
        return 'wallet_crypto_method'.tr();
      default:
        return method.toUpperCase();
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = const Color(0xFF0F0F10);
    final completed = widget.status == 'success';
    final failed = widget.status == 'failed';
    final title = failed ? 'transfer_rejected'.tr() : completed ? 'transfer_completed'.tr() : widget.status == 'processing' ? 'transfer_processing'.tr() : 'transfer_request_submitted'.tr();
    final message = failed
        ? (widget.refunded ? 'request_rejected_refunded'.tr() : 'request_rejected_contact_support'.tr())
        : completed
            ? 'payout_completed_admin'.tr()
            : widget.status == 'processing'
                ? 'payout_manual_processing'.tr()
                : 'transfer_pending_manual'.tr();

    return Scaffold(
      backgroundColor: dark,
      body: SafeArea(
        child: SingleChildScrollView(
          child: Center(
            child: FadeTransition(
              opacity: _fade,
              child: ScaleTransition(
                scale: _scale,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E1E1F),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          failed ? Icons.error_outline : completed ? Icons.check_circle : Icons.schedule,
                          color: failed ? Colors.redAccent : completed ? Colors.green : Colors.orange,
                          size: 80,
                        ),

                        const SizedBox(height: 12),

                        Text(
                          title,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),

                        const SizedBox(height: 10),

Text(
  message,
  textAlign: TextAlign.center,
  style: const TextStyle(
    color: Colors.white70,
    fontSize: 14,
    height: 1.5,
  ),
),

                        const SizedBox(height: 20),

                        // 🔥 Transaction Info
                        GestureDetector(
                          onTap: () {
                            Clipboard.setData(
                              ClipboardData(
                                  text: widget.transactionId),
                            );

                            ScaffoldMessenger.of(context)
                                .showSnackBar(
                              SnackBar(
                                content: Text(
                                    'transaction_id_copied'.tr()),
                              ),
                            );
                          },
                          child: _row(
                              'transaction_id'.tr(), widget.transactionId),
                        ),

                        _row('country_label'.tr(), widget.country),
                        _row('method'.tr(),
                            _formatMethod(widget.method)),

                        const Divider(
                            color: Colors.white24, height: 30),

                        _row('sent'.tr(),
                            "${widget.sendAmount} ${widget.currency}"),


                             _row('transfer_fee_label'.tr(),
                            "${widget.fee.toStringAsFixed(0)} ${widget.currency}"),
                        _row('full_conversion'.tr(),
                            "${widget.convertedBeforeFee} ${widget.receiveCurrency}"),


                        _row('recipient_gets_label'.tr(),
                            "${widget.receiveAmount} ${widget.receiveCurrency}", highlight: true),

                        _row(failed ? 'original_wallet_debit'.tr() : 'wallet_debited'.tr(),
                            "${widget.total} ${widget.currency}",
                            highlight: true),
                        _row('status'.tr(), _statusLabel(widget.status), highlight: true),
                        if (widget.refunded)
                          _row('wallet_refund'.tr(), 'processed'.tr()), highlight: true),

                        const Divider(
                            color: Colors.white24, height: 30),

                        // 🔥 Recipient Details
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'recipient_details'.tr(),
                            style: TextStyle(
                                color: Colors.white70),
                          ),
                        ),

                        const SizedBox(height: 10),

                        ...widget.recipient.entries.map(
                          (e) => _row(e.key, e.value),
                        ),

                        const SizedBox(height: 25),

                        // 🔥 Button
                        SizedBox(
                          width: double.infinity,
                          height: 50,
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.orange,
                            ),
                            onPressed: () {
                              Navigator.of(context)
                                  .pushAndRemoveUntil(
                                MaterialPageRoute(
                                  builder: (_) =>
                                      const SendMoneyHomePage(),
                                ),
                                (route) => false,
                              );
                            },
                            child: Text(
                              'back_to_home'.tr(),
                              style: TextStyle(
                                  color: Colors.white),
                            ),
                          ),
                        )
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}