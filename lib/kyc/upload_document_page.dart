import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:image_picker/image_picker.dart';

import 'selfie_video_page.dart';

class UploadDocumentPage extends StatefulWidget {
  final Map<String, String> kycData;
  const UploadDocumentPage({super.key, required this.kycData});

  @override
  State<UploadDocumentPage> createState() => _UploadDocumentPageState();
}

class _UploadDocumentPageState extends State<UploadDocumentPage> {
  final ImagePicker _picker = ImagePicker();
  User? _user;
  File? _front;
  File? _back;
  bool _saving = false;

  /* ─────────────────────── LIFECYCLE / AUTH ─────────────────────── */

  @override
  void initState() {
    super.initState();
    _user = FirebaseAuth.instance.currentUser;
    if (_user == null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => Navigator.of(context).pushReplacementNamed('/login'),
      );
    }
  }

  /* ───────────────────────── IMAGE PICKERS ──────────────────────── */

  Future<void> _pickImage(bool isFront) async {
    if (_user == null) return;

    final XFile? picked = await showModalBottomSheet<XFile?>(
      context: context,
      backgroundColor: const Color(0xFF1A1A1A),
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => _SourceSheet(picker: _picker),
    );

    if (picked != null && mounted) {
      setState(() {
        if (isFront) {
          _front = File(picked.path);
        } else {
          _back = File(picked.path);
        }
      });

      // when both images are available, persist progress immediately
      if (_front != null && _back != null) {
        await FirebaseFirestore.instance
            .collection('kyc')
            .doc(_user!.uid)
            .set({
          'step': 3,
          'updatedAt': FieldValue.serverTimestamp(),
          // just flags – actual upload happens later
          'docFrontReady': true,
          'docBackReady': true,
        }, SetOptions(merge: true));
      }
    }
  }

  /* ───────────────────────── NAVIGATION  ────────────────────────── */

  Future<void> _next() async {
    if (_front == null || _back == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('upload_both_images'))),
      );
      return;
    }

    if (_saving) return;
    setState(() => _saving = true);

    try {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => SelfieVideoPage(
            kycData: widget.kycData,
            frontImage: _front!,
            backImage: _back!,
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /* ─────────────────────────── UI HELPERS ───────────────────────── */

  Widget _card(String labelKey, File? file, bool isFront) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(tr(labelKey),
            style: const TextStyle(
                color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14)),
        const SizedBox(height: 10),
        InkWell(
          onTap: () => _pickImage(isFront),
          borderRadius: BorderRadius.circular(14),
          child: Container(
            height: 190,
            decoration: BoxDecoration(
              color: const Color(0xFF1F1F1F),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: file == null ? Colors.white24 : Colors.orange,
                width: 1.3,
              ),
            ),
            child: file == null
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.photo_camera_back,
                            color: Colors.white54, size: 36),
                        const SizedBox(height: 8),
                        Text(tr('upload_image'),
                            style: const TextStyle(color: Colors.white70)),
                      ],
                    ),
                  )
                : ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.file(file,
                        fit: BoxFit.cover, width: double.infinity),
                  ),
          ),
        ),
      ],
    );
  }

  /* ───────────────────────────── BUILD ──────────────────────────── */

  @override
  Widget build(BuildContext context) {
    if (_user == null) {
      return const Scaffold(
        backgroundColor: Color(0xFF0A0A0A),
        body: Center(child: CircularProgressIndicator(color: Colors.orange)),
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0A),
      appBar: AppBar(
        title: Text(tr('kyc_step_3'), style: const TextStyle(color: Colors.black)),
        backgroundColor: Colors.orange,
        iconTheme: const IconThemeData(color: Colors.black),
        elevation: 0,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 30),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr('upload_instruction'),
              style: const TextStyle(color: Colors.white, fontSize: 15),
            ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              margin: const EdgeInsets.only(bottom: 22),
              decoration: BoxDecoration(
                color: const Color(0xFF171717),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.orange.withOpacity(0.22)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(tr('kyc_step_3'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                      const Text('3 / 4', style: TextStyle(color: Colors.orange, fontWeight: FontWeight.w700)),
                    ],
                  ),
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: const LinearProgressIndicator(
                      value: 0.75,
                      minHeight: 5,
                      backgroundColor: Colors.white12,
                      valueColor: AlwaysStoppedAnimation<Color>(Colors.orange),
                    ),
                  ),
                ],
              ),
            ),
            _card('front_side', _front, true),
            const SizedBox(height: 24),
            _card('back_side', _back, false),
            const SizedBox(height: 32),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                icon: const Icon(Icons.arrow_forward),
                label: Text(tr('next')),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.orange,
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: _saving ? null : _next,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/* ──────────────────────── SOURCE CHOOSER ───────────────────────── */

class _SourceSheet extends StatelessWidget {
  final ImagePicker picker;
  const _SourceSheet({required this.picker});

  @override
  Widget build(BuildContext context) {
    Future<void> _pick(ImageSource src) async {
      Navigator.pop(context, await picker.pickImage(source: src));
    }

    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.photo_library, color: Colors.white),
            title: Text(tr('gallery'), style: const TextStyle(color: Colors.white)),
            onTap: () => _pick(ImageSource.gallery),
          ),
          ListTile(
            leading: const Icon(Icons.photo_camera, color: Colors.white),
            title: Text(tr('camera'), style: const TextStyle(color: Colors.white)),
            onTap: () => _pick(ImageSource.camera),
          ),
        ],
      ),
    );
  }
}
