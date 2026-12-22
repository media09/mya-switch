import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/services.dart';
import 'package:shimmer/shimmer.dart';
import 'recipient_details_page.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class EnterAmountPage extends StatefulWidget {
  final String countryName;
  final String countryCode;
  final String currencyCode;

  const EnterAmountPage({
    super.key,
    required this.countryName,
    required this.countryCode,
    required this.currencyCode,
  });

  @override
  State<EnterAmountPage> createState() => _EnterAmountPageState();
}

class _EnterAmountPageState extends State<EnterAmountPage> {
  final TextEditingController _amountController = TextEditingController();

  @override
void initState() {
  super.initState();
  _fetchRate();
}

  double? convertedAmount;
  double? feePercent;
bool _isFetchingFee = true;
  double? convertedBeforeFee;
  bool isLoading = false;
  double? _liveRate;
bool _isFetchingRate = true;
String? _loadError;
int _calculationVersion = 0;

Future<void> _fetchRate() async {
  try {
    final rateDoc = await FirebaseFirestore.instance
        .collection('exchange_rates')
        .doc(widget.currencyCode)
        .get();
    final rateValue = rateDoc.data()?['rate'];
    final rate = rateValue == null ? null : double.tryParse(rateValue.toString());

    final feeDoc = await FirebaseFirestore.instance
        .collection('fees')
        .doc('FiUJtTbIkhH9GFbMdssD')
        .get();
    final feeValue = feeDoc.data()?['money_transfer_fee'];
    final parsedFee = feeValue == null ? null : double.tryParse(feeValue.toString());

    if (!rateDoc.exists || rate == null || !rate.isFinite || rate <= 0) {
      throw Exception("rate_not_found");
    }
    if (!feeDoc.exists || parsedFee == null ||
        !parsedFee.isFinite || parsedFee < 0 || parsedFee >= 100) {
      throw Exception("invalid_transfer_fee");
    }

    _liveRate = rate;
    feePercent = parsedFee / 100;
    _loadError = null;
  } catch (e) {
    debugPrint("Verto rate/fee fetch failed: $e");
    _liveRate = null;
    feePercent = null;
    _loadError = "exchange_rate_or_fee_unavailable";
  }

  if (mounted) {
    setState(() {
      _isFetchingRate = false;
      _isFetchingFee = false;
    });
  }
}

  void _onAmountChanged(String value) async {
    final version = ++_calculationVersion;
    final amount = double.tryParse(value);

    if (amount == null || !amount.isFinite || amount < 5000 || amount > 100000000 ||
        _liveRate == null || feePercent == null) {
      if (mounted) {
        setState(() {
          convertedAmount = null;
          convertedBeforeFee = null;
          isLoading = false;
        });
      }
      return;
    }

    setState(() => isLoading = true);
    await Future.delayed(const Duration(milliseconds: 250));
    if (!mounted || version != _calculationVersion) return;

    // The transfer fee is deducted from the XAF amount before conversion.
    final feeXaf = (amount * feePercent!).floorToDouble();
    final gross = (amount * _liveRate! * 100).floor() / 100;
    final net = ((amount - feeXaf) * _liveRate! * 100).floor() / 100;

    setState(() {
      convertedBeforeFee = gross;
      convertedAmount = net;
      isLoading = false;
    });
  }

  @override
  void dispose() {
    _calculationVersion++;
    _amountController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const darkBg = Color(0xFF0F0F10);

    return Scaffold(
      backgroundColor: darkBg,
      appBar: AppBar(
        backgroundColor: darkBg,
        title: Text('enter_amount_title'.tr(),
            style: TextStyle(color: Colors.white)),
        iconTheme: const IconThemeData(color: Colors.white),
      ),
     body: Stack(
  children: [
    Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('you_send'.tr(),
                style: TextStyle(color: Colors.white70, fontSize: 14)),
            const SizedBox(height: 8),

            // 🔢 Amount Input
            TextField(
              controller: _amountController,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged: _onAmountChanged,
              style:
                  const TextStyle(fontSize: 28, color: Colors.white),
              decoration: InputDecoration(
                hintText: "0.00",
                hintStyle: const TextStyle(
                    color: Colors.white30, fontSize: 28),
                suffixText: "XAF",
                suffixStyle: const TextStyle(
                    color: Colors.white70, fontSize: 18),
                enabledBorder: const UnderlineInputBorder(
                    borderSide: BorderSide(color: Colors.white24)),
                focusedBorder: const UnderlineInputBorder(
                    borderSide: BorderSide(color: Colors.orange)),
              ),
            ),

            const SizedBox(height: 30),

            // ⏳ Loading shimmer
            if (isLoading)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: const Color(0xFF1E1E1F),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Shimmer.fromColors(
                  baseColor: Colors.grey.shade800,
                  highlightColor: Colors.grey.shade600,
                  child: Column(
                    crossAxisAlignment:
                        CrossAxisAlignment.start,
                    children: [
                      Container(
                          height: 16,
                          width: 100,
                          color: Colors.white),
                      const SizedBox(height: 10),
                      Container(
                          height: 28,
                          width: 150,
                          color: Colors.white),
                      const SizedBox(height: 14),
                      Container(
                          height: 14,
                          width: 120,
                          color: Colors.white),
                    ],
                  ),
                ),
              )

            // 💰 Result
            else if (convertedAmount != null)
              AnimatedOpacity(
                opacity: 1,
                duration: const Duration(milliseconds: 400),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E1E1F),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    Text('recipient_gets'.tr(),
        style: TextStyle(color: Colors.white70)),
    const SizedBox(height: 8),

    Text(
      "${convertedAmount!.toStringAsFixed(2)} ${widget.currencyCode}",
      style: const TextStyle(
          color: Colors.white,
          fontSize: 22,
          fontWeight: FontWeight.bold),
    ),

    const SizedBox(height: 12),

    Text(
      'full_conversion'.tr() + ': ${convertedBeforeFee!.toStringAsFixed(2)} ${widget.currencyCode}',
      style: const TextStyle(
          color: Colors.white70,
          fontSize: 14),
    ),

    const SizedBox(height: 6),

    Text(
      'transfer_fee_percent'.tr(namedArgs: {'percent': ((feePercent ?? 0) * 100).toStringAsFixed(0), 'amount': '${((double.tryParse(_amountController.text) ?? 0) * (feePercent ?? 0)).floor() }'}),
      style: const TextStyle(
          color: Colors.redAccent,
          fontSize: 13),
    ),

    const SizedBox(height: 10),

    Text(
      'exchange_rate_xaf'.tr(namedArgs: {'rate': _liveRate!.toStringAsFixed(6), 'currency': widget.currencyCode}),
      style: const TextStyle(
          color: Colors.white54,
          fontSize: 13),
    ),
  ],
)
                ),
              ),

            const Spacer(),

            // 🚀 Continue Button
            ElevatedButton(
              onPressed: (convertedAmount == null ||
        _liveRate == null ||
        feePercent == null)
                  ? null
                  : () {
                      double amount =
    double.tryParse(_amountController.text.trim()) ?? 0;

// 🔥 Enforce minimum AGAIN (final gate)
if (amount < 5000) {
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(
      content: Text("Minimum amount is 5000 XAF"),
      backgroundColor: Colors.red,
    ),
  );
  return;
}

// 🔥 FORCE 2 DECIMALS (NO ROUNDING)
amount = (amount * 100).floor() / 100;

                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) =>
                              RecipientDetailsPage(
                            country: widget.countryName,
                            countryCode: widget.countryCode,
                            sendCurrency: "XAF",
                            receiveCurrency:
                                widget.currencyCode,
                            sendAmount: amount,
                            convertedAmount:
                                convertedAmount ?? 0,
                                convertedBeforeFee: convertedBeforeFee ?? 0,
                           exchangeRate: _liveRate!,
                            feePercent: feePercent ?? 0,
                          ),
                        ),
                      );
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor:
                    const Color(0xFFFF7A00),
                minimumSize:
                    const Size(double.infinity, 55),
                shape: RoundedRectangleBorder(
                    borderRadius:
                        BorderRadius.circular(14)),
              ),
              child: Text('continue'.tr(),
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 18)),
            ),
          ],
        ),
       ),

    // 🔥 BLOCK SCREEN IF RATE NOT READY
    if (_isFetchingRate || _isFetchingFee)
      Container(
        color: Colors.black.withOpacity(0.9),
        child: const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: Colors.orange),
              SizedBox(height: 16),
              Text("Fetching rates and transfer fee...", style: TextStyle(color: Colors.white)),
            ],
          ),
        ),
      )
    else if (_loadError != null)
      Container(
        color: Colors.black.withOpacity(0.92),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.info_outline, color: Colors.orange, size: 40),
                const SizedBox(height: 12),
                Text(_loadError!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
                const SizedBox(height: 16),
                ElevatedButton(onPressed: () {
                  setState(() {
                    _isFetchingRate = true;
                    _isFetchingFee = true;
                    _loadError = null;
                  });
                  _fetchRate();
                }, child: Text('retry'.tr())),
              ],
            ),
          ),
        ),
      ),
  ],
),
    );
  }
}

// onPressed: (convertedAmount == null || _liveRate == null)