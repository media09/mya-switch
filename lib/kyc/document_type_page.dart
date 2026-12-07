import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';

import 'upload_document_page.dart';

class DocumentTypePage extends StatefulWidget {
  final Map<String, String> kycData;
  const DocumentTypePage({super.key, required this.kycData});

  @override
  State<DocumentTypePage> createState() => _DocumentTypePageState();
}

class _DocumentTypePageState extends State<DocumentTypePage> {
  User?        _user;
  bool         _loading = true;
  String?      _selected;               // id_card | passport | drivers_license

  /* ─────────────────────────── LIFECYCLE ─────────────────────────── */

  @override
  void initState() {
    super.initState();
    _user = FirebaseAuth.instance.currentUser;

    if (_user == null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => Navigator.of(context).pushReplacementNamed('/login'),
      );
      return;
    }
    _prefill();
  }

  Future<void> _prefill() async {
    final snap = await FirebaseFirestore.instance
        .collection('kyc')
        .doc(_user!.uid)
        .get();

    if (snap.exists) {
      _selected = (snap.data()!['documentTypeKey'] as String?) ?? _selected;
    }
    if (mounted) setState(() => _loading = false);
  }

  /* ──────────────────────────  HELPERS  ──────────────────────────── */

  Future<void> _choose(String key) async {
    setState(() => _selected = key);

    // merge into Firestore now, so progress is never lost
    await FirebaseFirestore.instance
        .collection('kyc')
        .doc(_user!.uid)
        .set({
          'documentTypeKey' : key,               // store logical key
          'documentType'    : tr(key),           // store localized label
          'step'            : 2,
          'updatedAt'       : FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));

    // update local map before pushing next page
    widget.kycData
      ..['documentTypeKey'] = key
      ..['documentType']    = tr(key);

    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => UploadDocumentPage(kycData: widget.kycData),
      ),
    );
  }

  /* ─────────────────────────────  UI  ────────────────────────────── */

  Widget _buildCard(String key) {
    final bool isSelected = key == _selected;
    return InkWell(
      onTap: () => _choose(key),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 16),
        margin : const EdgeInsets.only(bottom: 14),
        decoration: BoxDecoration(
          color: const Color(0xFF1A1A1A),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color : isSelected ? Colors.orange : Colors.white24,
            width : isSelected ? 2 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(
              isSelected ? Icons.radio_button_checked : Icons.radio_button_off,
              color: isSelected ? Colors.orange : Colors.white54,
            ),
            const SizedBox(width: 16),
            Text(
              tr(key),
              style: TextStyle(
                color: isSelected ? Colors.orange : Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_user == null || _loading) {
      return const Scaffold(
        backgroundColor: Color(0xFF0A0A0A),
        body: Center(child: CircularProgressIndicator(color: Colors.orange)),
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0A),
      appBar: AppBar(
        backgroundColor: Colors.orange,
        title: Text(tr('kyc_step_2'), style: const TextStyle(color: Colors.black)),
        iconTheme: const IconThemeData(color: Colors.black),
        elevation: 0,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 30),
        child: Column(
          children: [
            Text(
              tr('select_document_type'),
              style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 16),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            _buildCard('id_card'),
            _buildCard('passport'),
            _buildCard('drivers_license'),
          ],
        ),
      ),
    );
  }
}
