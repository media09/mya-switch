import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:uuid/uuid.dart';
import 'waitingPage_screen.dart';
import 'package:mya_switch/email_template/wu_receive_template.dart';

class WesternUnionReceivePage extends StatefulWidget {
  const WesternUnionReceivePage({super.key});

  @override
  State<WesternUnionReceivePage> createState() => _WesternUnionReceivePageState();
}

class _WesternUnionReceivePageState extends State<WesternUnionReceivePage> {
  final mtcnController = TextEditingController();
  final senderNameController = TextEditingController();
  final countryController = TextEditingController();
  final amountController = TextEditingController();
  final phoneController = TextEditingController();

  bool _isSubmitting = false;
  String receiveMethod = 'wallet';
  User? user;
  String? _kycStatus;

  @override
  void initState() {
    super.initState();
    user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).pop();
      });
      return;
    }
    _fetchKycStatus();
    _fetchPhoneNumber();
  }

  Future<void> _fetchKycStatus() async {
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('kyc_submissions')
          .where('user_id', isEqualTo: user!.uid)
          .orderBy('timestamp', descending: true)
          .limit(1)
          .get();
      if (!mounted) return;
      setState(() {
        _kycStatus = snapshot.docs.isNotEmpty
            ? snapshot.docs.first.data()['kycstatus']?.toString().toLowerCase()
            : 'not_submitted';
      });
    } catch (_) {
      if (mounted) setState(() => _kycStatus = 'unknown');
    }
  }

  Future<void> _fetchPhoneNumber() async {
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('users')
          .doc(user!.uid)
          .get();
      if (!mounted) return;
      final data = snapshot.data();
      if (data != null && data['phone'] != null) {
        phoneController.text = data['phone'].toString();
      }
    } catch (_) {
      // The receiver can still enter the contact number manually.
    }
  }

  Future<String?> _getUserFullName() async {
    if (user == null) return null;
    final doc = await FirebaseFirestore.instance.collection('users').doc(user!.uid).get();
    return doc.data()?['fullName']?.toString();
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    setState(() => _isSubmitting = true);

    try {
      if (_kycStatus != 'approved') {
        await _showDialog(tr('kyc_required_title'), tr('kyc_required_to_receive'));
        return;
      }

      final mtcn = mtcnController.text.trim();
      final senderName = senderNameController.text.trim();
      final country = countryController.text.trim();
      final amountText = amountController.text.trim();
      final phone = phoneController.text.trim();

      if (mtcn.isEmpty || senderName.isEmpty || country.isEmpty ||
          amountText.isEmpty || phone.isEmpty) {
        _showSnackBar(tr('fill_required_fields'));
        return;
      }
      if (!RegExp(r'^[0-9]{15}.hasMatch(mtcn)) {
        _showSnackBar(tr('mtcn_length_error'));
        return;
      }

      final amount = double.tryParse(amountText);
      if (amount == null || !amount.isFinite || amount < 10000) {
        _showSnackBar(tr('min_transfer_amount_error'));
        return;
      }

      final duplicate = await FirebaseFirestore.instance
          .collection('west_union')
          .where('mtcn_code', isEqualTo: mtcn)
          .limit(1)
          .get();
      if (duplicate.docs.isNotEmpty) {
        _showSnackBar(tr('mtcn_length_error'));
        return;
      }

      final transactionId = const Uuid().v4();
      final userFullName = await _getUserFullName();
      final profile = await FirebaseFirestore.instance
          .collection('users')
          .doc(user!.uid)
          .get();
      final profileData = profile.data() ?? <String, dynamic>{};

      final transactionData = <String, dynamic>{
        'transactionId': transactionId,
        'user_id': user!.uid,
        'user_name': userFullName ?? '',
        'receiver_name': userFullName ?? '',
        'receiver_email': user!.email ?? '',
        'receiver_country': 'Cameroon',
        'sender_phone': '',
        'mtcn_code': mtcn,
        'currency': 'XAF',
        'sender_name': senderName,
        'sender_country': country,
        'amount': amount,
        'requested_amount': amount,
        'payout_amount': amount,
        'payout_currency': 'XAF',
        'receiver_phone': phone,
        'receiver_profile_phone': profileData['phone']?.toString() ?? phone,
        'payment_status': 'awaiting_manual_verification',
        'verification_status': 'pending',
        'receive_method': receiveMethod,
        'type': 'receive',
        'status': 'pending',
        'verified_by': null,
        'verified_at': null,
        'credited': false,
        'credited_at': null,
        'admin_note': '',
        'created_at': FieldValue.serverTimestamp(),
        'updated_at': FieldValue.serverTimestamp(),
        'timestamp': FieldValue.serverTimestamp(),
        'destination': 'fund',
      };

      await FirebaseFirestore.instance
          .collection('west_union')
          .doc(transactionId)
          .set(transactionData);

      await sendWesternUnionReceiveEmail(
        userEmail: user!.email ?? '',
        userName: userFullName ?? 'User',
        transactionData: transactionData,
      );

      if (!mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: Colors.black,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Icon(Icons.check_circle, color: Colors.green, size: 64),
          content: Text(
            tr('wu_receive_pending'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white),
          ),
          actions: [
            Center(
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.orange,
                  foregroundColor: Colors.black,
                ),
                onPressed: () {
                  Navigator.pop(dialogContext);
                  Navigator.pushReplacement(
                    context,
                    MaterialPageRoute(builder: (_) => const WaitingPage()),
                  );
                },
                child: const Text('OK'),
              ),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) _showSnackBar(tr('an_error_occurred'));
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: Colors.red),
    );
  }

  Future<void> _showDialog(String title, String message) {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.black,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          title,
          style: const TextStyle(color: Colors.orange, fontWeight: FontWeight.bold),
        ),
        content: Text(message, style: const TextStyle(color: Colors.white)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(tr('ok'), style: const TextStyle(color: Colors.orange)),
          ),
        ],
      ),
    );
  }

  Widget _buildInput(
    TextEditingController controller,
    String hint, {
    TextInputType keyboard = TextInputType.text,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: TextField(
        controller: controller,
        keyboardType: keyboard,
        style: const TextStyle(color: Colors.white),
        decoration: InputDecoration(
          filled: true,
          fillColor: Colors.grey[900],
          hintText: hint,
          hintStyle: const TextStyle(color: Colors.white54),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none,
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    mtcnController.dispose();
    senderNameController.dispose();
    countryController.dispose();
    amountController.dispose();
    phoneController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.orange,
        iconTheme: const IconThemeData(color: Colors.black),
        title: Text(tr('wu_receive_title'), style: const TextStyle(color: Colors.black)),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildInput(mtcnController, tr('wu_mtcn'), keyboard: TextInputType.number),
            _buildInput(senderNameController, tr('wu_sender_name')),
            _buildInput(countryController, tr('wu_sender_country')),
            _buildInput(amountController, tr('wu_amount'), keyboard: TextInputType.number),
            _buildInput(phoneController, tr('wu_receiver_phone'), keyboard: TextInputType.phone),
            const SizedBox(height: 16),
            Text(tr('wu_receive_method'), style: const TextStyle(color: Colors.white70)),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
              decoration: BoxDecoration(
                color: Colors.grey[900],
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.orange),
              ),
              child: Row(
                children: [
                  const Icon(Icons.account_balance_wallet, color: Colors.orange),
                  const SizedBox(width: 12),
                  Text(
                    tr('wallet_account'),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              onPressed: _isSubmitting ? null : _submit,
              icon: const Icon(Icons.download),
              label: _isSubmitting
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                    )
                  : Text(tr('wu_receive_now')),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.orange,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(horizontal: 94, vertical: 14),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
).hasMatch(mtcn)) {
        _showSnackBar(tr('mtcn_length_error'));
        return;
      }

      final amount = double.tryParse(amountText);
      if (amount == null || !amount.isFinite || amount < 10000) {
        _showSnackBar(tr('min_transfer_amount_error'));
        return;
      }

      final duplicate = await FirebaseFirestore.instance
          .collection('west_union')
          .where('mtcn_code', isEqualTo: mtcn)
          .limit(1)
          .get();
      if (duplicate.docs.isNotEmpty) {
        _showSnackBar(tr('mtcn_length_error'));
        return;
      }

      final transactionId = const Uuid().v4();
      final userFullName = await _getUserFullName();
      final profile = await FirebaseFirestore.instance
          .collection('users')
          .doc(user!.uid)
          .get();
      final profileData = profile.data() ?? <String, dynamic>{};

      final transactionData = <String, dynamic>{
        'transactionId': transactionId,
        'user_id': user!.uid,
        'user_name': userFullName ?? '',
        'receiver_name': userFullName ?? '',
        'receiver_email': user!.email ?? '',
        'receiver_country': 'Cameroon',
        'sender_phone': '',
        'mtcn_code': mtcn,
        'currency': 'XAF',
        'sender_name': senderName,
        'sender_country': country,
        'amount': amount,
        'requested_amount': amount,
        'payout_amount': amount,
        'payout_currency': 'XAF',
        'receiver_phone': phone,
        'receiver_profile_phone': profileData['phone']?.toString() ?? phone,
        'payment_status': 'awaiting_manual_verification',
        'verification_status': 'pending',
        'receive_method': receiveMethod,
        'type': 'receive',
        'status': 'pending',
        'verified_by': null,
        'verified_at': null,
        'credited': false,
        'credited_at': null,
        'admin_note': '',
        'created_at': FieldValue.serverTimestamp(),
        'updated_at': FieldValue.serverTimestamp(),
        'timestamp': FieldValue.serverTimestamp(),
        'destination': 'fund',
      };

      await FirebaseFirestore.instance
          .collection('west_union')
          .doc(transactionId)
          .set(transactionData);

      await sendWesternUnionReceiveEmail(
        userEmail: user!.email ?? '',
        userName: userFullName ?? 'User',
        transactionData: transactionData,
      );

      if (!mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: Colors.black,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Icon(Icons.check_circle, color: Colors.green, size: 64),
          content: Text(
            tr('wu_receive_pending'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white),
          ),
          actions: [
            Center(
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.orange,
                  foregroundColor: Colors.black,
                ),
                onPressed: () {
                  Navigator.pop(dialogContext);
                  Navigator.pushReplacement(
                    context,
                    MaterialPageRoute(builder: (_) => const WaitingPage()),
                  );
                },
                child: const Text('OK'),
              ),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) _showSnackBar(tr('an_error_occurred'));
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: Colors.red),
    );
  }

  Future<void> _showDialog(String title, String message) {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.black,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          title,
          style: const TextStyle(color: Colors.orange, fontWeight: FontWeight.bold),
        ),
        content: Text(message, style: const TextStyle(color: Colors.white)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(tr('ok'), style: const TextStyle(color: Colors.orange)),
          ),
        ],
      ),
    );
  }

  Widget _buildInput(
    TextEditingController controller,
    String hint, {
    TextInputType keyboard = TextInputType.text,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: TextField(
        controller: controller,
        keyboardType: keyboard,
        style: const TextStyle(color: Colors.white),
        decoration: InputDecoration(
          filled: true,
          fillColor: Colors.grey[900],
          hintText: hint,
          hintStyle: const TextStyle(color: Colors.white54),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none,
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    mtcnController.dispose();
    senderNameController.dispose();
    countryController.dispose();
    amountController.dispose();
    phoneController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.orange,
        iconTheme: const IconThemeData(color: Colors.black),
        title: Text(tr('wu_receive_title'), style: const TextStyle(color: Colors.black)),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildInput(mtcnController, tr('wu_mtcn'), keyboard: TextInputType.number),
            _buildInput(senderNameController, tr('wu_sender_name')),
            _buildInput(countryController, tr('wu_sender_country')),
            _buildInput(amountController, tr('wu_amount'), keyboard: TextInputType.number),
            _buildInput(phoneController, tr('wu_receiver_phone'), keyboard: TextInputType.phone),
            const SizedBox(height: 16),
            Text(tr('wu_receive_method'), style: const TextStyle(color: Colors.white70)),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
              decoration: BoxDecoration(
                color: Colors.grey[900],
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.orange),
              ),
              child: Row(
                children: [
                  const Icon(Icons.account_balance_wallet, color: Colors.orange),
                  const SizedBox(width: 12),
                  Text(
                    tr('wallet_account'),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              onPressed: _isSubmitting ? null : _submit,
              icon: const Icon(Icons.download),
              label: _isSubmitting
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                    )
                  : Text(tr('wu_receive_now')),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.orange,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(horizontal: 94, vertical: 14),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
