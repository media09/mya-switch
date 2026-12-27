import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:mya_switch/theme.dart';

class TransactionCard extends StatelessWidget {
  final Map<String, dynamic> tx;

  const TransactionCard({required this.tx, super.key});

  Color _getStatusColor(String status) {
    switch (status) {
      case 'approved':
      case 'paid':
        return MyaColors.success;
      case 'rejected':
      case 'failed':
        return MyaColors.danger;
      case 'pending':
      case 'processing':
        return MyaColors.brandDeep;
      default:
        return Colors.grey;
    }
  }

  String _localizedStatus(String status) {
    switch (status) {
      case 'approved':
        return tr('approved');
      case 'pending':
        return tr('pending');
      case 'rejected':
        return tr('rejected');
      case 'processing':
        return 'Processing';
      case 'paid':
        return 'Paid';
      case 'failed':
        return 'Failed';
      case 'refunded':
        return 'Refunded';
      default:
        return status;
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final type = tx['type'];
    final timestamp = tx['timestamp']?.toDate().toString().split('.')[0];
    final status = (tx['status'] ?? 'pending').toString();
    final statusColor = _getStatusColor(status);

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outline.withOpacity(.8)),
        boxShadow: Theme.of(context).brightness == Brightness.light
            ? [
                BoxShadow(
                  color: Colors.black.withOpacity(.04),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ]
            : const [],
      ),
      child: Theme(
        data: Theme.of(context).copyWith(
          dividerColor: Colors.transparent,
          splashColor: scheme.primary.withOpacity(.06),
          highlightColor: scheme.primary.withOpacity(.04),
        ),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
          childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          leading: CircleAvatar(
            backgroundColor: scheme.primary.withOpacity(.14),
            child: Icon(
              type == 'send' ? Icons.send_rounded : Icons.call_received_rounded,
              color: scheme.primary,
            ),
          ),
          title: Text(
            'MTCN: ${tx['transactionId'] ?? '-'}',
            style: TextStyle(
              color: scheme.onSurface,
              fontWeight: FontWeight.w700,
              fontSize: 13,
            ),
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Text(
              timestamp ?? '',
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 11),
            ),
          ),
          trailing: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: statusColor.withOpacity(.14),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: statusColor.withOpacity(.45)),
            ),
            child: Text(
              _localizedStatus(status),
              style: TextStyle(
                color: statusColor,
                fontWeight: FontWeight.w700,
                fontSize: 11,
              ),
            ),
          ),
          children: [
            Divider(color: scheme.outline.withOpacity(.7)),
            _detailRow(context, '${'amount'.tr()}:', '${tx['amount'] ?? '-'} XAF'),
            _detailRow(context, '${'status'.tr()}:', _localizedStatus(status)),
            if (type == 'send') ...[
              _detailRow(
                context,
                '${'recipient'.tr()}:',
                (tx['recipient_name'] ?? tx['receiver_name'] ?? '-').toString(),
              ),
              _detailRow(
                context,
                'Location:',
                '${tx['recipient_city'] ?? '-'} - ${tx['recipient_country'] ?? '-'}',
              ),
              _detailRow(
                context,
                'Sender:',
                (tx['sender_name'] ?? tx['user_name'] ?? '-').toString(),
              ),
              _detailRow(
                context,
                'Contact:',
                '${tx['sender_phone'] ?? ''} · ${tx['sender_email'] ?? ''}',
              ),
              _detailRow(context, '${'total'.tr()}:', '${tx['total'] ?? '-'} XAF', highlight: true),
              _detailRow(context, '${'fee'.tr()}:', '${tx['fee'] ?? '-'} XAF'),
            ] else ...[
              _detailRow(context, '${'sender'.tr()}:', (tx['sender_name'] ?? '-').toString()),
              _detailRow(context, 'Country:', (tx['sender_country'] ?? '-').toString()),
              _detailRow(
                context,
                'Receiver:',
                (tx['receiver_name'] ?? tx['user_name'] ?? '-').toString(),
              ),
              _detailRow(context, 'Email:', (tx['receiver_email'] ?? '-').toString()),
              _detailRow(context, '${'method'.tr()}:', (tx['receive_method'] ?? '-').toString()),
              _detailRow(context, '${'phone'.tr()}:', (tx['receiver_phone'] ?? '-').toString()),
            ],
          ],
        ),
      ),
    );
  }

  Widget _detailRow(
    BuildContext context,
    String label,
    String value, {
    bool highlight = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                color: highlight ? scheme.primary : scheme.onSurface,
                fontWeight: highlight ? FontWeight.w700 : FontWeight.w500,
                fontSize: highlight ? 14 : 12,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
