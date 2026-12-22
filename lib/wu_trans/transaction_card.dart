import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';

class TransactionCard extends StatelessWidget {
  final Map<String, dynamic> tx;

  const TransactionCard({required this.tx, super.key});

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
      case 'processing':
        return tr('processing');
      case 'paid':
        return tr('paid');
      case 'failed':
        return tr('failed');
      case 'refunded':
        return tr('refunded');
      default:
        return status;
    }
  }

  @override
  Widget build(BuildContext context) {
    final type = tx['type'];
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
              type == 'send' ? Icons.send : Icons.call_received,
              color: Theme.of(context).primaryColor,
            ),
          ),
          title: Text("${tr('mtcn')}: ${tx['transactionId']}"),
          subtitle: Text(timestamp ?? ''),
          trailing: Chip(
            label: Text(_localizedStatus(status)),
            backgroundColor: _getStatusColor(status),
            labelStyle: const TextStyle(color: Colors.white),
          ),
          children: [
            ListTile(
              title: Text("${'amount'.tr()}: ${tx['amount']} XAF"),
              subtitle: Text("${'status'.tr()}: ${_localizedStatus(status)}"),
            ),
            if (type == 'send') ...[
              ListTile(
                title: Text("${'recipient'.tr()}: ${tx['recipient_name'] ?? tx['receiver_name'] ?? '-'}"),
                subtitle: Text("${tx['recipient_city'] ?? '-'} - ${tx['recipient_country'] ?? '-'}"),
              ),
              ListTile(
                title: Text("${tr('sender')}: ${tx['sender_name'] ?? tx['user_name'] ?? '-'}"),
                subtitle: Text("${tx['sender_phone'] ?? ''} · ${tx['sender_email'] ?? ''}"),
              ),
              ListTile(
                title: Text("${'total'.tr()}: ${tx['total']} XAF"),
                subtitle: Text("${'fee'.tr()}: ${tx['fee']} XAF"),
              ),
            ] else ...[
              ListTile(
                title: Text("${'sender'.tr()}: ${tx['sender_name'] ?? '-'}"),
                subtitle: Text("${tx['sender_country'] ?? '-'}"),
              ),
              ListTile(
                title: Text("${tr('receiver')}: ${tx['receiver_name'] ?? tx['user_name'] ?? '-'}"),
                subtitle: Text("${tx['receiver_email'] ?? ''}"),
              ),
              ListTile(
                title: Text("${'method'.tr()}: ${tx['receive_method']}"),
                subtitle: Text("${'phone'.tr()}: ${tx['receiver_phone']}"),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
