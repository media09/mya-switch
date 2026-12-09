import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:intl/intl.dart';

import 'document_type_page.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _formKey = GlobalKey<FormState>();

  final _fullNameController   = TextEditingController();
  final _dobController        = TextEditingController();
  final _birthPlaceController = TextEditingController();
  final _idCardController     = TextEditingController();

  User? _user;
  bool _loading = true;
  bool _alreadySubmitted = false;
  bool _saving = false;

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

    _checkKYCSubmission();
  }

  // 🔍 Check if user has a KYC submission in `kyc_submissions`
  Future<void> _checkKYCSubmission() async {
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('kyc_submissions')
          .where('user_id', isEqualTo: _user!.uid)
          .orderBy('timestamp', descending: true)
          .limit(1)
          .get();

      if (snapshot.docs.isNotEmpty) {
        final status = (snapshot.docs.first.data()['kycstatus'] ?? '')
            .toString()
            .trim()
            .toLowerCase();
        // A rejected application may be corrected and submitted again.
        // Pending, approved, and unknown states remain protected from duplicates.
        _alreadySubmitted = status != 'rejected';
      }
      if (!_alreadySubmitted) {
        await _prefillFromFirestore();
      }
    } catch (e) {
      print('Error checking KYC submission: $e');
    }

    if (mounted) setState(() => _loading = false);
  }

  Future<void> _prefillFromFirestore() async {
    final snap = await FirebaseFirestore.instance
        .collection('kyc')
        .doc(_user!.uid)
        .get();

    if (snap.exists) {
      final data = snap.data()!;
     _fullNameController.text   = (data['fullName'] ?? '').toString();
_dobController.text        = (data['dob'] ?? '').toString();
_birthPlaceController.text = (data['placeOfBirth'] ?? '').toString();
_idCardController.text     = (data['idNumber'] ?? '').toString();

    }
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(2000),
      firstDate : DateTime(1900),
      lastDate  : DateTime.now(),
    );
    if (picked != null) {
      _dobController.text = DateFormat('yyyy-MM-dd').format(picked);
    }
  }

  Future<void> _next() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() => _saving = true);

   final stepData = {
  'fullName'        : _fullNameController.text.trim(),
  'dob'             : _dobController.text.trim(),
  'placeOfBirth'    : _birthPlaceController.text.trim(),
  'idNumber'        : _idCardController.text.trim(),
  'step'            : 1,
  'updatedAt'       : FieldValue.serverTimestamp(),
};


    try {
      await FirebaseFirestore.instance
          .collection('kyc')
          .doc(_user!.uid)
          .set(stepData, SetOptions(merge: true));

      await FirebaseFirestore.instance
          .collection('users')
          .doc(_user!.uid)
          .set({'kycstatus': 'pending'}, SetOptions(merge: true));

      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => DocumentTypePage(
            kycData: Map<String, String>.from(
              stepData.map((k, v) => MapEntry(k, v.toString())),
            ),
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${tr('submission_failed')}: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _fullNameController.dispose();
    _dobController.dispose();
    _birthPlaceController.dispose();
    _idCardController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_user == null || _loading) {
      return const Scaffold(
        backgroundColor: Color(0xFF0A0A0A),
        body: Center(child: CircularProgressIndicator(color: Colors.orange)),
      );
    }

    final inputDecoration = InputDecoration(
      filled    : true,
      fillColor : const Color(0xFF1A1A1A),
      labelStyle: const TextStyle(color: Colors.white70),
      hintStyle: const TextStyle(color: Colors.white38),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Colors.white24),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Colors.orange, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Colors.redAccent),
      ),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    );

    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0A),
      appBar: AppBar(
        backgroundColor: Colors.orange,
        title: Text(tr('kyc_step_1'), style: const TextStyle(color: Colors.black)),
        iconTheme: const IconThemeData(color: Colors.black),
        elevation: 0,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Form(
            key: _formKey,
            child: Column(
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  margin: const EdgeInsets.only(bottom: 22),
                  decoration: BoxDecoration(
                    color: const Color(0xFF171717),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.orange.withOpacity(0.25)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          color: Colors.orange.withOpacity(0.14),
                          borderRadius: BorderRadius.circular(13),
                        ),
                        child: const Icon(Icons.verified_user_outlined, color: Colors.orange),
                      ),
                      const SizedBox(width: 13),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(tr('fill_personal_info'),
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                            const SizedBox(height: 5),
                            const Text('1 / 4  •  Identity information',
                              style: TextStyle(color: Colors.white54, fontSize: 12)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                TextFormField(
                  controller: _fullNameController,
                  style: const TextStyle(color: Colors.white),
                  decoration: inputDecoration.copyWith(labelText: tr('full_name')),
                  validator : (v) => v!.isEmpty ? tr('enter_full_name') : null,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller : _dobController,
                  readOnly   : true,
                  style      : const TextStyle(color: Colors.white),
                  decoration : inputDecoration.copyWith(
                    labelText : tr('date_of_birth'),
                    suffixIcon: const Icon(Icons.calendar_today, color: Colors.white54),
                  ),
                  onTap     : _pickDate,
                  validator : (v) => v!.isEmpty ? tr('select_dob') : null,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller : _birthPlaceController,
                  style      : const TextStyle(color: Colors.white),
                  decoration : inputDecoration.copyWith(labelText: tr('place_of_birth')),
                  validator  : (v) => v!.isEmpty ? tr('enter_place_of_birth') : null,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller : _idCardController,
                  style      : const TextStyle(color: Colors.white),
                  decoration : inputDecoration.copyWith(labelText: tr('id_card_number')),
                  validator  : (v) => v!.isEmpty ? tr('enter_id_card_number') : null,
                ),
                const SizedBox(height: 40),

                if (!_alreadySubmitted)
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.orange,
                        foregroundColor: Colors.black,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        padding: const EdgeInsets.symmetric(vertical: 16),
                      ),
                      onPressed: _saving ? null : _next,
                      child: _saving
                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black))
                          : Text(tr('next')),
                    ),
                  ),

                if (_alreadySubmitted)
                  Text(
                    tr('kyc_already_submitted'),
                    style: const TextStyle(color: Colors.white70, fontStyle: FontStyle.italic),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
