import 'dart:async';
import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';

class TransferProcessingPage extends StatefulWidget {
  const TransferProcessingPage({Key? key}) : super(key: key);

  @override
  State<TransferProcessingPage> createState() => _TransferProcessingPageState();
}

class _TransferProcessingPageState extends State<TransferProcessingPage> {
  double progress = 0.1;
  String statusMessage = "Processing your transfer...";

  @override
  void initState() {
    super.initState();
    _simulateProgress();
  }

  void _simulateProgress() {
    Timer.periodic(const Duration(milliseconds: 300), (timer) {
      if (!mounted) return;
      setState(() {
        if (progress < 0.9) {
          progress += 0.05;
        } else {
          progress = 1.0;
          statusMessage = "Transfer confirmed successfully!";
          timer.cancel();

          // Simulate a final delay before navigating to success page
          Future.delayed(const Duration(seconds: 2), () {
            Navigator.pushReplacementNamed(context, '/transfer_success');
          });
        }
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final darkBg = const Color(0xFF0F0F10);
    final accentOrange = const Color(0xFFFF7A00);

    return Scaffold(
      backgroundColor: darkBg,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.autorenew, color: Colors.orange, size: 60),
              const SizedBox(height: 30),
              Text(
                statusMessage,
                style: const TextStyle(color: Colors.white, fontSize: 16),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 30),
              LinearProgressIndicator(
                value: progress,
                color: accentOrange,
                backgroundColor: Colors.grey[800],
                minHeight: 6,
                borderRadius: BorderRadius.circular(4),
              ),
              const SizedBox(height: 40),
              const Text(
                'please_keep_app_open'.tr(),
                style: TextStyle(color: Colors.white54, fontSize: 13),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
