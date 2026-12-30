import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class TransactionHistoryPage extends StatefulWidget {
  const TransactionHistoryPage({super.key});

  @override
  State<TransactionHistoryPage> createState() => _TransactionHistoryPageState();
}

class _TransactionHistoryPageState extends State<TransactionHistoryPage> {
  final user = FirebaseAuth.instance.currentUser;
  String selectedFilter = "all";
  String? expandedId;

  static const _filters = <String, String>{
    "all": "filter_all",
    "pending": "filter_pending",
    "processing": "filter_processing",
    "success": "filter_completed",
    "failed": "filter_failed",
  };

  @override
  Widget build(BuildContext context) {
    const darkBg = Color(0xFF0F0F10);
    if (user == null) {
      return const Scaffold(
        backgroundColor: darkBg,
        body: Center(child: Text('please_sign_in_transfers'.tr())),
      );
    }

    return Scaffold(
      backgroundColor: darkBg,
      appBar: AppBar(
        backgroundColor: darkBg,
        elevation: 0,
        title: Text('transfer_history_title'.tr()),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: _filters.entries.map((entry) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: _filterButton(entry.value.tr(), entry.key),
                  );
                }).toList(),
              ),
            ),
          ),
          Expanded(
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: FirebaseFirestore.instance
                  .collection('transactions')
                  .where('user_id', isEqualTo: user!.uid)
                  .orderBy('timestamp', descending: true)
                  .snapshots(),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'history_load_failed'.tr(),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white70),
                      ),
                    ),
                  );
                }
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(
                    child: CircularProgressIndicator(color: Colors.orange),
                  );
                }

                final docs = snapshot.data?.docs ?? [];
                final filtered = docs.where((doc) {
                  final status = (doc.data()['status'] ?? 'pending').toString().toLowerCase();
                  return selectedFilter == "all" || status == selectedFilter;
                }).toList();

                if (filtered.isEmpty) {
                  return Center(
                    child: Text('no_transfers_found'.tr(), style: const TextStyle(color: Colors.white54)),
                  );
                }

                return ListView.builder(
                  itemCount: filtered.length,
                  padding: const EdgeInsets.all(12),
                  itemBuilder: (context, index) {
                    final doc = filtered[index];
                    final data = doc.data();
                    return _transactionCard(data, doc.id, expandedId == doc.id);
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _filterButton(String label, String value) {
    final isActive = selectedFilter == value;
    return GestureDetector(
      onTap: () => setState(() => selectedFilter = value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: isActive ? Colors.orange : const Color(0xFF1E1E1F),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.orange),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isActive ? Colors.black : Colors.white,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }

  String _statusLabel(String status) {
    switch (status.toLowerCase()) {
      case 'pending': return 'transfer_status_pending'.tr();
      case 'processing': return 'transfer_status_processing'.tr();
      case 'success': return 'transfer_status_success'.tr();
      case 'failed': return 'transfer_status_failed'.tr();
      default: return status;
    }
  }

  Widget _transactionCard(Map<String, dynamic> data, String id, bool isExpanded) {
    final status = (data['status'] ?? 'pending').toString().toLowerCase();
    final statusColor = switch (status) {
      'success' => Colors.green,
      'failed' => Colors.red,
      'processing' => Colors.blueAccent,
      _ => Colors.orange,
    };
    final sendAmount = _number(data['send_amount']);
    final receiveAmount = _number(data['receive_amount']);
    final sendCurrency = (data['send_currency'] ?? 'XAF').toString();
    final receiveCurrency = (data['receive_currency'] ?? '').toString();
    final recipient = data['recipient_details'];
    final recipientMap = recipient is Map
        ? Map<String, dynamic>.from(recipient)
        : <String, dynamic>{};
    final timestamp = data['timestamp'];
    final dateLabel = timestamp is Timestamp
        ? MaterialLocalizations.of(context).formatMediumDate(timestamp.toDate())
        : 'date_unavailable'.tr();

    return GestureDetector(
      onTap: () => setState(() => expandedId = expandedId == id ? null : id),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFF1E1E1F),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: statusColor.withOpacity(0.25)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    "${sendAmount.toStringAsFixed(0)} $sendCurrency",
                    style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
                Text(_statusLabel(status), style: TextStyle(color: statusColor, fontWeight: FontWeight.bold)),
              ],
            ),
            const SizedBox(height: 6),
            Text('${'to_country'.tr(args: [(data['country'] ?? '-').toString()])}', style: const TextStyle(color: Colors.white70)),
            Text(dateLabel, style: const TextStyle(color: Colors.white38, fontSize: 12)),
            AnimatedCrossFade(
              duration: const Duration(milliseconds: 250),
              crossFadeState: isExpanded ? CrossFadeState.showSecond : CrossFadeState.showFirst,
              firstChild: const SizedBox(),
              secondChild: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Divider(color: Colors.white24, height: 24),
                  _row('recipient'.tr(), recipientMap.values.isEmpty ? "-" : recipientMap.values.first.toString()),
                  _row('method'.tr(), (data['payout_method'] ?? "-").toString()),
                  _row('transfer_fee_label'.tr(), "${_number(data['fee']).toStringAsFixed(2)} $sendCurrency"),
                  _row('wallet_debit'.tr(), "${_number(data['total']).toStringAsFixed(2)} $sendCurrency"),
                  _row('exchange_rate'.tr(), _number(data['exchange_rate']).toString()),
                  _row('recipient_gets_label'.tr(), "${receiveAmount.toStringAsFixed(2)} $receiveCurrency"),
                  if (data['payment_status'] != null)
                    _row('payout_status'.tr(), data['payment_status'].toString()),
                  if (status == 'failed' && data['failure_reason'] != null)
                    _row('reason'.tr(), data['failure_reason'].toString()),
                  _row('transaction_id'.tr(), id),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  double _number(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '') ?? 0;
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(label, style: const TextStyle(color: Colors.white54))),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: const TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}
