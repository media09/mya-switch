import 'package:flutter/material.dart';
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

Future<void> _fetchRate() async {
  try {
    // 🔥 FETCH EXCHANGE RATE
    final rateDoc = await FirebaseFirestore.instance
        .collection('exchange_rates')
        .doc(widget.currencyCode)
        .get();

    if (!rateDoc.exists) {
      throw Exception("rate_not_found");
    }

    final rateData = rateDoc.data()!;
    final rate = rateData['rate'];

    if (rate == null || rate <= 0) {
      throw Exception("invalid_rate");
    }

    // 🔥 FETCH MONEY TRANSFER FEE
    final feeDoc = await FirebaseFirestore.instance
        .collection('fees')
        .doc('FiUJtTbIkhH9GFbMdssD')
        .get();

    if (!feeDoc.exists) {
      throw Exception("fee_doc_not_found");
    }

    final feeData = feeDoc.data()!;
    final feeValue = feeData['money_transfer_fee'];

    if (feeValue == null) {
      throw Exception("fee_not_found");
    }

    final parsedFee =
        double.tryParse(feeValue.toString());

    if (parsedFee == null || parsedFee <= 0) {
      throw Exception("invalid_fee");
    }

    // 🔥 CONVERT % TO DECIMAL
    // 3 => 0.03
    feePercent = parsedFee / 100;

    _liveRate = (rate as num).toDouble();
  } catch (e) {
    print("❌ FETCH ERROR: $e");

    // 🚫 STOP EVERYTHING
    _liveRate = null;
    feePercent = null;
  }

  setState(() {
    _isFetchingRate = false;
    _isFetchingFee = false;
  });
}

  void _onAmountChanged(String value) async {
    if (isLoading) return;
    final amount = double.tryParse(value);

    // ❌ Invalid input
    if (amount == null || amount <= 0) {
      setState(() {
        convertedAmount = null;
        isLoading = false;
      });
      return;
    }

    // ⚠️ Minimum validation  _onAmountChanged
    if (amount < 5000) {
  setState(() {
    convertedAmount = null;
    isLoading = false;
  });
  return;
}

    setState(() => isLoading = true);

    await Future.delayed(const Duration(milliseconds: 600));

    // 🔥 Get rate based on currency
    if (_liveRate == null) {
  setState(() => isLoading = false);
  return;
}

double rate = _liveRate!;

    final converted = amount * rate;
if (feePercent == null) {
  setState(() => isLoading = false);
  return;
}

final fee = converted * feePercent!;

// 🔥 Store BEFORE fee
double gross = (converted * 100).floor() / 100;

// 🔥 AFTER fee
double net = converted - fee;
net = (net * 100).floor() / 100;

setState(() {
  convertedBeforeFee = gross;
  convertedAmount = net;
  isLoading = false;
});
  }

  @override
  Widget build(BuildContext context) {
    const darkBg = Color(0xFF0F0F10);

    return Scaffold(
      backgroundColor: darkBg,
      appBar: AppBar(
        backgroundColor: darkBg,
        title: const Text("Enter Amount",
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
            const Text("You send",
                style: TextStyle(color: Colors.white70, fontSize: 14)),
            const SizedBox(height: 8),

            // 🔢 Amount Input
            TextField(
              controller: _amountController,
              keyboardType: TextInputType.number,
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
    const Text("Recipient gets",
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
      "Full conversion: ${convertedBeforeFee!.toStringAsFixed(2)} ${widget.currencyCode}",
      style: const TextStyle(
          color: Colors.white70,
          fontSize: 14),
    ),

    const SizedBox(height: 6),

    Text(
      "Transfer fee (${((feePercent ?? 0) * 100).toStringAsFixed(0)}%): "
      "- ${(convertedBeforeFee! - convertedAmount!).toStringAsFixed(2)} ${widget.currencyCode}",
      style: const TextStyle(
          color: Colors.redAccent,
          fontSize: 13),
    ),

    const SizedBox(height: 10),

    Text(
      "Rate: 1 XAF = ${_liveRate!.toStringAsFixed(6)} ${widget.currencyCode}",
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
              child: const Text("Continue",
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 18)),
            ),
          ],
        ),
       ),

    // 🔥 BLOCK SCREEN IF RATE NOT READY
    if (_isFetchingRate ||
    _isFetchingFee ||
    _liveRate == null ||
    feePercent == null)
      Container(
        color: Colors.black.withOpacity(0.9),
        child: const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: Colors.orange),
              SizedBox(height: 16),
              Text(
                "Fetching rates and transfer fee...",
                style: TextStyle(color: Colors.white),
              ),
            ],
          ),
        ),
      ),
  ],
),
    );
  }
}

// onPressed: (convertedAmount == null || _liveRate == null)