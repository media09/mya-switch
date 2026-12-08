import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';

class TransCard extends StatelessWidget {
  final Map<String, dynamic> tx;

  const TransCard({required this.tx, super.key});

  Color _getStatusColor(String status) {
    switch (status) {
      case 'approved':
        return Colors.green;
      case 'rejected':
        return Colors.red;
      case 'pending':
        return Colors.orange;
      default:
        return Colors.grey;
    }
  }
 
  // Helper method to localize status strings safely
  String _localizedStatus(String status) {
    switch (status) {
      case 'approved':
        return tr('approved');
      case 'pending':
        return tr('pending');
      case 'rejected':
        return tr('rejected');
      default:
        return status;
    }
  }

  @override
  Widget build(BuildContext context) {
    final card = tx['card'];
    final timestamp = tx['timestamp']?.toDate().toString().split('.')[0];
    final status = tx['status'] ?? 'pending';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Material(
        elevation: 3,
        borderRadius: BorderRadius.circular(15),
        color: Colors.white,
        child: ExpansionTile(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
          leading: CircleAvatar(
            backgroundColor: Theme.of(context).primaryColor.withOpacity(0.1),
            child: Icon(
              card == 'Access Prepaid Mastercard' ? Icons.send : Icons.call_received,
              color: Theme.of(context).primaryColor,
            ),
          ),
          title: Text("${'card_number'.tr()}: ${tx['cardNumber']}"),
          subtitle: Text(timestamp ?? ''),
          trailing: Chip(
            label: Text(_localizedStatus(status)),
            backgroundColor: _getStatusColor(status),
            labelStyle: const TextStyle(color: Colors.white),
          ),
          children: [
            ListTile(
              title: Text("${'amount'.tr()}: ${tx['amount']} XAF"),
            ),
            if (card == 'Access Prepaid Mastercard') ...[
              ListTile(
                title: Text("${'card'.tr()}: ${tx['card']}"),
                subtitle: Text("${'transaction_id'.tr()}: ${tx['transactionId']}"),
              ),
              ListTile(
                title: Text("${'cardholder_name'.tr()}: ${tx['cardHolder']}"),
                subtitle: Text("${'payment_method'.tr()}: ${tx['payment_method']}"),
              ),
              ListTile(
                title: Text("${'total'.tr()}: ${tx['total']} XAF"),
                subtitle: Text("${'fee'.tr()}: ${tx['fee']} XAF"),
              ),
            ] else ...[
              ListTile(
                title: Text("${'card'.tr()}: ${tx['card']}"),
                subtitle: Text("${'transaction_id'.tr()}: ${tx['transactionId']}"),
              ),
              ListTile(
                title: Text("${'cardholder_name'.tr()}: ${tx['cardHolder']}"),
                subtitle: Text("${'payment_method'.tr()}: ${tx['payment_method']}"),
              ),
              ListTile(
                title: Text("${'total'.tr()}: ${tx['total']} XAF"),
                subtitle: Text("${'fee'.tr()}: ${tx['fee']} XAF"),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
