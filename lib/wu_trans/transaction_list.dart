import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'transaction_card.dart';

class TransactionList extends StatefulWidget {
  final String type;
  final String filter;

  const TransactionList({required this.type, required this.filter, super.key});

  @override
  State<TransactionList> createState() => _TransactionListState();
}

class _TransactionListState extends State<TransactionList> {
  final TextEditingController _searchController = TextEditingController();
  String searchText = '';

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_handleSearchChanged);
  }

  void _handleSearchChanged() {
    if (!mounted) return;
    setState(() {
      searchText = _searchController.text.trim().toLowerCase();
    });
  }

  Stream<List<Map<String, dynamic>>> _fetchFilteredTransactions() async* {
    final baseQuery = FirebaseFirestore.instance
        .collection('west_union')
        .where('user_id', isEqualTo: FirebaseAuth.instance.currentUser!.uid)
        .where('type', isEqualTo: widget.type);

    if (widget.filter != 'all') {
      yield* baseQuery
          .where('status', isEqualTo: widget.filter)
          .orderBy('timestamp', descending: true)
          .snapshots()
          .map((snapshot) => snapshot.docs.map((doc) => doc.data()).toList());
    } else {
      yield* baseQuery
          .orderBy('timestamp', descending: true)
          .snapshots()
          .map((snapshot) => snapshot.docs.map((doc) => doc.data()).toList());
    }
  }

  @override
  void dispose() {
    _searchController
      ..removeListener(_handleSearchChanged)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: TextField(
            controller: _searchController,
            style: TextStyle(color: scheme.onSurface),
            cursorColor: scheme.primary,
            decoration: InputDecoration(
              hintText: tr('search_mtcn'),
              prefixIcon: Icon(Icons.search, color: scheme.onSurfaceVariant),
              filled: true,
              fillColor: scheme.surfaceContainerLow,
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: scheme.outline),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: scheme.outline),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: scheme.primary, width: 1.5),
              ),
            ),
          ),
        ),
        Expanded(
          child: StreamBuilder<List<Map<String, dynamic>>>(
            stream: _fetchFilteredTransactions(),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }

              if (snapshot.hasError) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'prepaid_history_load_failed'.tr(),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  ),
                );
              }

              if (!snapshot.hasData || snapshot.data!.isEmpty) {
                return Center(
                  child: Text(
                    'no_transactions_found'.tr(),
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                );
              }

              final filteredList = snapshot.data!.where((tx) {
                final mtcn = (tx['transactionId'] ?? '').toString().toLowerCase();
                return searchText.isEmpty || mtcn.contains(searchText);
              }).toList();

              if (filteredList.isEmpty) {
                return Center(
                  child: Text(
                    'no_transactions_found'.tr(),
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                );
              }

              return ListView.builder(
                padding: const EdgeInsets.only(bottom: 16),
                itemCount: filteredList.length,
                itemBuilder: (context, index) {
                  return TransactionCard(tx: filteredList[index]);
                },
              );
            },
          ),
        ),
      ],
    );
  }
}
