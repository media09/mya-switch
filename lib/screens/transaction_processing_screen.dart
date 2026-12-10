import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';

class TransactionProcessingScreen extends StatefulWidget {
  final String transactionId;

  const TransactionProcessingScreen({super.key, required this.transactionId});

  @override
  State<TransactionProcessingScreen> createState() => _TransactionProcessingScreenState();
}

class _TransactionProcessingScreenState extends State<TransactionProcessingScreen> {
  double _progress = 0.01;
  Timer? _progressTimer;
  StreamSubscription<DocumentSnapshot>? _statusSubscription;

  String _status = 'processing'; // or 'approved' or 'rejected'
  String _message = 'processing_request'.tr(); // Default message

  @override
  void initState() {
    super.initState();
    _startProgressSimulation();
    _listenToTransactionStatus();
  }

  void _startProgressSimulation() {
    _progressTimer = Timer.periodic(const Duration(milliseconds: 150), (timer) {
      if (_status == 'processing' && _progress < 0.97) {
        setState(() {
          _progress += 0.003;
        });
      }
    });
  }

  void _listenToTransactionStatus() {
    _statusSubscription = FirebaseFirestore.instance
        .collection('momo')
        .doc(widget.transactionId)
        .snapshots()
        .listen((snapshot) {
      final data = snapshot.data();
      if (data == null) return;
      final status = data['status'];

      if (['approved', 'rejected', 'successful', 'failed'].contains(status)) {
        _progressTimer?.cancel();
        setState(() {
          _progress = 1.0;
          _status = (status == 'approved' || status == 'successful') ? 'approved' : 'rejected';
          _message = (status == 'approved' || status == 'successful')
              ? 'transaction_success'.tr()
              : 'transaction_failed1'.tr();
        });
      }
    });
  }

  @override
  void dispose() {
    _progressTimer?.cancel();
    _statusSubscription?.cancel();
    super.dispose();
  }

  void _returnToApp() {
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 420),
                  transitionBuilder: (child, animation) => ScaleTransition(
                    scale: animation,
                    child: FadeTransition(opacity: animation, child: child),
                  ),
                  child: Icon(
                    _status == 'approved'
                        ? Icons.check_circle_outline
                        : _status == 'rejected'
                            ? Icons.cancel_outlined
                            : Icons.hourglass_top_outlined,
                    key: ValueKey(_status),
                    size: 80,
                    color: _status == 'approved'
                        ? Colors.green
                        : _status == 'rejected'
                            ? Colors.red
                            : Colors.grey,
                  ),
                ),
                const SizedBox(height: 20),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 320),
                  child: Text(
                    _message,
                    key: ValueKey(_message),
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(height: 24),
                LinearProgressIndicator(
                  value: _progress,
                  backgroundColor: Colors.grey.shade200,
                  color: _status == 'approved'
                      ? Colors.green
                      : _status == 'rejected'
                          ? Colors.red
                          : Colors.orange,
                  minHeight: 8,
                ),
                const SizedBox(height: 32),

                if (_status == 'rejected') ...[
                  Text(
                    'contact_support_note'.tr(),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.black54),
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: _returnToApp,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.red,
                      foregroundColor: Colors.white,
                    ),
                    child: Text('okay_btn'.tr()),
                  )
                ] else if (_status == 'approved') ...[
                  ElevatedButton(
                    onPressed: _returnToApp,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green,
                      foregroundColor: Colors.white,
                    ),
                    child: Text('thank_you'.tr()),
                  )
                ]
              ],
            ),
          ),
        ),
      ),
    );
  }
}
