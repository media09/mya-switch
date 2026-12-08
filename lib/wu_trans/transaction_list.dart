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
    _searchController.addListener(() {
      setState(() {
        searchText = _searchController.text.trim().toLowerCase();
      });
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
  Widget build(BuildContext context) {
    return Column(
      children: [
        // 🔍 Search bar
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 6),
          child: TextField(
            controller: _searchController,
            decoration: InputDecoration(
              hintText: tr('search_mtcn'),
              prefixIcon: const Icon(Icons.search),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              filled: true,
              fillColor: Colors.grey.shade100,
            ),
          ),
        ),
        Expanded(
          child: StreamBuilder<List<Map<String, dynamic>>>(
            stream: _fetchFilteredTransactions(),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting)
                return const Center(child: CircularProgressIndicator());

              if (!snapshot.hasData || snapshot.data!.isEmpty)
                return Center(child: Text('no_transactions_found'.tr()));

              final filteredList = snapshot.data!.where((tx) {
                final mtcn = (tx['transactionId'] ?? '').toString().toLowerCase();
                return searchText.isEmpty || mtcn.contains(searchText);
              }).toList();

              if (filteredList.isEmpty) {
                return Center(child: Text('no_transactions_found'.tr()));
              }

              return ListView.builder(
                itemCount: filteredList.length,
                itemBuilder: (context, index) {
                  final tx = filteredList[index];
                  return TransactionCard(tx: tx);
                },
              );
            },
          ),
        ),
      ],
    );
  }
}
