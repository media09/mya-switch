import 'dart:io';
import 'package:mya_switch/widgets/animated_feedback_dialog.dart';
import 'package:async/async.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:csv/csv.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:cross_file/cross_file.dart';
import 'package:easy_localization/easy_localization.dart';


class TransactionHistoryPage extends StatefulWidget {
  const TransactionHistoryPage({super.key});

  @override
  State<TransactionHistoryPage> createState() => _TransactionHistoryPageState();
}

class _TransactionHistoryPageState extends State<TransactionHistoryPage> {
  final _searchController = TextEditingController();
  final List<String> collections = [
    'momo',
    'om',
    'bank_transfers',
    'fund_transactions',
    'buy_unit',
    'mtn_payments',
    'orange_camtel',
    'ORANGE',
    'momo_camtel',
    'failed_transactions',
  ];

  User? _currentUser;

  @override
  void initState() {
    super.initState();

    _currentUser = FirebaseAuth.instance.currentUser;

    if (_currentUser == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        Navigator.of(context).pushReplacementNamed('/login');
      });
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

Stream<List<Map<String, dynamic>>> getMergedTransactionsStream() {
  if (_currentUser == null) return Stream.value([]);

  final uid = _currentUser!.uid;

  final List<Stream<QuerySnapshot<Map<String, dynamic>>>> allStreams = [];

  for (final col in collections) {
    // Handle both 'userId' and 'user_id' fields
    final userIdStream = FirebaseFirestore.instance
        .collection(col)
        .where('userId', isEqualTo: uid)
        
        .snapshots()
        .handleError((e) => debugPrint('⚠️ $col userId stream error: $e'));

    final user_idStream = FirebaseFirestore.instance
        .collection(col)
        .where('user_id', isEqualTo: uid)
        
        .snapshots()
        .handleError((e) => debugPrint('⚠️ $col user_id stream error: $e'));

    allStreams.add(userIdStream);
    allStreams.add(user_idStream);
  }

  return StreamZip(allStreams).map((snapshots) {
    final merged = <Map<String, dynamic>>[];
    final seen = <String>{};

    for (int i = 0; i < snapshots.length; i++) {
      final snapshot = snapshots[i];
      final collectionIndex = i ~/ 2;
      final collectionName = collections[collectionIndex];

      for (final doc in snapshot.docs) {
        final id = '$collectionName-${doc.id}';
        if (seen.contains(id)) continue;
        seen.add(id);

        final txData = Map<String, dynamic>.from(doc.data());
        txData['_collection'] = collectionName;
        txData['_docId'] = doc.id;

        final ts = txData['timestamp'];
        if (ts is Timestamp) {
          txData['_date'] = ts.toDate();
        } else if (ts is String) {
          txData['_date'] = DateTime.tryParse(ts) ?? DateTime(1970);
        } else {
          txData['_date'] = DateTime(1970);
        }

        merged.add(txData);
      }
    }

    merged.sort((a, b) => b['_date'].compareTo(a['_date']));
    return merged;
  });
}


  List<Map<String, dynamic>> _filteredTransactions(List<Map<String, dynamic>> data) {
    final query = _searchController.text.trim().toLowerCase();
    final filtered = query.isEmpty
        ? data
        : data.where((tx) {
            final sender = (tx['sender'] ?? tx['phone'] ?? '').toString().toLowerCase();
            final receiver = (tx['receiver'] ?? tx['bankNumber'] ?? tx['cardNumber'] ?? '').toString().toLowerCase();
            final senderName = (tx['sender_name'] ?? tx['user_name'] ?? '').toString().toLowerCase();
            final receiverName = (tx['receiver_name'] ?? tx['bankHolder'] ?? tx['cardHolder'] ?? '').toString().toLowerCase();
            return sender.contains(query) || receiver.contains(query) || senderName.contains(query) || receiverName.contains(query);
          }).toList();

    filtered.sort((a, b) => b['_date'].compareTo(a['_date']));
    return filtered;
  }

  @override
  Widget build(BuildContext context) {
    if (_currentUser == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator(color: Colors.orange)),
      );
    }

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.primary,
title: Text('transaction_history'.tr()),
        foregroundColor: Theme.of(context).colorScheme.onPrimary,
        actions: [
          StreamBuilder<List<Map<String, dynamic>>>(
            stream: getMergedTransactionsStream(),
            builder: (context, snapshot) {
              final transactions = snapshot.data ?? [];
              if (transactions.isEmpty) {
                return const SizedBox.shrink();
              }
              final filtered = _filteredTransactions(transactions);
              if (filtered.isEmpty) return const SizedBox.shrink();

              return Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.picture_as_pdf),
tooltip: 'export_pdf'.tr(),
                    onPressed: () => _exportToPdf(filtered),
                  ),
                  IconButton(
                    icon: const Icon(Icons.table_view),
tooltip: 'export_csv'.tr(),
                    onPressed: () => _exportToCsv(filtered),
                  ),
                ],
              );
            },
          ),
        ],
      ),
      body: Column(
        children: [
          _buildSearchBar(),
          Expanded(
            child: StreamBuilder<List<Map<String, dynamic>>>(
              stream: getMergedTransactionsStream(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator(color: Colors.orange));
                }
                if (snapshot.hasError) {
                  return Center(
                    child: Text(
'error_loading_transactions'.tr(args: [snapshot.error.toString()]),                      style: const TextStyle(color: Colors.redAccent),
                      textAlign: TextAlign.center,
                    ),
                  );
                }

                final data = snapshot.data ?? [];
                final filtered = _filteredTransactions(data);

                if (filtered.isEmpty) {
                  return Center(
                    child: Text('no_transactions_found'.tr(),
                      style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                    ),
                  );
                }

                return _buildTransactionList(filtered);
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchBar() {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: TextField(
        controller: _searchController,
        style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
        decoration: InputDecoration(
          filled: true,
          fillColor: Theme.of(context).colorScheme.surfaceContainerLow,
          prefixIcon: Icon(Icons.search, color: Theme.of(context).colorScheme.onSurfaceVariant),
hintText: 'search_hint'.tr(),
          hintStyle: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          suffixIcon: _searchController.text.isEmpty
              ? null
              : IconButton(
                  icon: Icon(Icons.clear, color: Theme.of(context).colorScheme.onSurfaceVariant),
                  onPressed: () {
                    _searchController.clear();
                    setState(() {});
                  },
                ),
        ),
        onChanged: (val) => setState(() {}),
      ),
    );
  }

  Widget _buildTransactionList(List<Map<String, dynamic>> filtered) {
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: filtered.length,
      itemBuilder: (context, index) {
        final tx = filtered[index];
        final amount = (tx['amount'] ?? 0).toString();
        final date = DateFormat.yMMMd().add_jm().format(tx['_date']);
        final senderPhone = tx['sender'] ?? tx['phone'] ?? 'Unknown';
        final receiverPhone = tx['receiver'] ?? tx['bankNumber'] ?? tx['cardNumber'] ?? 'Unknown';
        final sender = tx['sender_name'] ?? tx['user_name'] ?? 'Unknown';
        final receiver = tx['receiver_name'] ?? tx['bankHolder'] ?? tx['cardHolder'] ?? 'Unknown';
        final status = tx['status'] ?? 'Unknown';

        return Card(
          color: Theme.of(context).colorScheme.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          margin: const EdgeInsets.symmetric(vertical: 6),
          child: ListTile(
            onTap: () => _openTransactionDetails(tx),
           title: Text(
  '$amount XAF',
  style: const TextStyle(color: Colors.orange, fontWeight: FontWeight.bold),
),
subtitle: Text(
  '${'from'.tr()}: $sender ($senderPhone)\n${'to'.tr()}: $receiver ($receiverPhone)\n${'status'.tr()}: $status\n$date',
  style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 13),
),
            trailing: Icon(Icons.chevron_right, color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        );
      },
    );
  }

  void _openTransactionDetails(Map<String, dynamic> tx) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TransactionDetailPage(transaction: tx),
      ),
    );
  }

  Future<void> _exportToPdf(List<Map<String, dynamic>> transactions) async {
    final pdf = pw.Document();

    final headers = [
      'Collection',
      'Transaction ID',
      'Amount',
      'Sender',
      'Receiver',
      'Status',
      'Date',
      'Note',
    ];

    pdf.addPage(
      pw.MultiPage(
        build: (context) => [
pw.Header(level: 0, child: pw.Text(tr('transaction_history'))),
          pw.Table.fromTextArray(
            headers: headers,
            data: transactions.map((tx) {
              return [
                tx['_collection'] ?? '',
                tx['_docId'] ?? '',
                tx['amount']?.toString() ?? '',
                tx['sender_name'] ?? tx['user_name'] ?? tx['sender'] ?? '',
                tx['receiver_name'] ?? tx['bankHolder'] ?? tx['cardHolder'] ?? tx['receiver'] ?? '',
                tx['status'] ?? '',
                DateFormat.yMd().add_jm().format(tx['_date']),
                tx['note'] ?? '',
              ];
            }).toList(),
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
            cellStyle: const pw.TextStyle(fontSize: 10),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.orange),
            cellAlignment: pw.Alignment.centerLeft,
            columnWidths: {
              0: const pw.FixedColumnWidth(70),
              1: const pw.FixedColumnWidth(90),
              2: const pw.FixedColumnWidth(50),
              3: const pw.FixedColumnWidth(90),
              4: const pw.FixedColumnWidth(90),
              5: const pw.FixedColumnWidth(60),
              6: const pw.FixedColumnWidth(80),
              7: const pw.FlexColumnWidth(),
            },
          ),
        ],
      ),
    );

    final bytes = await pdf.save();

    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/transactions_${DateTime.now().millisecondsSinceEpoch}.pdf');
    await file.writeAsBytes(bytes);

    await Share.shareXFiles(
      [XFile(file.path)],
subject: 'transaction_history_pdf'.tr(),
    );
  }

  Future<void> _exportToCsv(List<Map<String, dynamic>> transactions) async {
    final headers = [
      'Collection',
      'Transaction ID',
      'Amount',
      'Sender',
      'Receiver',
      'Status',
      'Date',
      'Note',
    ];

    List<List<dynamic>> rows = [headers];

    for (final tx in transactions) {
      rows.add([
        tx['_collection'] ?? '',
        tx['_docId'] ?? '',
        tx['amount']?.toString() ?? '',
        tx['sender'] ?? '',
        tx['receiver'] ?? '',
        tx['status'] ?? '',
        DateFormat.yMd().add_jm().format(tx['_date']),
        tx['note'] ?? '',
      ]);
    }

    String csv = const ListToCsvConverter().convert(rows);

    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/transactions_${DateTime.now().millisecondsSinceEpoch}.csv');
    await file.writeAsString(csv);

    await Share.shareXFiles(
      [XFile(file.path)],
      subject: 'transaction_history_csv'.tr(),

    );
  }
}

class TransactionDetailPage extends StatelessWidget {
  final Map<String, dynamic> transaction;

  const TransactionDetailPage({super.key, required this.transaction});

  @override
  Widget build(BuildContext context) {
    final dateFormatted = DateFormat.yMMMd().add_jm().format(transaction['_date']);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.orange,
title: Text('transaction_details'.tr()),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: ListView(
          children: transaction.entries.map((entry) {
            if (entry.key.startsWith('_')) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${_capitalize(entry.key)}: ',
                    style: const TextStyle(color: Colors.orange, fontWeight: FontWeight.bold),
                  ),
                  Expanded(
                    child: Text(
                      entry.value.toString(),
                      style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                    ),
                  ),
                ],
              ),
            );
          }).toList()
            ..insert(
                0,
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                       Text(
  'date'.tr(),
                        style: TextStyle(color: Colors.orange, fontWeight: FontWeight.bold),
                      ),
                      Text(dateFormatted, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                    ],
                  ),
                )),
        ),
      ),
    );
  }

  String _capitalize(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}
