import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

class BankTransferHistoryPage extends StatefulWidget {
  const BankTransferHistoryPage({super.key});

  @override
  State<BankTransferHistoryPage> createState() => _BankTransferHistoryPageState();
}

class _BankTransferHistoryPageState extends State<BankTransferHistoryPage> {
  final _searchController = TextEditingController();
  String _search = '';
  String _status = 'all';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  DateTime _dateOf(Map<String, dynamic> data) {
    final value = data['timestamp'] ?? data['created_at'];
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return DateTime.fromMillisecondsSinceEpoch(0);
  }

  String _maskAccount(String value) {
    if (value.length <= 4) return value.isEmpty ? '-' : value;
    return '•••• ' + value.substring(value.length - 4);
  }

  Color _statusColor(String status, ColorScheme scheme) {
    switch (status) {
      case 'approved':
      case 'successful':
        return Colors.green;
      case 'rejected':
      case 'failed':
        return scheme.error;
      case 'processing':
        return Colors.blue;
      default:
        return scheme.primary;
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    final scheme = Theme.of(context).colorScheme;
    if (user == null) {
      return Scaffold(
        appBar: AppBar(
        leading: IconButton(
          tooltip: 'back'.tr(),
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text('bank_transfer_history_title'.tr()),
      ),
        body: Center(child: Text('login_required'.tr())),
      );
    }

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'back'.tr(),
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text('bank_transfer_history_title'.tr()),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
            child: TextField(
              controller: _searchController,
              onChanged: (value) =>
                  setState(() => _search = value.trim().toLowerCase()),
              style: TextStyle(color: scheme.onSurface),
              decoration: InputDecoration(
                hintText: 'bank_transfer_search_hint'.tr(),
                prefixIcon: Icon(Icons.search_rounded,
                    color: scheme.onSurfaceVariant),
                filled: true,
                fillColor: scheme.surfaceContainerLow,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: scheme.outlineVariant),
                ),
              ),
            ),
          ),
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: ['all', 'pending', 'approved', 'rejected', 'failed']
                  .map((value) {
                final selected = _status == value;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(value == 'all' ? 'all'.tr() : value.tr()),
                    selected: selected,
                    onSelected: (_) => setState(() => _status = value),
                    selectedColor: scheme.primary,
                    backgroundColor: scheme.surfaceContainerLow,
                    labelStyle: TextStyle(
                      color: selected ? scheme.onPrimary : scheme.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                    side: BorderSide(
                      color: selected ? scheme.primary : scheme.outlineVariant,
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: FirebaseFirestore.instance
                  .collection('mtn_payments')
                  .where('user_id', isEqualTo: user.uid)
                  .snapshots(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'bank_transfer_history_load_failed'.tr(),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                    ),
                  );
                }

                final items = (snapshot.data?.docs ?? [])
                    .where((doc) =>
                        doc.data()['service_type'] == 'bank_transfer')
                    .map((doc) => <String, dynamic>{
                          ...doc.data(),
                          '_document_id': doc.id,
                        })
                    .where((tx) {
                      final status =
                          (tx['status'] ?? 'pending').toString().toLowerCase();
                      if (_status != 'all' && status != _status) return false;
                      if (_search.isEmpty) return true;
                      final fields = [
                        tx['bank'],
                        tx['bankHolder'],
                        tx['bankNumber'],
                        tx['transactionId'],
                        tx['_document_id'],
                        tx['note'],
                      ];
                      return fields.any((value) => (value ?? '')
                          .toString()
                          .toLowerCase()
                          .contains(_search));
                    })
                    .toList()
                  ..sort((a, b) => _dateOf(b).compareTo(_dateOf(a)));

                if (items.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.account_balance_outlined,
                              size: 48, color: scheme.onSurfaceVariant),
                          const SizedBox(height: 12),
                          Text(
                            'bank_transfer_no_transactions'.tr(),
                            textAlign: TextAlign.center,
                            style: TextStyle(color: scheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final tx = items[index];
                    final status =
                        (tx['status'] ?? 'pending').toString().toLowerCase();
                    final statusColor = _statusColor(status, scheme);
                    final amount = (tx['amount'] as num?)?.toDouble() ?? 0;
                    final fee = (tx['fee'] as num?)?.toDouble() ?? 0;
                    final total =
                        (tx['total'] as num?)?.toDouble() ?? amount + fee;
                    final bank = (tx['bank'] ?? '').toString();
                    final holder = (tx['bankHolder'] ?? '').toString();
                    final id = (tx['transactionId'] ?? tx['_document_id'] ?? '-')
                        .toString();
                    final date =
                        DateFormat.yMMMd().add_jm().format(_dateOf(tx));

                    return Card(
                      elevation: 0,
                      color: scheme.surface,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                        side: BorderSide(color: scheme.outlineVariant),
                      ),
                      child: ExpansionTile(
                        tilePadding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 8),
                        childrenPadding:
                            const EdgeInsets.fromLTRB(16, 0, 16, 16),
                        leading: CircleAvatar(
                          backgroundColor: scheme.primaryContainer,
                          child: Icon(Icons.account_balance_rounded,
                              color: scheme.onPrimaryContainer),
                        ),
                        title: Text(
                          bank.isEmpty ? 'bank_transfer'.tr() : bank,
                          style: TextStyle(
                            color: scheme.onSurface,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        subtitle: Padding(
                          padding: const EdgeInsets.only(top: 5),
                          child: Text(
                            date + '  •  ' + amount.toStringAsFixed(0) + ' XAF',
                            style: TextStyle(
                                color: scheme.onSurfaceVariant, fontSize: 12),
                          ),
                        ),
                        trailing: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: statusColor.withOpacity(.13),
                            borderRadius: BorderRadius.circular(30),
                          ),
                          child: Text(
                            status.tr(),
                            style: TextStyle(
                              color: statusColor,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        children: [
                          Divider(color: scheme.outlineVariant),
                          _detail(context, 'transaction_id'.tr(), id),
                          _detail(context, 'bankholder_name'.tr(),
                              holder.isEmpty ? '-' : holder),
                          _detail(context, 'bank_number'.tr(),
                              _maskAccount((tx['bankNumber'] ?? '').toString())),
                          _detail(context, 'amount'.tr(),
                              amount.toStringAsFixed(0) + ' XAF'),
                          _detail(context, 'fee'.tr(),
                              fee.toStringAsFixed(0) + ' XAF'),
                          Divider(color: scheme.outlineVariant),
                          _detail(context, 'total'.tr(),
                              total.toStringAsFixed(0) + ' XAF',
                              highlight: true),
                          if ((tx['note'] ?? '').toString().trim().isNotEmpty)
                            _detail(context, 'note_optional'.tr(),
                                tx['note'].toString()),
                          if ((tx['rejection_reason'] ?? '')
                              .toString()
                              .trim()
                              .isNotEmpty)
                            _detail(context, 'rejection_reason'.tr(),
                                tx['rejection_reason'].toString()),
                        ],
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

  Widget _detail(BuildContext context, String label, String value,
      {bool highlight = false}) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(label,
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                color: highlight ? scheme.primary : scheme.onSurface,
                fontWeight: highlight ? FontWeight.w800 : FontWeight.w500,
                fontSize: highlight ? 14 : 12,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
