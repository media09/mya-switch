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
    final card = (tx['card'] ?? '').toString();
    final rawCardNumber = (tx['cardNumber'] ?? '').toString().replaceAll(RegExp(r'\\D'), '');
    final maskedCardNumber = rawCardNumber.length >= 4
        ? '•••• •••• •••• ${rawCardNumber.substring(rawCardNumber.length - 4)}'
        : '••••';
    final timestamp = tx['timestamp']?.toDate().toString().split('.')[0];
    final status = (tx['status'] ?? 'pending').toString();
    final amount = (tx['amount'] as num?)?.toDouble() ?? 0;
    final fee = (tx['fee'] as num?)?.toDouble() ?? 0;
    final total = (tx['total'] as num?)?.toDouble() ?? amount + fee;
    final isMastercard = card == 'Access Prepaid Mastercard';
    final rawPaymentMethod = (tx['payment_method'] ?? 'fund_account').toString();
    final paymentMethod = rawPaymentMethod == 'fund_account'
        ? tr('wallet_payment_source')
        : rawPaymentMethod == 'mtn_momo'
            ? tr('mtn_momo_legacy')
            : rawPaymentMethod;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xFF1B1B1B),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white10),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
          childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          leading: CircleAvatar(
            backgroundColor: Colors.orange.withOpacity(0.14),
            child: Icon(
              isMastercard ? Icons.credit_card_rounded : Icons.payment_rounded,
              color: Colors.orange,
            ),
          ),
          title: Text(
            "${'card_number'.tr()}: $maskedCardNumber",
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Text(timestamp ?? '', style: const TextStyle(color: Colors.white54, fontSize: 11)),
          ),
          trailing: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: _getStatusColor(status).withOpacity(0.16),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: _getStatusColor(status).withOpacity(0.55)),
            ),
            child: Text(
              _localizedStatus(status),
              style: TextStyle(color: _getStatusColor(status), fontWeight: FontWeight.bold, fontSize: 11),
            ),
          ),
          children: [
            const Divider(color: Colors.white12),
            _detailRow('card'.tr(), card),
            _detailRow('transaction_id'.tr(), (tx['transactionId'] ?? '-').toString()),
            _detailRow('cardholder_name'.tr(), (tx['cardHolder'] ?? '-').toString()),
            _detailRow('payment_method'.tr(), paymentMethod),
            _detailRow('amount'.tr(), '${amount.toStringAsFixed(0)} XAF'),
            _detailRow('fee'.tr(), '${fee.toStringAsFixed(0)} XAF'),
            const Divider(color: Colors.white12),
            _detailRow('total'.tr(), '${total.toStringAsFixed(0)} XAF', highlight: true),
            if ((tx['note'] ?? '').toString().trim().isNotEmpty)
              _detailRow('note_optional'.tr(), tx['note'].toString()),
          ],
        ),
      ),
    );
  }

  Widget _detailRow(String label, String value, {bool highlight = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(label, style: const TextStyle(color: Colors.white60, fontSize: 12))),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                color: highlight ? Colors.orange : Colors.white,
                fontWeight: highlight ? FontWeight.bold : FontWeight.w500,
                fontSize: highlight ? 14 : 12,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
