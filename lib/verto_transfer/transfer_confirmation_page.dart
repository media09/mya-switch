import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/services.dart';

class TransferConfirmationPage extends StatefulWidget {
  final String recipientName;
  final String destinationCountry;
  final String amount;
  final String currency;

  const TransferConfirmationPage({
    Key? key,
    required this.recipientName,
    required this.destinationCountry,
    required this.amount,
    required this.currency,
  }) : super(key: key);

  @override
  State<TransferConfirmationPage> createState() =>
      _TransferConfirmationPageState();
}

class _TransferConfirmationPageState extends State<TransferConfirmationPage> {
  final TextEditingController _pinController = TextEditingController();
  bool isProcessing = false;

  @override
  void dispose() {
    _pinController.dispose();
    super.dispose();
  }

  void _onConfirmPressed() async {
    if (_pinController.text.length != 4) return;

    setState(() => isProcessing = true);

    // Simulate verification delay
    await Future.delayed(const Duration(seconds: 2));

    setState(() => isProcessing = false);

    // TODO: navigate to processing/success screen
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('transfer_confirmed_pin_verified'.tr())),
    );
  }

  @override
  Widget build(BuildContext context) {
    final darkBg = const Color(0xFF0F0F10);
    final cardBg = const Color(0xFF1E1E1F);
    final accentOrange = const Color(0xFFFF7A00);

    return Scaffold(
      backgroundColor: darkBg,
      appBar: AppBar(
        title: Text('confirm_transfer'.tr(),
            style: TextStyle(color: Colors.white)),
        centerTitle: true,
        backgroundColor: darkBg,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          children: [
            // Transfer Summary Card
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'you_are_sending'.tr(),
                    style: TextStyle(color: Colors.white70, fontSize: 14),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    "${widget.amount} ${widget.currency}",
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'to_recipient'.tr(namedArgs: {'recipient': widget.recipientName}),
                        style:
                            const TextStyle(color: Colors.white70, fontSize: 15),
                      ),
                      Row(
                        children: [
                          const Icon(Icons.flag, color: Colors.white70, size: 16),
                          const SizedBox(width: 4),
                          Text(
                            widget.destinationCountry,
                            style: const TextStyle(
                                color: Colors.white70, fontSize: 15),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 40),

            // PIN Input Label
            Text(
              'enter_four_digit_pin_confirm'.tr(),
              style: TextStyle(color: Colors.white70, fontSize: 15),
            ),
            const SizedBox(height: 16),

            // PIN Input Field
            SizedBox(
              width: 200,
              child: TextField(
                controller: _pinController,
                obscureText: true,
                maxLength: 4,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: Colors.white, fontSize: 24, letterSpacing: 16),
                decoration: InputDecoration(
                  counterText: "",
                  filled: true,
                  fillColor: cardBg,
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  enabledBorder: OutlineInputBorder(
                    borderSide: BorderSide(color: accentOrange.withOpacity(0.4)),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderSide: BorderSide(color: accentOrange, width: 2),
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(height: 32),

            // Confirm Button
            SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _pinController.text.length == 4
                      ? accentOrange
                      : Colors.grey[800],
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: _pinController.text.length == 4 && !isProcessing
                    ? _onConfirmPressed
                    : null,
                child: isProcessing
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      )
                    : Text(
                        'confirm_transfer'.tr(),
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.bold),
                      ),
              ),
            ),
            const SizedBox(height: 16),

            // Forgot PIN
            TextButton(
              onPressed: () {
                // TODO: handle reset PIN
              },
              child: Text(
                'forgot_pin'.tr(),
                style: TextStyle(color: Colors.white54, fontSize: 14),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
