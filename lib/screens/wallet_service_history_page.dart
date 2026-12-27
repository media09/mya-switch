import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:intl/intl.dart';

class WalletServiceHistoryPage extends StatefulWidget {
  final String serviceType;
  const WalletServiceHistoryPage({super.key, required this.serviceType});
  @override
  State<WalletServiceHistoryPage> createState() => _WalletServiceHistoryPageState();
}

class _WalletServiceHistoryPageState extends State<WalletServiceHistoryPage> {
  final TextEditingController _searchController = TextEditingController();
  String _search = '';

  @override
  void dispose() { _searchController.dispose(); super.dispose(); }

  DateTime _dateOf(Map<String, dynamic> data) {
    final value = data['timestamp'] ?? data['created_at'];
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return DateTime.fromMillisecondsSinceEpoch(0);
  }

  @override
  Widget build(BuildContext context) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final scheme = Theme.of(context).colorScheme;
    final isAirtime = widget.serviceType == 'airtime';
    if (uid == null) return Scaffold(
      appBar: AppBar(title: Text('transaction_history'.tr())),
      body: Center(child: Text('Please sign in again.', style: TextStyle(color: scheme.onSurface))),
    );

    return Scaffold(
      appBar: AppBar(title: Text(isAirtime
          ? 'airtime_history_title'.tr()
          : 'local_transfer_history_title'.tr())),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            controller: _searchController,
            onChanged: (value) => setState(() => _search = value.trim().toLowerCase()),
            style: TextStyle(color: scheme.onSurface),
            decoration: InputDecoration(
              hintText: 'search_hint'.tr(),
              prefixIcon: Icon(Icons.search, color: scheme.onSurfaceVariant),
              filled: true, fillColor: scheme.surfaceContainerLow,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
            ),
          ),
        ),
        Expanded(child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance.collection('mtn_payments')
              .where('user_id', isEqualTo: uid).snapshots(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) return Center(
              child: Padding(padding: const EdgeInsets.all(24),
                child: Text('prepaid_history_load_failed'.tr(),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: scheme.onSurfaceVariant))));
            final items = (snapshot.data?.docs ?? []).map((doc) => doc.data())
              .where((data) => data['service_type'] == widget.serviceType)
              .where((data) {
                if (_search.isEmpty) return true;
                final phone = (data['receiver_phone'] ?? '').toString().toLowerCase();
                final name = (data['receiver_name'] ?? '').toString().toLowerCase();
                final carrier = (data['carrier'] ?? '').toString().toLowerCase();
                return phone.contains(_search) || name.contains(_search) || carrier.contains(_search);
              }).toList()..sort((a,b) => _dateOf(b).compareTo(_dateOf(a)));
            if (items.isEmpty) return Center(
              child: Text('no_wallet_service_transactions'.tr(),
                style: TextStyle(color: scheme.onSurfaceVariant)));
            return ListView.separated(
              padding: const EdgeInsets.fromLTRB(16,0,16,20),
              itemCount: items.length,
              separatorBuilder: (_,__) => const SizedBox(height:10),
              itemBuilder: (context,index) {
                final tx=items[index];
                final status=(tx['status'] ?? 'pending').toString().toLowerCase();
                final amount=(tx['amount'] as num?)?.toStringAsFixed(0) ?? '0';
                final fee=(tx['fee'] as num?)?.toStringAsFixed(0) ?? '0';
                final total=(tx['total'] as num?)?.toStringAsFixed(0) ?? amount;
                final date=_dateOf(tx);
                final statusColor = status == 'approved' || status == 'successful'
                    ? Colors.green : status == 'rejected' || status == 'failed'
                    ? scheme.error : scheme.primary;
                return Card(
                  color: scheme.surface,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16),
                    side: BorderSide(color: scheme.outlineVariant)),
                  child: Padding(padding: const EdgeInsets.all(16),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        CircleAvatar(backgroundColor: scheme.primaryContainer,
                          child: Icon(isAirtime ? Icons.phone_android : Icons.swap_horiz,
                            color: scheme.onPrimaryContainer)),
                        const SizedBox(width:12),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(tx['receiver_phone']?.toString() ?? '-',
                            style: TextStyle(color: scheme.onSurface,fontWeight:FontWeight.w700)),
                          Text('${tx['carrier'] ?? '-'} • ${DateFormat.yMMMd().add_jm().format(date)}',
                            style: TextStyle(color:scheme.onSurfaceVariant,fontSize:12)),
                        ])),
                        Container(padding: const EdgeInsets.symmetric(horizontal:10,vertical:6),
                          decoration: BoxDecoration(color:statusColor.withOpacity(.14),
                            borderRadius:BorderRadius.circular(20)),
                          child: Text(status.toUpperCase(),style:TextStyle(
                            color:statusColor,fontWeight:FontWeight.w700,fontSize:11))),
                      ]),
                      const Divider(height:22),
                      _row(context,'amount'.tr(),'$amount XAF'),
                      _row(context,'fee'.tr(),'$fee XAF'),
                      _row(context,'total'.tr(),'$total XAF',strong:true),
                      if (!isAirtime && (tx['receiver_name'] ?? '').toString().isNotEmpty)
                        _row(context,'receiver_name'.tr(),tx['receiver_name'].toString()),
                    ]),
                  ),
                );
              },
            );
          },
        )),
      ]),
    );
  }

  Widget _row(BuildContext context,String label,String value,{bool strong=false}) {
    final scheme=Theme.of(context).colorScheme;
    return Padding(padding:const EdgeInsets.symmetric(vertical:3),
      child:Row(children:[
        Expanded(child:Text(label,style:TextStyle(color:scheme.onSurfaceVariant))),
        Text(value,style:TextStyle(color:strong?scheme.primary:scheme.onSurface,
          fontWeight:strong?FontWeight.w800:FontWeight.w500)),
      ]));
  }
}
