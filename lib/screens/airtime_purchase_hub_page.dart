import 'package:flutter/material.dart';
import 'package:mya_switch/screens/airtime_purchase_page.dart';
import 'package:mya_switch/widgets/wallet_service_navigation.dart';

/// Hosts the existing airtime form and its companion service navigation.
class AirtimePurchaseHubPage extends StatelessWidget {
  const AirtimePurchaseHubPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: WalletServiceNavigation(currentService: 'airtime'),
            ),
            const Expanded(child: AirtimePurchasePage()),
          ],
        ),
      ),
    );
  }
}
