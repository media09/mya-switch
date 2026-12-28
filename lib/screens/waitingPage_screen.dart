import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';

class WaitingPage extends StatefulWidget {
  const WaitingPage({super.key});

  @override
  State<WaitingPage> createState() => _WaitingPageState();
}

class _WaitingPageState extends State<WaitingPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animationController;
  User? currentUser;

  @override
  void initState() {
    super.initState();

    _animationController = AnimationController(vsync: this, duration: const Duration(seconds: 1))..repeat(reverse: true);
    currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser == null) {
      WidgetsBinding.instance.addPostFrameCallback(
          (_) => Navigator.of(context).pushReplacementNamed('/login'));
      return;
    }
 
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (currentUser == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.primary,
        title: Text(
          'pending_transactions'.tr(),
          style: TextStyle(color: Theme.of(context).colorScheme.onPrimary),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildSectionTitle('mtn_payments'.tr()),
            _buildTransactionStream(
              collection: 'mtn_payments',
              filterField: 'user_id',
              statusField: 'status',
              typeLabel: 'MTN MoMo',
            ),
            const SizedBox(height: 20),
            _buildSectionTitle('withdraw_funds1'.tr()),
            _buildTransactionStream(
              collection: 'withdrawals',
              filterField: 'user_id',
              statusField: 'status',
              typeLabel: 'Withdraw Funds',
            ),
            const SizedBox(height: 20),
            _buildSectionTitle('western_union_sent'.tr()),
            _buildTransactionStream(
              collection: 'west_union',
              filterField: 'user_id',
              statusField: 'status',
              typeLabel: 'Western Union (Sent)',
              paymentMethods: ['momo', 'fund_account'],
            ),
            const SizedBox(height: 20),
            _buildSectionTitle('western_union_received'.tr()),
            _buildTransactionStream(
              collection: 'west_union',
              filterField: 'user_id',
              statusField: 'status',
              typeLabel: 'Western Union (Received)',
              additionalFilter: {'destination': 'fund'},
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        title,
        style: const TextStyle(
          color: Colors.orange,
          fontSize: 18,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _buildTransactionStream({
    required String collection,
    required String filterField,
    required String statusField,
    required String typeLabel,
    Map<String, dynamic>? additionalFilter,
    List<String>? paymentMethods,
  }) {
Query<Map<String, dynamic>> finalQuery = FirebaseFirestore.instance
    .collection(collection)
    .withConverter<Map<String, dynamic>>(
      fromFirestore: (snapshot, _) => snapshot.data()!,
      toFirestore: (data, _) => data,
    )
        .where(filterField, isEqualTo: currentUser!.uid)
        .where(statusField, isEqualTo: 'pending')
        .orderBy('timestamp', descending: true);

    if (paymentMethods != null && paymentMethods.isNotEmpty) {
      finalQuery = finalQuery.where('payment_method', whereIn: paymentMethods);
    }

    if (additionalFilter != null) {
      for (var entry in additionalFilter.entries) {
        finalQuery = finalQuery.where(entry.key, isEqualTo: entry.value);
      }
    }

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: finalQuery.snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(
            child: CircularProgressIndicator(color: Colors.orange),
          );
        }

        if (snapshot.hasError) {
          return Center(child: Text('error_loading_transactions'.tr(args: [snapshot.error.toString()]),
            style: const TextStyle(color: Colors.redAccent), textAlign: TextAlign.center));
        }
        if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
          return Center(
            child: Text(
              'no_pending_transactions'.tr(),
              style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          );
        }

        final docs = snapshot.data!.docs;

        return ListView.builder(
          physics: const NeverScrollableScrollPhysics(),
          shrinkWrap: true,
          itemCount: docs.length,
          itemBuilder: (ctx, i) {
            final tx = docs[i].data();
            final amount = (tx['amount'] as num?)?.toDouble() ?? 0;
            final note = (tx['note'] ?? 'waiting_for_admin'.tr()).toString();

            return Card(
              color: Theme.of(context).colorScheme.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              margin: const EdgeInsets.only(bottom: 12),
              child: ListTile(
                leading: ScaleTransition(
                  scale:
                      Tween(begin: 0.8, end: 1.2).animate(_animationController),
                  child: Icon(Icons.hourglass_top,
                      size: 36, color: Colors.orange.shade400),
                ),
                title: Text(
                  '${amount.toStringAsFixed(0)} XAF',
                  style: const TextStyle(
                    color: Colors.orange,
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                  ),
                ),
                subtitle: Text(
                  '$typeLabel\n$note',
                  style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 14),
                ),
                trailing:
                    Icon(Icons.more_horiz, color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            );
          },
        );
      },
    );
  }
}
