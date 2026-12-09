import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'transaction_card.dart';

class TransactionList extends StatefulWidget {
  final String card;
  final String filter;

  const TransactionList({required this.card, required this.filter, super.key});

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
      .collection('mtn_payments')
      .where('user_id', isEqualTo: FirebaseAuth.instance.currentUser!.uid)
      .where('card', isEqualTo: widget.card);
 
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
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // 🔍 Search bar cardNumber
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 6),
          child: TextField(
            controller: _searchController,
            style: const TextStyle(color: Colors.white),
            decoration: InputDecoration(
              hintText: tr('search_cardNumber'),
              hintStyle: const TextStyle(color: Colors.white54),
              prefixIconColor: Colors.orange,
              prefixIcon: const Icon(Icons.search),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              filled: true,
              fillColor: const Color(0xFF1D1D1D),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Colors.white12)),
              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Colors.orange)),
            ),
          ),
        ),
        Expanded(
          child: StreamBuilder<List<Map<String, dynamic>>>(
            stream: _fetchFilteredTransactions(),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting)
                return const Center(child: CircularProgressIndicator(color: Colors.orange));

              if (snapshot.hasError)
                return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('prepaid_history_load_failed'.tr(), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70))));

              if (!snapshot.hasData || snapshot.data!.isEmpty)
                return Center(child: Text('no_transactions_found'.tr(), style: const TextStyle(color: Colors.white70)));

              final filteredList = snapshot.data!.where((tx) {
                final cardNumber = (tx['cardNumber'] ?? '').toString().toLowerCase();
                return searchText.isEmpty || cardNumber.contains(searchText);
              }).toList();

              if (filteredList.isEmpty) {
                return Center(child: Text('no_transactions_found'.tr(), style: const TextStyle(color: Colors.white70)));
              }

              return ListView.builder(
                itemCount: filteredList.length,
                itemBuilder: (context, index) {
                  final tx = filteredList[index];
                  return TransCard(tx: tx);
                },
              );
            },
          ),
        ),
      ],
    );
  }
}
