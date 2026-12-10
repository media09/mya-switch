import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';

class ProfileEditPage extends StatefulWidget {
  const ProfileEditPage({super.key});
  @override
  State<ProfileEditPage> createState() => _ProfileEditPageState();
}

class _ProfileEditPageState extends State<ProfileEditPage> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  bool _loading = true, _saving = false;
  String _email = '—', _phone = '—';
  User? get _user => FirebaseAuth.instance.currentUser;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    final user = _user;
    if (user == null) { if (mounted) setState(() => _loading = false); return; }
    try {
      final snapshot = await FirebaseFirestore.instance.collection('users').doc(user.uid).get();
      final data = snapshot.data() ?? <String, dynamic>{};
      _nameController.text = (data['fullName'] ?? user.displayName ?? '').toString();
      _email = (data['email'] ?? user.email ?? '—').toString();
      _phone = (data['phone'] ?? user.phoneNumber ?? '—').toString();
    } catch (_) {
      _nameController.text = user.displayName ?? '';
      _email = user.email ?? '—';
      _phone = user.phoneNumber ?? '—';
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    final user = _user;
    if (user == null) return;
    setState(() => _saving = true);
    try {
      final name = _nameController.text.trim();
      await FirebaseFirestore.instance.collection('users').doc(user.uid).set({'fullName': name}, SetOptions(merge: true));
      await user.updateDisplayName(name);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('profile_updated'.tr())));
      Navigator.pop(context, true);
    } on FirebaseException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message ?? 'something_went_wrong'.tr())));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('something_went_wrong'.tr())));
    } finally { if (mounted) setState(() => _saving = false); }
  }

  @override
  void dispose() { _nameController.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFF0A0A0A),
    appBar: AppBar(backgroundColor: Colors.orange, foregroundColor: Colors.black, title: Text('personal_information'.tr())),
    body: _loading ? const Center(child: CircularProgressIndicator(color: Colors.orange))
      : ListView(padding: const EdgeInsets.all(20), children: [
        Text('edit_profile_note'.tr(), style: const TextStyle(color: Colors.white60)),
        const SizedBox(height: 20),
        Form(key: _formKey, child: TextFormField(
          controller: _nameController, textCapitalization: TextCapitalization.words,
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(labelText: 'full_name'.tr(), labelStyle: const TextStyle(color: Colors.white70),
            filled: true, fillColor: const Color(0xFF171717), border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
          validator: (value) => value == null || value.trim().length < 2 ? 'please_enter_full_name'.tr() : null,
        )),
        const SizedBox(height: 14),
        _readOnlyField('email'.tr(), _email),
        const SizedBox(height: 14),
        _readOnlyField('phone'.tr(), _phone),
        const SizedBox(height: 24),
        ElevatedButton.icon(onPressed: _saving ? null : _save,
          icon: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black)) : const Icon(Icons.save),
          label: Text(_saving ? 'saving'.tr() : 'save'.tr()),
          style: ElevatedButton.styleFrom(backgroundColor: Colors.orange, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(vertical: 14))),
      ]),
  );

  Widget _readOnlyField(String label, String value) => Container(
    padding: const EdgeInsets.all(14), decoration: BoxDecoration(color: const Color(0xFF171717), borderRadius: BorderRadius.circular(12)),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: const TextStyle(color: Colors.white54, fontSize: 12)),
      const SizedBox(height: 5), Text(value, style: const TextStyle(color: Colors.white)),
    ]),
  );
}
