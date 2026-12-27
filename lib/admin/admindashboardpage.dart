import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:intl/intl.dart';
import 'admin_financial_operations_page.dart';

class AdminDashboardPage extends StatefulWidget {
  const AdminDashboardPage({super.key});

  @override
  State<AdminDashboardPage> createState() => _AdminDashboardPageState();
}

class _AdminDashboardPageState extends State<AdminDashboardPage> {
  final int _pageSize = 20;
  DocumentSnapshot? _lastDoc;
  bool _isLoadingMore = false;
  bool _hasMore = true;
  final List<DocumentSnapshot> _transactions = [];

  final _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _loadInitialTransactions();

    _scrollController.addListener(() {
      if (_scrollController.position.pixels >=
              _scrollController.position.maxScrollExtent - 200 &&
          !_isLoadingMore &&
          _hasMore) {
        _loadMoreTransactions();
      }
    });
  }

  Future<void> _loadInitialTransactions() async {
    setState(() {
      _isLoadingMore = true;
    });

    final query = FirebaseFirestore.instance
        .collection('mtn_payments')
        .orderBy('timestamp', descending: true)
        .limit(_pageSize);

    final snapshot = await query.get();

    if (snapshot.docs.isNotEmpty) {
      _lastDoc = snapshot.docs.last;
      _transactions.addAll(snapshot.docs);
    } else {
      _hasMore = false;
    }

    setState(() {
      _isLoadingMore = false;
    });
  }

  Future<void> _loadMoreTransactions() async {
    if (!_hasMore) return;

    setState(() {
      _isLoadingMore = true;
    });

    final query = FirebaseFirestore.instance
        .collection('mtn_payments')
        .orderBy('timestamp', descending: true)
        .startAfterDocument(_lastDoc!)
        .limit(_pageSize);

    final snapshot = await query.get();

    if (snapshot.docs.isNotEmpty) {
      _lastDoc = snapshot.docs.last;
      _transactions.addAll(snapshot.docs);
    } else {
      _hasMore = false;
    }

    setState(() {
      _isLoadingMore = false;
    });
  }

  Future<void> _updateStatus(
      String docId, String newStatus, int index) async {
    try {
      await FirebaseFunctions.instance.httpsCallable('adminProcessWalletFundRequest').call({
        'collection': 'mtn_payments',
        'transactionId': docId,
        'status': newStatus,
      });
      final refreshed = await FirebaseFirestore.instance
          .collection('mtn_payments')
          .doc(docId)
          .get();
      if (!mounted) return;
      setState(() {
        _transactions[index] = refreshed;
      });
    } catch (e) {
      _showSnackbar("Failed to update status: $e");
    }
  }

  void _showSnackbar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: Colors.redAccent),
    );
  }

  Color _statusColor(String status) {
    switch (status.toLowerCase()) {
      case 'approved':
        return Colors.green.shade700;
      case 'rejected':
        return Colors.red.shade700;
      case 'pending':
      default:
        return Colors.orange.shade700;
    }
  }

  IconData _statusIcon(String status) {
    switch (status.toLowerCase()) {
      case 'approved':
        return Icons.check_circle_outline;
      case 'rejected':
        return Icons.cancel_outlined;
      case 'pending':
      default:
        return Icons.hourglass_top;
    }
  }

  String _formatTimestamp(Timestamp? ts) {
    if (ts == null) return '-';
    final dt = ts.toDate();
    return DateFormat('yyyy-MM-dd HH:mm').format(dt);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.primary,
        title: Text(
          'Admin Dashboard - Transactions',
          style: TextStyle(color: Theme.of(context).colorScheme.onPrimary, fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            tooltip: 'Financial operations (admin only)',
            icon: Icon(Icons.account_balance_wallet, color: Theme.of(context).colorScheme.onPrimary),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const AdminFinancialOperationsPage()),
            ),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(12.0),
        child: _transactions.isEmpty
            ? const Center(
                child: CircularProgressIndicator(color: Colors.orange),
              )
            : Column(
                children: [
                  Expanded(
                    child: Scrollbar(
                      controller: _scrollController,
                      child: ListView.builder(
                        controller: _scrollController,
                        itemCount: _transactions.length + (_hasMore ? 1 : 0),
                        itemBuilder: (context, index) {
                          if (index == _transactions.length) {
                            // Loading indicator for pagination
                            return const Padding(
                              padding: EdgeInsets.all(8.0),
                              child: Center(
                                child: CircularProgressIndicator(
                                    color: Colors.orange),
                              ),
                            );
                          }

                          final doc = _transactions[index];
                          final data = doc.data()! as Map<String, dynamic>;

                          final status = (data['status'] ?? 'pending').toString();
                          final statusColor = _statusColor(status);
                          final statusIcon = _statusIcon(status);

                          return Card(
                            color: Theme.of(context).colorScheme.surface,
                            margin:
                                const EdgeInsets.symmetric(vertical: 6.0),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12)),
                            child: Padding(
                              padding: const EdgeInsets.all(12.0),
                              child: Column(
                                crossAxisAlignment:
                                    CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Icon(statusIcon, color: statusColor),
                                      const SizedBox(width: 8),
                                      Text(
                                        status.toUpperCase(),
                                        style: TextStyle(
                                          color: statusColor,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 16,
                                        ),
                                      ),
                                      const Spacer(),
                                      Text(
                                        _formatTimestamp(data['timestamp']),
                                        style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                                      ),
                                    ],
                                  ),
                                  Divider(color: Theme.of(context).dividerColor),
                                  Text.rich(
                                    TextSpan(
                                      children: [
                                        TextSpan(
                                            text: "Transaction ID: ",
                                            style: TextStyle(
                                                color: Theme.of(context).colorScheme.onSurfaceVariant,
                                                fontWeight: FontWeight.bold)),
                                        TextSpan(
                                            text: doc.id,
                                            style: TextStyle(color: Theme.of(context).colorScheme.onSurface)),
                                      ],
                                    ),
                                  ),
                                  Text.rich(
                                    TextSpan(
                                      children: [
                                        TextSpan(
                                            text: "Phone: ",
                                            style: TextStyle(
                                                color: Theme.of(context).colorScheme.onSurfaceVariant,
                                                fontWeight: FontWeight.bold)),
                                        TextSpan(
                                            text: data['phone'] ?? '-',
                                            style: TextStyle(
                                                color: Theme.of(context).colorScheme.onSurface)),
                                      ],
                                    ),
                                  ),
                                  Text.rich(
                                    TextSpan(
                                      children: [
                                        TextSpan(
                                            text: "Card Type: ",
                                            style: TextStyle(
                                                color: Theme.of(context).colorScheme.onSurfaceVariant,
                                                fontWeight: FontWeight.bold)),
                                        TextSpan(
                                            text: data['card'] ?? '-',
                                            style: TextStyle(
                                                color: Theme.of(context).colorScheme.onSurface)),
                                      ],
                                    ),
                                  ),
                                  Text.rich(
                                    TextSpan(
                                      children: [
                                        TextSpan(
                                            text: "Amount: ",
                                            style: TextStyle(
                                                color: Colors.white70,
                                                fontWeight: FontWeight.bold)),
                                        TextSpan(
                                            text:
                                                "${(data['amount'] ?? 0).toString()} XAF",
                                            style: TextStyle(color: Theme.of(context).colorScheme.primary)),
                                      ],
                                    ),
                                  ),
                                  if (status.toLowerCase() == 'pending')
                                    Padding(
                                      padding: const EdgeInsets.only(top: 8.0),
                                      child: _buildStatusActionButtons(
                                          doc.id, index),
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildStatusActionButtons(String docId, int index) {
    return Row(
      children: [
        ElevatedButton.icon(
          icon: const Icon(Icons.check),
          label: const Text('Approve'),
          style: ElevatedButton.styleFrom(
              backgroundColor: Colors.green, foregroundColor: Colors.white),
          onPressed: () => _updateStatus(docId, 'approved', index),
        ),
        const SizedBox(width: 12),
        ElevatedButton.icon(
          icon: const Icon(Icons.close),
          label: const Text('Reject'),
          style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red, foregroundColor: Colors.white),
          onPressed: () => _updateStatus(docId, 'rejected', index),
        ),
      ],
    );
  }
}
