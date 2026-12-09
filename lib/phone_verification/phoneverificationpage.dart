import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:country_picker/country_picker.dart';
import 'otp_verification_page.dart';

class PhoneVerificationPage extends StatefulWidget {
  const PhoneVerificationPage({super.key});

  @override
  State<PhoneVerificationPage> createState() => _PhoneVerificationPageState();
}

class _PhoneVerificationPageState extends State<PhoneVerificationPage> {
  final _auth = FirebaseAuth.instance;
  final _firestore = FirebaseFirestore.instance;

  final _phoneController = TextEditingController();
  Country _selectedCountry = Country.parse('CM');

  List<String> verifiedNumbers = [];
  bool _loading = true;
  bool _verifying = false;
  bool _otpPageOpened = false;
  bool _autoVerified = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadUserPhones();
  }

  Future<void> _loadUserPhones() async {
    final user = _auth.currentUser;
    if (user == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final userDoc = await _firestore.collection('users').doc(user.uid).get();
      final data = userDoc.data() ?? <String, dynamic>{};
      final phones = List<String>.from(data['verifiedPhones'] ?? const []);
      final unverifiedPhone = (data['phone'] ?? '').toString();
      if (!mounted) return;
      setState(() {
        verifiedNumbers = phones;
        _loading = false;
        if (phones.isEmpty && unverifiedPhone.isNotEmpty && _phoneController.text.isEmpty) {
          if (unverifiedPhone.startsWith('+')) {
            final country = Country.tryParse(unverifiedPhone);
            if (country != null) {
              _selectedCountry = country;
              _phoneController.text = unverifiedPhone.replaceFirst('+${country.phoneCode}', '');
            } else {
              _phoneController.text = unverifiedPhone;
            }
          } else {
            _phoneController.text = unverifiedPhone;
          }
        }
      });
    } catch (_) {
      if (mounted) setState(() { _loading = false; _error = 'something_went_wrong'.tr(); });
    }
  }
  Future<void> _checkAndSendCode() async {
    final rawPhone = _phoneController.text.replaceAll(RegExp(r'[^0-9]'), '');
    final fullPhone = '+${_selectedCountry.phoneCode}$rawPhone';

    if (rawPhone.isEmpty || rawPhone.length < 6) {
      setState(() => _error = 'Please enter a valid phone number');
      return;
    }

    setState(() {
      _verifying = true;
      _otpPageOpened = false;
      _autoVerified = false;
      _error = null;
    });

    try {
      final query = await _firestore
          .collection('users')
          .where('verifiedPhones', arrayContains: fullPhone)
          .get();
      if (!mounted) return;
      if (verifiedNumbers.contains(fullPhone)) {
        setState(() { _error = 'This number is already verified on your account'; _verifying = false; });
        return;
      }

      if (query.docs.isNotEmpty) {
        setState(() {
          _error = 'This phone number is already used by another account';
          _verifying = false;
        });
        return;
      }

      await FirebaseAuth.instance.verifyPhoneNumber(
        phoneNumber: fullPhone,
        verificationCompleted: (credential) async {
          if (_otpPageOpened || _autoVerified) return;
          _autoVerified = true;
          try {
            final activeUser = _auth.currentUser;
            if (activeUser == null) return;
            await activeUser.updatePhoneNumber(credential);
            final userDoc = _firestore.collection('users').doc(activeUser.uid);
            await userDoc.set({'verifiedPhones': FieldValue.arrayUnion([fullPhone])}, SetOptions(merge: true));
            if (verifiedNumbers.isEmpty) await userDoc.set({'phone': fullPhone}, SetOptions(merge: true));
            if (mounted) await _loadUserPhones();
          } on FirebaseAuthException catch (e) {
            _autoVerified = false;
            if (mounted) setState(() { _error = e.message ?? 'verification_failed'.tr(); _verifying = false; });
          }
        },
        verificationFailed: (e) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Verification failed: ${e.message}')),
          );
          setState(() => _verifying = false);
        },
        codeSent: (verificationId, resendToken) {
          if (!mounted || _autoVerified) return;
          _otpPageOpened = true;
          setState(() => _verifying = false);

          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => OtpVerificationPage(
                verificationId: verificationId,
                phoneNumber: fullPhone,
                onVerified: () async {
                  final userDoc = _firestore.collection('users').doc(_auth.currentUser!.uid);

                  await userDoc.set({
                    'verifiedPhones': FieldValue.arrayUnion([fullPhone])
                  }, SetOptions(merge: true));

                  final userSnap = await userDoc.get();
                  final data = userSnap.data();
                  if (data != null && (data['phone'] ?? '') == fullPhone) {
                    // Already matches
                  } else if (verifiedNumbers.isEmpty) {
                    await userDoc.set({'phone': fullPhone}, SetOptions(merge: true));
                  }

                  _loadUserPhones();
                },
              ),
            ),
          );
        },
        codeAutoRetrievalTimeout: (verificationId) {},
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _verifying = false;
        _error = 'An error occurred, please try again';
      });
      print('Error: $e');
    }
  }

  @override
  void dispose() {
    _phoneController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        backgroundColor: const Color(0xFF0A0A0A),
        body: Center(
          child: CircularProgressIndicator(color: Theme.of(context).colorScheme.primary),
        ),
      );
    }

    final hasMaxPhones = verifiedNumbers.length >= 3;

    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0A),
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.primary,
        title: const Text('Phone Verification', style: TextStyle(color: Colors.black)),
        iconTheme: const IconThemeData(color: Colors.black),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (verifiedNumbers.isNotEmpty) ...[
              const Text(
                'Your Verified Numbers:',
                style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              ...verifiedNumbers.map((number) => ListTile(
                    leading: const Icon(Icons.check_circle, color: Colors.green),
                    title: Text(number, style: const TextStyle(color: Colors.white)),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete, color: Colors.red),
                      onPressed: () async {
                        final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
                          title: Text('remove_verified_number'.tr()),
                          content: Text('remove_verified_number_prompt'.tr(args: [number])),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('cancel'.tr())),
                            TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text('remove'.tr())),
                          ],
                        ));
                        if (confirmed != true || _auth.currentUser == null) return;
                        try {
                          await _firestore.collection('users').doc(_auth.currentUser!.uid).update({
                            'verifiedPhones': FieldValue.arrayRemove([number])
                          });
                          if (mounted) await _loadUserPhones();
                        } catch (_) {
                          if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('something_went_wrong'.tr())));
                        }
                      },
                    ),
                  )),
              const SizedBox(height: 20),
            ] else ...[
              const Text('You have no verified phone numbers yet.', style: TextStyle(color: Colors.white)),
              const SizedBox(height: 20),
            ],

            if (!hasMaxPhones) ...[
              if (verifiedNumbers.length < 3)
                Text(
                  verifiedNumbers.isEmpty
                      ? 'Enter a phone number to verify:'
                      : 'Add another phone number:',
                  style: TextStyle(color: Theme.of(context).colorScheme.primaryContainer),
                ),
              if (verifiedNumbers.length < 3) const SizedBox(height: 10),

              GestureDetector(
                onTap: () {
                  showCountryPicker(
                    context: context,
                    showPhoneCode: true,
                    onSelect: (Country country) {
                      setState(() => _selectedCountry = country);
                    },
                  );
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
                  decoration: BoxDecoration(
                    border: Border.all(color: Theme.of(context).colorScheme.primaryContainer),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('${_selectedCountry.flagEmoji} +${_selectedCountry.phoneCode}',
                          style: TextStyle(color: Theme.of(context).colorScheme.primaryContainer)),
                      const Icon(Icons.arrow_drop_down, color: Colors.white),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _phoneController,
                keyboardType: TextInputType.phone,
                style: const TextStyle(color: Colors.white),
                enabled: !_verifying,
                decoration: InputDecoration(
                  hintText: 'Phone Number',
                  hintStyle: const TextStyle(color: Colors.white54),
                  errorText: _error,
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 20),
              ElevatedButton(
                onPressed: _verifying ? null : _checkAndSendCode,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.primary,
                ),
                child: _verifying
                    ? const SizedBox(
                        width: 24, height: 24,
                        child: CircularProgressIndicator(
                            color: Colors.black, strokeWidth: 2))
                    : const Text('Verify Number', style: TextStyle(color: Colors.black)),
              ),
            ] else ...[
              const Text(
                'You have reached the maximum of 3 verified phone numbers.',
                style: TextStyle(color: Colors.white),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
