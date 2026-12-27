import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:easy_localization/easy_localization.dart';

class WithdrawalHistoryPage extends StatefulWidget {
  const WithdrawalHistoryPage({super.key});

  @override
  State<WithdrawalHistoryPage> createState() => _WithdrawalHistoryPageState();
}

class _WithdrawalHistoryPageState extends State<WithdrawalHistoryPage> {
  final _statusFilters = ['all', 'pending', 'processing', 'approved', 'paid', 'rejected', 'failed', 'refunded'];
  String _selectedStatus = 'all';

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      return const Center(child: Text("User not logged in"));
    }

    final withdrawalsRef = FirebaseFirestore.instance
        .collection('withdrawals')
        .where('user_id', isEqualTo: user.uid)
        .orderBy('timestamp', descending: true);

    final filteredQuery = _selectedStatus == 'all'
        ? withdrawalsRef
        : withdrawalsRef.where('status', isEqualTo: _selectedStatus);

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.primary,
        title: Text('withdrawal_history'.tr(), style: TextStyle(color: Theme.of(context).colorScheme.onPrimary)),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8),
            child: DropdownButtonFormField<String>(
              value: _selectedStatus,
              items: _statusFilters
                  .map((status) => DropdownMenuItem(
                        value: status,
                        child: Text(status.tr()),
                      ))
                  .toList(),
              onChanged: (val) => setState(() => _selectedStatus = val ?? 'all'),
              decoration: InputDecoration(
                labelText: 'filter_status'.tr(),
                filled: true,
                fillColor: Theme.of(context).colorScheme.surfaceContainerLow,
                labelStyle: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
              dropdownColor: Theme.of(context).colorScheme.surface,
              style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
            ),
          ),
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: filteredQuery.snapshots(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator(color: Colors.orange));
                }

                if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                  return Center(
                    child: Text('no_withdrawals_found'.tr(), style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                  );
                }

                final docs = snapshot.data!.docs;

                return ListView.separated(
                  padding: const EdgeInsets.all(16),
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemCount: docs.length,
                  itemBuilder: (_, index) {
                    final data = docs[index].data() as Map<String, dynamic>;
                    return GestureDetector(
                      onTap: () => _showDetailDialog(data),
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.grey[900],
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: _statusColor(data['status']),
                            width: 1.2,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(_statusIcon(data['status']), color: _statusColor(data['status']), size: 20),
                                const SizedBox(width: 8),
                                Text(
                                  data['status'].toString().tr(),
                                  style: TextStyle(color: _statusColor(data['status']), fontWeight: FontWeight.bold),
                                ),
                                const Spacer(),
                                Text(
                                  DateFormat.yMMMd().add_Hm().format(
                                    (data['timestamp'] as Timestamp?)?.toDate() ?? DateTime.now(),
                                  ),
                                  style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text('${'amount'.tr()}: ${data['base_amount']} XAF',
                                style: TextStyle(color: Theme.of(context).colorScheme.onSurface)),
                            Text('${'method'.tr()}: ${data['method']}',
                                style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                            Text('Fee: ${data['fee'] ?? 0} XAF · Total: ${data['total'] ?? data['base_amount'] ?? data['amount'] ?? 0} XAF', style: const TextStyle(color: Colors.white54)),
                            if ((data['rejection_reason'] ?? '').toString().isNotEmpty)
                              Text('Reason: ${data['rejection_reason']}', style: const TextStyle(color: Colors.redAccent)),
                            if ((data['payment_reference'] ?? '').toString().isNotEmpty)
                              Text('Reference: ${data['payment_reference']}', style: const TextStyle(color: Colors.white54)),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'approved':
      case 'paid':
        return Colors.green;
      case 'pending':
      case 'processing':
        return Colors.orange;
      case 'rejected':
      case 'failed':
        return Colors.red;
      case 'refunded':
        return Colors.blue;
      default:
        return Colors.white70;
    }
  }

  IconData _statusIcon(String status) {
    switch (status) {
      case 'approved':
      case 'paid':
        return Icons.check_circle;
      case 'pending':
      case 'processing':
        return Icons.hourglass_empty;
      case 'rejected':
      case 'failed':
        return Icons.cancel;
      case 'refunded':
        return Icons.currency_exchange;
      default:
        return Icons.info_outline;
    }
  }

  void _showDetailDialog(Map<String, dynamic> data) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: Theme.of(context).colorScheme.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('withdrawal_details'.tr(), style: TextStyle(color: Theme.of(context).colorScheme.onSurface)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _detailRow('amount'.tr(), '${data['base_amount']} XAF'),
            _detailRow('fee'.tr(), '${data['fee']} XAF'),
            _detailRow('total'.tr(), '${data['total']} XAF'),
            _detailRow('method'.tr(), data['method']),
            _detailRow('phone'.tr(), data['phone']),
            _detailRow('status'.tr(), data['status'].toString().tr()),
            _detailRow('Currency', data['currency']?.toString() ?? 'XAF'),
            _detailRow('Fee rate', '${data['fee_percent'] ?? '-'}%'),
            if ((data['rejection_reason'] ?? '').toString().isNotEmpty)
              _detailRow('Rejection reason', data['rejection_reason'].toString()),
            if ((data['payment_reference'] ?? '').toString().isNotEmpty)
              _detailRow('Payment reference', data['payment_reference'].toString()),
            _detailRow('requested_on'.tr(),
                DateFormat.yMMMd().add_Hm().format((data['timestamp'] as Timestamp?)?.toDate() ?? DateTime.now())),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('close'.tr(), style: TextStyle(color: Theme.of(context).colorScheme.primary)),
          ),
        ],
      ),
    );
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Expanded(child: Text(label, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant))),
          const SizedBox(width: 8),
          Text(value, style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }
}