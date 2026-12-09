 // review_and_submit_page.dart
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import 'firebase_service.dart';
import 'package:mya_switch/widgets/home_controller.dart';

class ReviewAndSubmitPage extends StatefulWidget {
  const ReviewAndSubmitPage({
    super.key,
    required this.kycData,
    required this.frontImage,
    required this.backImage,
    required this.selfieVideo,
  });

  final Map<String, String> kycData;
  final File frontImage;
  final File backImage;
  final File selfieVideo;

  @override
  State<ReviewAndSubmitPage> createState() => _ReviewAndSubmitPageState();
}

class _ReviewAndSubmitPageState extends State<ReviewAndSubmitPage> {
  late Map<String, String> data; // editable copy
  late File frontImage, backImage, selfieVideo;
  final _fs = FirebaseService();
  bool _isSubmitting = false;
  final ValueNotifier<double> _uploadProgress = ValueNotifier<double>(0);

  @override
  void initState() {
    super.initState();

    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => Navigator.of(context).pushReplacementNamed('/login'),
      );
      return;
    }

    data = Map<String, String>.from(widget.kycData);
    frontImage = widget.frontImage;
    backImage = widget.backImage;
    selfieVideo = widget.selfieVideo;

    
  }

  @override
  void dispose() {
    _uploadProgress.dispose();
    super.dispose();
  }

  Future<void> _editField(String key, String label) async {
    if (key == 'dob') {
      final picked = await showDatePicker(
        context: context,
        initialDate: DateTime.tryParse(data[key] ?? '') ?? DateTime(2000),
        firstDate: DateTime(1900),
        lastDate: DateTime.now(),
      );
      if (picked != null && mounted) {
        setState(() => data[key] = DateFormat('yyyy-MM-dd').format(picked));
      }
      return;
    }

    final ctrl = TextEditingController(text: data[key]);
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('${tr('edit')} $label'),
        content: TextField(
          controller: ctrl,
          decoration: InputDecoration(labelText: label),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('cancel'))),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr('update'))),
        ],
      ),
    );
    if (ok == true && mounted) setState(() => data[key] = ctrl.text.trim());
    ctrl.dispose();
  }

  Future<void> _pickImage(bool isFront) async {
    final XFile? picked =
        await ImagePicker().pickImage(source: ImageSource.gallery);
    if (picked != null && mounted) {
      setState(() =>
          isFront ? frontImage = File(picked.path) : backImage = File(picked.path));
    }
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    setState(() => _isSubmitting = true);
    _uploadProgress.value = 0;

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      useRootNavigator: true,
      builder: (_) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        content: ValueListenableBuilder<double>(
          valueListenable: _uploadProgress,
          builder: (context, progress, child) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              const CircularProgressIndicator(color: Colors.orange),
              const SizedBox(height: 18),
              LinearProgressIndicator(
                value: progress == 0 ? null : progress,
                minHeight: 6,
                borderRadius: BorderRadius.circular(8),
                backgroundColor: Colors.black12,
                valueColor: const AlwaysStoppedAnimation<Color>(Colors.orange),
              ),
              const SizedBox(height: 10),
              Text('${(progress * 100).round()}%'),
            ],
          ),
        ),
      ),
    );

    try {
      await _fs.submitKYCData(
        userInfo: data,
        frontImage: frontImage,
        backImage: backImage,
        selfieVideo: selfieVideo,
        onProgress: (progress) => _uploadProgress.value = progress,
      );

      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: Text(tr('success')),
          content: Text(tr('kyc_success')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pushAndRemoveUntil(
                context,
                MaterialPageRoute(
                  builder: (_) => const HomeController(initialIndex: 2),
                ),
                (_) => false,
              ),
              child: Text(tr('go_home')),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${tr('submission_failed')}: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Widget _infoRow(String key, String label) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: const Color(0xFF171717),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white10),
        ),
        child: ListTile(
          dense: true,
          title: Text(label,
              style: const TextStyle(color: Colors.white54, fontSize: 12)),
          subtitle: Text(data[key] ?? '',
              style: const TextStyle(color: Colors.white, fontSize: 15)),
          trailing: IconButton(
            tooltip: tr('edit'),
            icon: const Icon(Icons.edit_outlined, color: Colors.orange),
            onPressed: _isSubmitting ? null : () => _editField(key, label),
          ),
        ),
      );

  Widget _imageCard(String key, File img, bool isFront) => Card(
        color: Colors.grey[900],
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr(key),
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, color: Colors.orange)),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.file(img, height: 180, fit: BoxFit.cover),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  icon: const Icon(Icons.edit, color: Colors.white70),
                  label: Text(tr('edit_image')),
                  onPressed: () => _pickImage(isFront),
                ),
              ),
            ],
          ),
        ),
      );

  Widget _videoCard() => Card(
  color: Colors.grey[900],
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
  child: Container(
    height: 180,
    alignment: Alignment.center,
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Icon(Icons.verified, size: 48, color: Colors.green),
        const SizedBox(height: 10),
        Text(
          tr('liveness_video_verified'),
          style: const TextStyle(
            color: Colors.green,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  ),
);


  @override
  Widget build(BuildContext context) {
    final green = Colors.orange;

    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0A),
      appBar: AppBar(
        title: Text(tr('review_submit')),
        backgroundColor: green,
      ),
      body: SafeArea(
  bottom: true,
  child: ListView(
    padding: const EdgeInsets.fromLTRB(20, 20, 20, 60),
    children: [
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF171717),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.orange.withOpacity(0.2)),
            ),
            child: Row(
              children: [
                const Icon(Icons.fact_check_outlined, color: Colors.orange, size: 28),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(tr('review_submit'),
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16)),
                ),
              ],
            ),
          ),
          _infoRow('fullName', tr('full_name')),
          _infoRow('dob', tr('date_of_birth')),
          _infoRow('placeOfBirth', tr('place_of_birth')),
          _infoRow('idNumber', tr('id_card_number')),
          _imageCard('front_image', frontImage, true),
          const SizedBox(height: 10),
          _imageCard('back_image', backImage, false),
          const SizedBox(height: 10),
          _videoCard(),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: green,
                foregroundColor: Colors.black,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
              icon: Icon(_isSubmitting ? Icons.hourglass_top : Icons.cloud_upload),
              label: Text(tr('submit_all')),
              onPressed: _isSubmitting ? null : _submit,
            ),
          ),
        ],
      ),
      ),
    );
  }
}


// body: ListView(