import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:country_picker/country_picker.dart';
import 'package:mya_switch/services/phone_auth_service.dart';
import 'otp_verification_page.dart';

class PhoneVerificationPage extends StatefulWidget {
  const PhoneVerificationPage({super.key});
  @override
  State<PhoneVerificationPage> createState() => _PhoneVerificationPageState();
}

class _PhoneVerificationPageState extends State<PhoneVerificationPage> {
  final _auth = FirebaseAuth.instance;
  final _phoneController = TextEditingController();
  Country _selectedCountry = Country.parse('CM');
  List<String> verifiedNumbers = [];
  String primaryPhone = '';
  bool primaryVerified = false;
  bool _loading = true;
  bool _verifying = false;
  String? _error;

  @override
  void initState() { super.initState(); _loadUserPhones(); }

  Future<void> _loadUserPhones() async {
    final user = _auth.currentUser;
    if (user == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final response = await FirebaseFunctions.instance
          .httpsCallable('getVerifiedPhoneStatus')
          .call();
      final data = Map<String, dynamic>.from(response.data as Map);
      final numbers = List<String>.from(data['verifiedPhones'] ?? const <String>[]);
      final primary = (data['primaryPhone'] ?? '').toString().trim();
      if (!mounted) return;
      setState(() {
        verifiedNumbers = numbers;
        primaryPhone = primary;
        primaryVerified = data['primaryVerified'] == true;
        _loading = false;
        _verifying = false;
        if (!primaryVerified && primary.isNotEmpty && _phoneController.text.isEmpty) {
          // Cameroon is the app's default market. Strip the country prefix
          // before placing the local number into the country-aware input.
          final normalizedPrimary = primary.replaceAll(RegExp(r'[^0-9+]'), '');
          if (normalizedPrimary.startsWith('+237')) {
            _selectedCountry = Country.parse('CM');
            _phoneController.text = normalizedPrimary.substring(4);
          } else if (normalizedPrimary.startsWith('237') && normalizedPrimary.length == 12) {
            _selectedCountry = Country.parse('CM');
            _phoneController.text = normalizedPrimary.substring(3);
          } else {
            _phoneController.text = normalizedPrimary.replaceFirst('+', '');
          }
        }
      });
    } catch (_) {
      if (mounted) setState(() { _loading = false; _error = 'something_went_wrong'.tr(); });
    }
  }

  String get _fullPhone => '+' + _selectedCountry.phoneCode +
      _phoneController.text.replaceAll(RegExp(r'[^0-9]'), '');

  String _normalizePhone(String value) {
    var digits = value.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length == 9) digits = '237' + digits;
    if (digits.startsWith('237')) return '+' + digits;
    return value.startsWith('+') ? '+' + digits : value;
  }

  Future<void> _checkAndSendCode() async {
    final digits = _phoneController.text.replaceAll(RegExp(r'[^0-9]'), '');
    final phone = _fullPhone;
    if (digits.length < 6 || digits.length > 14) {
      setState(() => _error = 'phone_number_invalid'.tr()); return;
    }
    if (!primaryVerified && _normalizePhone(phone) != _normalizePhone(primaryPhone)) {
      setState(() => _error = 'Verify your primary phone number first.'); return;
    }
    if (primaryVerified && verifiedNumbers.any((number) => _normalizePhone(number) == _normalizePhone(phone))) {
      setState(() => _error = 'phone_number_already_verified'.tr()); return;
    }
    if (primaryVerified && verifiedNumbers.length >= 3) {
      setState(() => _error = 'maximum_verified_phones'.tr()); return;
    }
    setState(() { _verifying = true; _error = null; });
    try {
      await PhoneAuthService.startVerification(
        phoneNumber: phone,
        onFailed: (error) {
          if (mounted) setState(() {
            _verifying = false;
            _error = error.message ?? 'phone_verification_failed'.tr();
          });
        },
        onAutoVerified: (credential) async {
          try {
            await PhoneAuthService.registerCredential(
              credential: credential,
              phoneNumber: phone,
            );
            await _loadUserPhones();
          } catch (error) {
            if (mounted) setState(() {
              _verifying = false;
              _error = error.toString();
            });
          }
        },
        onCodeSent: (verificationId) {
          if (!mounted) return;
          setState(() => _verifying = false);
          Navigator.push(context, MaterialPageRoute(builder: (_) => OtpVerificationPage(
            verificationId: verificationId,
            phoneNumber: phone,
            onVerified: _loadUserPhones,
          )));
        },
      );
    } catch (error) {
      if (mounted) setState(() { _verifying = false; _error = error.toString(); });
    }
  }

  Future<void> _removeNumber(String phone) async {
    final yes = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: Text('remove_verified_number'.tr()),
      content: Text('remove_verified_number_prompt'.tr(args: [phone])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('cancel'.tr())),
        TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text('remove'.tr())),
      ],
    ));
    if (yes != true) return;
    try {
      await FirebaseFunctions.instance.httpsCallable('removeVerifiedPhone')
          .call(<String, dynamic>{'phoneNumber': phone});
      await _loadUserPhones();
    } on FirebaseFunctionsException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message ?? 'something_went_wrong'.tr())));
    }
  }

  @override
  void dispose() { _phoneController.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    if (_loading) return Scaffold(body: Center(
      child: CircularProgressIndicator(color: Theme.of(context).colorScheme.primary)));
    final canAdd = primaryVerified && verifiedNumbers.length < 3;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.primary,
        title: Text('verified_phone_numbers'.tr(), style: const TextStyle(color: Colors.black)),
        iconTheme: const IconThemeData(color: Colors.black),
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (!primaryVerified) ...[
          const Icon(Icons.lock_outline, size: 42, color: Colors.orange),
          const SizedBox(height: 12),
          const Text('Verify the primary phone number saved during sign-up before managing additional numbers.',
            style: TextStyle(color: Colors.white), textAlign: TextAlign.center),
        ] else ...[
          Text('your_verified_numbers'.tr(),
            style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
          ...verifiedNumbers.map((number) => ListTile(
            leading: const Icon(Icons.verified, color: Colors.green),
            title: Text(number, style: const TextStyle(color: Colors.white)),
            subtitle: Text(_normalizePhone(number) == _normalizePhone(primaryPhone) ? 'Primary number' : 'Secondary number',
              style: const TextStyle(color: Colors.white60)),
            trailing: _normalizePhone(number) == _normalizePhone(primaryPhone) ? const Icon(Icons.lock, color: Colors.white54) :
              IconButton(icon: const Icon(Icons.delete, color: Colors.red),
                onPressed: _verifying ? null : () => _removeNumber(number)),
          )),
          if (!canAdd) Text('maximum_verified_phones'.tr(),
            style: const TextStyle(color: Colors.white70)),
        ],
        if (!primaryVerified || canAdd) ...[
          const SizedBox(height: 12),
          GestureDetector(
            onTap: _verifying ? null : () => showCountryPicker(
              context: context, showPhoneCode: true,
              onSelect: (country) => setState(() => _selectedCountry = country)),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
              decoration: BoxDecoration(
                border: Border.all(color: Theme.of(context).colorScheme.primaryContainer),
                borderRadius: BorderRadius.circular(8)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(_selectedCountry.flagEmoji + ' +' + _selectedCountry.phoneCode,
                  style: TextStyle(color: Theme.of(context).colorScheme.primaryContainer)),
                const Icon(Icons.arrow_drop_down, color: Colors.white),
              ]),
            ),
          ),
          const SizedBox(height: 10),
          TextField(controller: _phoneController, keyboardType: TextInputType.phone,
            style: const TextStyle(color: Colors.white), enabled: !_verifying,
            decoration: InputDecoration(hintText: 'phone_number'.tr(),
              hintStyle: const TextStyle(color: Colors.white54),
              errorText: _error, border: const OutlineInputBorder())),
          const SizedBox(height: 20),
          ElevatedButton(
            onPressed: _verifying ? null : _checkAndSendCode,
            style: ElevatedButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.primary),
            child: _verifying ? const SizedBox(width: 24, height: 24,
              child: CircularProgressIndicator(color: Colors.black, strokeWidth: 2)) :
              Text('verify_phone'.tr(), style: const TextStyle(color: Colors.black))),
        ],
      ]),
    );
  }
}
