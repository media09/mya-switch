import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/services.dart';
import '../verto_transfer/SendMoneyHomePage.dart';

class TransferFailedPage extends StatefulWidget {
  final String transactionId;
  final String reason;
  final double sendAmount;
  final double convertedBeforeFee;
  final double receiveAmount;
  final double total;
  final String currency;
  final String country;
  final String method;
  final Map<String, String> recipient;

  const TransferFailedPage({
    super.key,
    required this.transactionId,
    required this.reason,
    required this.sendAmount,
    required this.convertedBeforeFee,
    required this.receiveAmount,
    required this.total,
    required this.currency,
    required this.country,
    required this.method,
    required this.recipient,
  });

  @override
  State<TransferFailedPage> createState() => _TransferFailedPageState();
}

class _TransferFailedPageState extends State<TransferFailedPage>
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

  String _formatReason(String reason) {
    switch (reason) {
      case "insufficient_balance":
        return 'insufficient_balance'.tr();
      case "user_not_found":
        return 'user_not_found'.tr();
      default:
        return 'transaction_failed_retry'.tr();
    }
  }

  String _formatMethod(String method) {
    switch (method) {
      case 'bank':
        return 'bank_transfer'.tr();
      case 'momo':
        return 'mobile_money'.tr();
      case 'wallet':
        return 'wallet'.tr() + ' / ' + 'cryptocurrency'.tr();
      default:
        return method.toUpperCase();
    }
  }

  String _recipientFieldLabel(String field) {
    switch (field) {
      case 'Bank Name': return 'bank_name'.tr();
      case 'Account Number': return 'account_number'.tr();
      case 'Beneficiary Name': return 'beneficiary_name'.tr();
      case 'Provider': return 'provider'.tr();
      case 'Phone Number': return 'phone_number_label'.tr();
      case 'Wallet ID': return 'wallet_id'.tr();
      case 'Wallet Address': return 'wallet_address'.tr();
      case 'Network': return 'network'.tr();
      default: return field;
    }
  }

  Widget _row(String label, String value, {bool highlight = false}) {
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

  @override
  Widget build(BuildContext context) {
    final dark = const Color(0xFF0F0F10);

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
                        // ❌ RED ICON instead of green
                        const Icon(Icons.error,
                            color: Colors.red, size: 80),

                        const SizedBox(height: 12),

                        Text(
                          'transaction_failed'.tr(),
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),

                        const SizedBox(height: 20),

                        // 🔥 Transaction Info (same as success)
                        GestureDetector(
                          onTap: () {
                            Clipboard.setData(
                              ClipboardData(
                                  text: widget.transactionId),
                            );

                            ScaffoldMessenger.of(context)
                                .showSnackBar(
                              SnackBar(content: Text('transaction_id_copied'.tr())), 
                            );
                          },
                          child: _row(
                              'transaction_id'.tr(), widget.transactionId),
                        ),

                        _row('country'.tr(), widget.country),
                        _row('method'.tr(),
                            _formatMethod(widget.method)),

                        const Divider(
                            color: Colors.white24, height: 30),

                        _row('sent'.tr(),
                            "${widget.sendAmount} ${widget.currency}"),

                             _row('full_conversion'.tr(),
                            "${widget.convertedBeforeFee} ${widget.currency}"),

                        _row('recipient_gets_title'.tr(),
                            "${widget.receiveAmount}",
                            highlight: true),

                        _row('total_paid'.tr(),
                            "${widget.total} ${widget.currency}",
                            highlight: true),

                        const Divider(
                            color: Colors.white24, height: 30),

                        // 🔥 Recipient Details
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'recipient_details_title'.tr(),
                            style: TextStyle(
                                color: Colors.white70),
                          ),
                        ),

                        const SizedBox(height: 10),

                        ...widget.recipient.entries.map(
                          (e) => _row(_recipientFieldLabel(e.key), e.value),
                        ),

                        const SizedBox(height: 20),

                        // ❌ FAILURE REASON (ONLY EXTRA)
                        Text(
                          _formatReason(widget.reason),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.redAccent,
                            fontWeight: FontWeight.bold,
                          ),
                        ),

                        const SizedBox(height: 25),

                        // 🔥 Button (same as success)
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