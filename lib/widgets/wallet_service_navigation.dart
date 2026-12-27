import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:mya_switch/screens/airtime_purchase_hub_page.dart';
import 'package:mya_switch/screens/local_transfer_screen.dart';
import 'package:mya_switch/screens/wallet_service_history_page.dart';

class WalletServiceNavigation extends StatelessWidget {
  final String currentService;
  const WalletServiceNavigation({super.key, required this.currentService});

  @override
  Widget build(BuildContext context) {
    final isLocal = currentService == 'local_transfer';
    final scheme = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(
            isLocal ? 'local_transfer_title'.tr() : 'airtime_and_data'.tr(),
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              color: scheme.onSurface, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: FilledButton.tonalIcon(
              onPressed: () => Navigator.push(context, MaterialPageRoute(
                builder: (_) => isLocal
                    ? const AirtimePurchaseHubPage()
                    : const LocalTransferScreen())),
              icon: Icon(isLocal ? Icons.phone_android : Icons.swap_horiz, size: 18),
              label: Text(isLocal ? 'buy_airtime_action'.tr() : 'local_transfer_title'.tr(),
                  textAlign: TextAlign.center),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 46),
                padding: const EdgeInsets.symmetric(horizontal: 8)),
            )),
            const SizedBox(width: 8),
            Expanded(child: OutlinedButton.icon(
              onPressed: () => Navigator.push(context, MaterialPageRoute(
                builder: (_) => WalletServiceHistoryPage(serviceType: currentService))),
              icon: const Icon(Icons.history, size: 18),
              label: Text('view_history_action'.tr()),
              style: OutlinedButton.styleFrom(
                foregroundColor: scheme.primary,
                side: BorderSide(color: scheme.primary),
                minimumSize: const Size(0, 46),
                padding: const EdgeInsets.symmetric(horizontal: 8)),
            )),
          ]),
        ]),
      ),
    );
  }
}
