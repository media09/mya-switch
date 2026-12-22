import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'transfer_review_page.dart';

class RecipientDetailsPage extends StatefulWidget {
  final String country;
  final String countryCode;
  final String sendCurrency;
  final String receiveCurrency;
  final double sendAmount;
  final double convertedAmount;
  final double exchangeRate;
  final double feePercent;
  final double convertedBeforeFee;

  const RecipientDetailsPage({
    super.key,
    required this.country,
    required this.countryCode,
    required this.sendCurrency,
    required this.receiveCurrency,
    required this.sendAmount,
    required this.convertedAmount,
    required this.exchangeRate,
    required this.feePercent,
    required this.convertedBeforeFee,
  });

  @override
  State<RecipientDetailsPage> createState() => _RecipientDetailsPageState();
}

class _RecipientDetailsPageState extends State<RecipientDetailsPage>
    with SingleTickerProviderStateMixin {
  final Color darkBg = const Color(0xFF0F0F10);
  final Color accentOrange = const Color(0xFFFF7A00);

  final _formKey = GlobalKey<FormState>();

  String? selectedMethod;
  List<String> availableMethods = [];
  bool isLoading = true;

  final Map<String, TextEditingController> _controllers = {};

  /// 🔹 Static field definitions (for now)
  final Map<String, List<String>> methodFields = {
    'bank': ['Bank Name', 'Account Number', 'Beneficiary Name'],
    'bank_transfer': ['Bank Name', 'Account Number', 'Beneficiary Name'],
    'momo': ['Provider', 'Phone Number', 'Beneficiary Name'],
    'mobile_money': ['Provider', 'Phone Number', 'Beneficiary Name'],
    'mtn_momo': ['Provider', 'Phone Number', 'Beneficiary Name'],
    'om': ['Phone Number', 'Beneficiary Name'],
    'orange_money': ['Phone Number', 'Beneficiary Name'],
    'wallet': ['Wallet ID', 'Beneficiary Name'],
    'crypto': ['Wallet Address', 'Network', 'Beneficiary Name'],
  };

  @override
  void initState() {
    super.initState();
    fetchMethods();
  }

  Future<void> fetchMethods() async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('payout_methods')
          .doc(widget.countryCode)
          .get();

      if (doc.exists) {
        final data = doc.data()!;
        final methods = List<String>.from(data['methods'] ?? [])
            .map((method) => method.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '_'))
            .where(methodFields.containsKey)
            .toSet()
            .toList();

        if (!mounted) return;
        setState(() {
          availableMethods = methods;
          selectedMethod = methods.isNotEmpty ? methods.first : null;
          isLoading = false;
        });

        _setupControllers();
      } else {
        throw Exception("Country not found");
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => isLoading = false);
      _showSnack('failed_load_payout_methods'.tr(), isError: true);
    }
  }

  void _setupControllers() {
    for (var fields in methodFields.values) {
      for (var field in fields) {
        _controllers.putIfAbsent(field, () => TextEditingController());
      }
    }
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: isError ? Colors.redAccent : Colors.green,
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        content: Text(
          message,
          style: const TextStyle(color: Colors.white),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final double fee = widget.sendAmount * widget.feePercent;

    return Scaffold(
      backgroundColor: darkBg,
      appBar: AppBar(
        title: Text('recipient_details'.tr()),
        backgroundColor: darkBg,
        foregroundColor: Colors.white,
      ),
      body: isLoading
          ? const Center(child: CircularProgressIndicator())
          : selectedMethod == null
              ? Center(
                  child: Text(
                    'no_payout_methods_available'.tr(),
                    style: TextStyle(color: Colors.white),
                  ),
                )
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  physics: const BouncingScrollPhysics(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      /// 🔹 SUMMARY
                      _buildSummary(),

                      const SizedBox(height: 24),

                      /// 🔹 METHODS
                      _buildMethodSelector(),

                      const SizedBox(height: 24),

                      /// 🔹 FORM
                      _buildForm(fee),
                    ],
                  ),
                ),
    );
  }

  String _fieldLabel(String field) {
    switch (field) {
      case 'Bank Name': return 'bank_name'.tr();
      case 'Account Number': return 'account_number'.tr();
      case 'Beneficiary Name': return 'beneficiary_name'.tr();
      case 'Provider': return 'provider'.tr();
      case 'Phone Number': return 'phone_number_label'.tr();
      case 'Wallet ID': return 'wallet_id'.tr();
      case 'Wallet Address': return 'wallet_address'.tr();
      case 'Network': return 'network'.tr();
      default: return field;
    }
  }

  String _methodLabel(String method) {
    switch (method) {
      case 'bank':
      case 'bank_transfer': return 'bank_transfer'.tr();
      case 'momo':
      case 'mobile_money':
      case 'mtn_momo': return 'mobile_money'.tr();
      case 'om':
      case 'orange_money': return 'orange_money'.tr();
      case 'crypto': return 'cryptocurrency'.tr();
      case 'wallet': return 'wallet'.tr();
      default: return method.toUpperCase();
    }
  }

  Widget _buildSummary() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF1E1E1F),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('country_label'.tr(namedArgs: {'country': widget.country}),
              style: const TextStyle(color: Colors.white70)),
          Text(
            'you_send'.tr() + ': ${widget.sendAmount.toStringAsFixed(2)} ${widget.sendCurrency}',
            style: const TextStyle(color: Colors.white70),
          ),
          Text(
            'full_conversion'.tr() + ': ${widget.convertedBeforeFee.toStringAsFixed(2)} ${widget.receiveCurrency}',
            style: const TextStyle(color: Colors.white70),
          ),
          Text(
            'transfer_fee'.tr() + ': ${(widget.sendAmount * widget.feePercent).floor()} ${widget.sendCurrency}',
            style: const TextStyle(color: Colors.white70),
          ),
          Text(
            'wallet_debit'.tr() + ': ${widget.sendAmount.toStringAsFixed(0)} ${widget.sendCurrency}',
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
          ),
          Text(
            'recipient_gets'.tr() + ': ${widget.convertedAmount.toStringAsFixed(2)} ${widget.receiveCurrency}',
            style: const TextStyle(color: Colors.white70),
          ),
          Text(
            'exchange_rate'.tr() + ': 1 ${widget.sendCurrency} = ${widget.exchangeRate.toStringAsFixed(6)} ${widget.receiveCurrency}',
            style: const TextStyle(color: Colors.white54),
          ),
        ],
      ),
    );
  }

  Widget _buildMethodSelector() {
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: const Color(0xFF1E1E1F),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: availableMethods.map((method) {
          final isSelected = selectedMethod == method;

          return Expanded(
            child: GestureDetector(
              onTap: () {
                setState(() => selectedMethod = method);

                if (method == 'crypto') {
                  _showSnack(
                    'crypto_network_warning'.tr(),
                    isError: true,
                  );
                } else {
                  _showSnack('${_methodLabel(method)} ${'selected'.tr()}');
                }
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  color: isSelected ? accentOrange : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  method.toUpperCase(),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: isSelected ? Colors.white : Colors.white70,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildForm(double fee) {
    final fields = methodFields[selectedMethod] ?? [];

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      child: Form(
        key: _formKey,
        child: Column(
          key: ValueKey(selectedMethod),
          children: [
            ...fields.map((field) => Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: TextFormField(
                    controller: _controllers[field],
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      labelText: _fieldLabel(field),
                      labelStyle: const TextStyle(color: Colors.white70),
                      filled: true,
                      fillColor: const Color(0xFF1E1E1F),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    validator: (v) =>
                        v == null || v.trim().isEmpty ? 'required'.tr() : null,
                  ),
                )),

            const SizedBox(height: 10),

            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: accentOrange,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: () {
                  if (selectedMethod == null || !_formKey.currentState!.validate()) {
                    _showSnack('fill_all_required_fields'.tr(), isError: true);
                    return;
                  }

                  final details = <String, String>{};
                  for (var f in fields) {
                    details[f] = _controllers[f]!.text.trim();
                  }

                  _showSnack('processing_transfer'.tr());

                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => TransferReviewPage(
                        country: widget.country,
                        payoutMethod: selectedMethod!,
                        sendAmount: widget.sendAmount,
                        convertedBeforeFee: widget.convertedBeforeFee,
                        sendCurrency: widget.sendCurrency,
                        receiveCurrency: widget.receiveCurrency,
                        exchangeRate: widget.exchangeRate,
                        fee: fee,
                        recipientDetails: details,
                        receiveAmount: widget.convertedAmount,
                      ),
                    ),
                  );
                },
                child: Text(
                  'continue'.tr(),
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            )
          ],
        ),
      ),
    );
  }
}

// .doc(widget.country)