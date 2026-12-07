import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class TransactionHistoryPage extends StatefulWidget {
  const TransactionHistoryPage({super.key});

  @override
  State<TransactionHistoryPage> createState() =>
      _TransactionHistoryPageState();
}

class _TransactionHistoryPageState
    extends State<TransactionHistoryPage> {
  final user = FirebaseAuth.instance.currentUser;

  String selectedFilter = "all";
  String? expandedId;

  @override
  Widget build(BuildContext context) {
    final darkBg = const Color(0xFF0F0F10);
    final accent = const Color(0xFFFF7A00);

    return Scaffold(
      backgroundColor: darkBg,
      appBar: AppBar(
        backgroundColor: darkBg,
        elevation: 0,
        title: const Text("Transaction History"),
      ),
      body: Column(
        children: [
          /// 🔥 FILTER BAR
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                _filterButton("All", "all"),
                _filterButton("Success", "success"),
                _filterButton("Failed", "failed"),
              ],
            ),
          ),

          /// 🔥 TRANSACTION LIST
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('transactions')
                  .where('user_id', isEqualTo: user?.uid)
                  .orderBy('timestamp', descending: true)
                  .snapshots(),
              builder: (context, snapshot) {
                if (!snapshot.hasData) {
                  return const Center(
                    child: CircularProgressIndicator(
                        color: Colors.orange),
                  );
                }

                final docs = snapshot.data!.docs;

                final filtered = docs.where((doc) {
                  if (selectedFilter == "all") return true;
                  return doc['status'] == selectedFilter;
                }).toList();

                if (filtered.isEmpty) {
                  return const Center(
                    child: Text(
                      "No transactions",
                      style: TextStyle(color: Colors.white54),
                    ),
                  );
                }

                return ListView.builder(
                  itemCount: filtered.length,
                  padding: const EdgeInsets.all(12),
                  itemBuilder: (context, index) {
                    final doc = filtered[index];
                    final data =
                        doc.data() as Map<String, dynamic>;

                    final isExpanded =
                        expandedId == doc.id;

                    return _transactionCard(
                        data, doc.id, isExpanded);
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  /// 🔥 FILTER BUTTON
  Widget _filterButton(String label, String value) {
    final accent = const Color(0xFFFF7A00);

    final isActive = selectedFilter == value;

    return Expanded(
      child: GestureDetector(
        onTap: () {
          setState(() {
            selectedFilter = value;
          });
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          margin: const EdgeInsets.symmetric(horizontal: 4),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: isActive ? accent : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: accent),
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: isActive
                    ? Colors.black
                    : Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 🔥 TRANSACTION CARD
  Widget _transactionCard(
      Map<String, dynamic> data, String id, bool isExpanded) {
    final accent = const Color(0xFFFF7A00);

    Color statusColor;
    switch (data['status']) {
      case 'success':
        statusColor = Colors.green;
        break;
      case 'failed':
        statusColor = Colors.red;
        break;
      default:
        statusColor = Colors.orange;
    }

    return GestureDetector(
      onTap: () {
        setState(() {
          expandedId =
              expandedId == id ? null : id;
        });
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFF1E1E1F),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment:
              CrossAxisAlignment.start,
          children: [
            /// 🔥 TOP ROW
            Row(
              mainAxisAlignment:
                  MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  "${data['send_amount']} ${data['send_currency']}",
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  data['status'].toString().toUpperCase(),
                  style: TextStyle(
                    color: statusColor,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),

            const SizedBox(height: 6),

            Text(
              "To ${data['country']}",
              style:
                  const TextStyle(color: Colors.white70),
            ),

            /// 🔥 EXPANDED PART
            AnimatedCrossFade(
              duration:
                  const Duration(milliseconds: 300),
              crossFadeState: isExpanded
                  ? CrossFadeState.showSecond
                  : CrossFadeState.showFirst,
              firstChild: const SizedBox(),
              secondChild: Column(
                crossAxisAlignment:
                    CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 12),

                  _row("Recipient",
                      data['recipient_details']
                          ?.values
                          ?.first ??
                          "-"),
                  _row("Method",
                      data['payout_method']),
                  _row("Fee",
                      "${data['fee']} ${data['send_currency']}"),
                  _row("Rate",
                      data['exchange_rate'].toString()),
                  _row("Received",
                      "${data['receive_amount']} ${data['receive_currency']}"),

                  if (data['status'] == 'failed')
                    _row("Reason",
                        data['failure_reason'] ?? "-"),

                  const SizedBox(height: 8),

                  Text(
                    "ID: ${data['transactionId']}",
                    style: const TextStyle(
                        color: Colors.white38,
                        fontSize: 12),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        mainAxisAlignment:
            MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style: const TextStyle(
                  color: Colors.white54)),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: const TextStyle(
                  color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}