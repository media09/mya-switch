// SendMoneyHomePage.dart
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:mya_switch/screens/local_transfer_screen.dart';
import 'package:mya_switch/screens/airtime_purchase_page.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:easy_localization/easy_localization.dart';
import 'select_country_page.dart';
import 'transfer_review_page.dart';
import 'transaction_history_page.dart';
import 'package:mya_switch/kyc/home_screen.dart';

class SendMoneyHomePage extends StatefulWidget {
  const SendMoneyHomePage({Key? key}) : super(key: key);

  @override
  State<SendMoneyHomePage> createState() => _SendMoneyHomePageState();
}

class _SendMoneyHomePageState extends State<SendMoneyHomePage> {
  double? walletBalance;
  final user = FirebaseAuth.instance.currentUser;
  List<Map<String, dynamic>> countries = [];
Map<String, double> exchangeRates = {};

bool isLoadingData = true;
String kycStatus = 'unknown';
bool isCheckingKyc = true;
double? moneyTransferFee;
bool isFetchingFee = true;
String? _loadError;

  String balanceCurrency = 'XAF';
  String liveRate = 'Select a destination to view its current rate';
  String get rateSubtitle =>
    moneyTransferFee == null
        ? 'Loading transfer fee...'
        : 'Transfer Fee: ${moneyTransferFee!.toStringAsFixed(2)}% • Recipient payout is handled manually';

String? _getCurrencyFromFirestore(String countryName) {
  final match = countries.firstWhere(
    (c) => c["name"].toString().toLowerCase() ==
        countryName.toLowerCase(),
    orElse: () => <String, dynamic>{},
  );

  return match.isEmpty ? null : match["currency"];
}

double? _getRateFromFirestore(String currency) {
  return exchangeRates[currency];
}

  List<Map<String, dynamic>> recentRecipients = [];
  bool isLoadingRecipients = true;

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _recipientsSub;
  StreamSubscription? _balanceSub;
  StreamSubscription<User?>? _authSub;
  bool _isNavigating = false;

  @override
  void initState() {
    super.initState();
    _checkAuth();
    _listenToBalance();
    _loadAppData();
    _listenToRecentRecipients();
      _checkKycStatus();
  }

  Future<void> _checkKycStatus() async {
  if (user == null) {
    if (mounted) setState(() => isCheckingKyc = false);
    return;
  }

  try {
    final snapshot = await FirebaseFirestore.instance
        .collection('kyc_submissions')
        .where('user_id', isEqualTo: user!.uid)
        .orderBy('timestamp', descending: true)
        .limit(1)
        .get();

    if (snapshot.docs.isNotEmpty) {
      kycStatus = (snapshot.docs.first['kycstatus'] ?? '')
          .toString()
          .toLowerCase();
    } else {
      kycStatus = 'not submitted';
    }
  } catch (e) {
    print("🔥 KYC ERROR: $e");
    kycStatus = 'unknown';
  }

  if (mounted) setState(() => isCheckingKyc = false);
}

String _kycMessage() {
  switch (kycStatus) {
    case 'approved':
      return '';
    case 'pending':
      return 'Your KYC is under review. Please wait for approval.';
    case 'rejected':
      return 'Your KYC was rejected. Please resubmit your documents.';
    case 'not submitted':
      return 'You must complete KYC verification to use this feature.';
    default:
      return 'Unable to verify your KYC status. Try again later.';
  }
}

Future<void> _loadAppData() async {
  try {
    // 🔥 Fetch countries
    final countrySnapshot = await FirebaseFirestore.instance
        .collection('countries')
        .get();

    countries = countrySnapshot.docs.map((doc) {
      final data = doc.data();
      return {
        "name": data["name"] ?? "",
        "code": data["code"] ?? "",
        "currency": (data["currency"] ?? "").toString().toUpperCase(),
      };
    }).toList();

    // 🔥 Fetch exchange rates
    final rateSnapshot = await FirebaseFirestore.instance
        .collection('exchange_rates')
        .get();

    for (var doc in rateSnapshot.docs) {
      exchangeRates[doc.id.toUpperCase()] =
          (doc.data()['rate'] as num).toDouble();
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

    if (parsedFee == null || parsedFee < 0 || parsedFee >= 100) {
      throw Exception("invalid_fee");
    }

    moneyTransferFee = parsedFee;
    liveRate = 'Rates are calculated for each destination';
    _loadError = null;

  } catch (e) {
    print("🔥 LOAD ERROR: $e");

    // Block new transfers until the configuration can be loaded.
    moneyTransferFee = null;
    _loadError = 'Transfer configuration is temporarily unavailable. Please retry.';
  }

  if (!mounted) return;
  setState(() {
    isLoadingData = false;
    isFetchingFee = false;
  });
}

  void _checkAuth() {
    _authSub = FirebaseAuth.instance.authStateChanges().listen((user) {
      if (user == null && mounted) {
        Navigator.of(context).pushReplacementNamed('/login');
      }
    });
  }

void _listenToRecentRecipients() {
  if (user == null) {
    isLoadingRecipients = false;
    return;
  }

  // Quick Send is based on actual recent Verto transfers, not the
  // separate recipients shortcut cache, which can become stale.
  _recipientsSub = FirebaseFirestore.instance
      .collection('transactions')
      .where('user_id', isEqualTo: user!.uid)
      .orderBy('timestamp', descending: true)
      .limit(30)
      .snapshots()
      .listen(
    (snapshot) {
      if (!mounted) return;

      final latest = <Map<String, dynamic>>[];
      final seen = <String>{};

      for (final doc in snapshot.docs) {
        final data = doc.data();
        final rawDetails = data['recipient_details'];
        if (rawDetails is! Map) continue;

        final details = Map<String, dynamic>.from(rawDetails);
        if (details.isEmpty) continue;

        final country = (data['country'] ?? '').toString().trim();
        final method = (data['payout_method'] ?? '').toString();
        final sortedEntries = details.entries.toList()
          ..sort((a, b) => a.key.compareTo(b.key));
        final identity = '$country|$method|'
            '${sortedEntries.map((entry) => '${entry.key}:${entry.value}').join('|')}';

        if (!seen.add(identity)) continue;

        latest.add({
          'details': details,
          'country': country,
          'payout_method': method,
          'last_used': data['timestamp'],
        });

        if (latest.length == 4) break;
      }

      setState(() {
        recentRecipients = latest;
        isLoadingRecipients = false;
      });
    },
    onError: (Object error) {
      print("🔥 FIRESTORE QUICK SEND TRANSACTIONS STREAM ERROR: $error");
      if (!mounted) return;
      setState(() => isLoadingRecipients = false);
    },
  );
}

  void _listenToBalance() {
    if (user == null) return;

    _balanceSub = FirebaseFirestore.instance
        .collection('users')
        .doc(user!.uid)
        .snapshots()
        .listen((doc) {
      if (doc.exists && mounted) {
        setState(() {
          walletBalance =
              (doc.data()?['account_balance'] ?? 0).toDouble();
        });
      }
    });
  }

  @override
  void dispose() {
    _balanceSub?.cancel();
    _recipientsSub?.cancel();
    _authSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final darkBg = const Color(0xFF0F0F10);
    final accentOrange = const Color(0xFFFF7A00);

    return Scaffold(
      backgroundColor: darkBg,
      appBar: AppBar(
        backgroundColor: darkBg,
        elevation: 0,
        title: Text('send_money'.tr(),
            style: const TextStyle(color: Colors.white)),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.help_outline, color: Colors.white),
            onPressed: () async {
              final uri = Uri.parse('https://wa.me/237695027805');
              if (await canLaunchUrl(uri)) {
                await launchUrl(uri, mode: LaunchMode.externalApplication);
              }
            },
          ),
        ],
      ),
      body: Stack(
  children: [
      (isLoadingData || isFetchingFee)
    ? const Center(
        child: CircularProgressIndicator(color: Colors.orange),
      )
    : (_loadError != null || countries.isEmpty || exchangeRates.isEmpty || moneyTransferFee == null)
        ? Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.cloud_off, color: Colors.orange, size: 42),
                  const SizedBox(height: 12),
                  Text(
                    _loadError ?? 'Transfer configuration is incomplete.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white70),
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: () {
                      setState(() {
                        isLoadingData = true;
                        isFetchingFee = true;
                      });
                      _loadAppData();
                    },
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          )
    : SafeArea(
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          child: Padding(
            padding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                /// Balance Card
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E1E1F),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('available_balance'.tr(),
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 14)),
                      const SizedBox(height: 8),

                      /// 🔥 Animated balance
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 400),
                        child: walletBalance == null
                            ? Text('loading'.tr(),
                                key: const ValueKey('loading'))
                            : Text(
                                '${walletBalance!.toStringAsFixed(0)} $balanceCurrency',
                                key: ValueKey(walletBalance),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 32,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                      ),

                    ],
                  ),
                ),

                const SizedBox(height: 24),

                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _quickActionButton(
                      icon: Icons.public,
                      label: 'international'.tr(),
                      onTap: () {
  Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => const SelectCountryPage(),
    ),
  );
},
                    ),
                    _quickActionButton(
                      icon: Icons.money,
                      label: 'local'.tr(),
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const LocalTransferScreen()),
                        );
                      },
                    ),
                    _quickActionButton(
                      icon: Icons.swap_horiz,
                      label: 'exchange'.tr(),
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const SelectCountryPage()),
                        );
                      },
                    ),
                    _quickActionButton(
                      icon: Icons.history,
                      label: 'history'.tr(),
                      onTap: () {
  Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => const TransactionHistoryPage(),
    ),
  );
},
                    ),
                  ],
                ),

                const SizedBox(height: 16),

                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const AirtimePurchasePage(),
                        ),
                      );
                    },
                    icon: const Icon(Icons.phone_android),
                    label: const Text('Buy airtime'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: accentOrange,
                      side: BorderSide(color: accentOrange.withOpacity(0.7)),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                  ),
                ),

                const SizedBox(height: 24),

                /// Rate Card
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E1E1F),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('estimated_rate'.tr(),
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 14)),
                      const SizedBox(height: 8),
                      Text(liveRate,
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 20,
                              fontWeight: FontWeight.bold)),
                      const SizedBox(height: 6),
                      Text(rateSubtitle,
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 14)),
                      const SizedBox(height: 8),
                    ],
                  ),
                ),

                const SizedBox(height: 32),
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
                    onPressed: _isNavigating
                        ? null
                        : () async {
                            setState(() => _isNavigating = true);

                            await Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) =>
                                    const SelectCountryPage(),
                              ),
                            );

                            setState(() => _isNavigating = false);
                          },
                    child: _isNavigating
                        ? const CircularProgressIndicator(
                            color: Colors.black)
                        : Text('start_transfer'.tr(),
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold)),
                  ),
                ),

                const SizedBox(height: 20),

                /// Quick Send (UNCHANGED)
                /// 🔥 Quick Send (DYNAMIC FROM FIRESTORE)
Text('quick_send'.tr(),
    style: const TextStyle(color: Colors.white70)),

const SizedBox(height: 12),

if (isLoadingRecipients)
  const Center(
    child: CircularProgressIndicator(color: Colors.orange),
  )
else if (recentRecipients.isEmpty)
  Center(
    child: Text(
      "No recent recipients",
      style: TextStyle(color: Colors.white54),
    ),
  )
else
  SizedBox(
    height: 120,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      itemCount: recentRecipients.length,
      separatorBuilder: (_, __) => const SizedBox(width: 16),
      itemBuilder: (context, idx) {
        final data = recentRecipients[idx];

        final details = (data['details'] as Map<String, dynamic>? ?? {})
    .map((key, value) => MapEntry(key, value.toString()));
        final country = (data['country'] ?? '').toString().trim();
        final method = data['payout_method'] ?? '';

        final name = details.values.isNotEmpty
            ? details.values.first
            : "Recipient";

        return GestureDetector(
          onTap: () {
  final receiveCurrency =
    _getCurrencyFromFirestore(country);

if (receiveCurrency == null) {
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(
      content: Text("Currency not available"),
      backgroundColor: Colors.red,
    ),
  );
  return;
}

final rate = _getRateFromFirestore(receiveCurrency);

if (rate == null) {
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(
      content: Text("Exchange rate not available"),
      backgroundColor: Colors.red,
    ),
  );
  return;
}

  Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => TransferReviewPage(
        country: country,
        payoutMethod: method,
        sendAmount: 0, // 🔥 start empty (user will edit)
        convertedBeforeFee: 0,
        sendCurrency: 'XAF',
        receiveCurrency: receiveCurrency,
        exchangeRate: rate,
        fee: 0, // 🔥 will be calculated inside review page
        receiveAmount: 0,
        recipientDetails: details,
        isQuickSend: true, // 🔥 VERY IMPORTANT FLAG
      ),
    ),
  );
},
          child: Container(
            width: 100,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF1E1E1F),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                CircleAvatar(
                  radius: 20,
                  backgroundColor: Colors.orange.withOpacity(0.2),
                  child: const Icon(Icons.person,
                      color: Colors.orange),
                ),
                const SizedBox(height: 6),
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white),
                ),
                Text(
                  country,
                  style:
                      const TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ],
            ),
          ),
        );
      },
    ),
  ),

                const SizedBox(height: 40),
                Center(
                  child: Text(
                    'kyc_notice'.tr(),
                    style:
                        const TextStyle(color: Colors.white70),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      if (isCheckingKyc || kycStatus != 'approved')
  Container(
    color: Colors.black.withOpacity(0.9),
    child: Center(
      child: isCheckingKyc
          ? const CircularProgressIndicator(color: Colors.orange)
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.lock, color: Colors.orange, size: 40),
                const SizedBox(height: 16),

                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Text(
                    _kycMessage(),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                    ),
                  ),
                ),

                const SizedBox(height: 24),

                /// 🔥 ACTION BUTTON (ONLY WHEN NEEDED)
                if (kycStatus == 'not submitted' || kycStatus == 'rejected')
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.orange,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 24, vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const HomeScreen(),
                        ),
                      );
                    },
                    child: Text(
                      kycStatus == 'rejected'
                          ? 'Resubmit KYC'
                          : 'Complete KYC',
                      style: const TextStyle(color: Colors.black),
                    ),
                  ),

                const SizedBox(height: 12),

                /// 🔥 OPTIONAL: FOR PENDING STATE
                if (kycStatus == 'pending') ...[
  const SizedBox(height: 8),
  const Text(
    "You will be notified once approved.",
    style: TextStyle(color: Colors.white54),
    textAlign: TextAlign.center,
  ),
],
                           ],
            ),
          ),
        ),
      ],
    ),
    );
  }

  Widget _quickActionButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return Column(
      children: [
        Ink(
          decoration: const ShapeDecoration(
            color: Color(0xFF2A2A2B),
            shape: CircleBorder(),
          ),
          child: IconButton(
            icon: Icon(icon, color: Colors.white),
            onPressed: onTap,
          ),
        ),
        const SizedBox(height: 8),
        Text(label,
            style:
                const TextStyle(color: Colors.white70, fontSize: 12)),
      ],
    );
  }
}

