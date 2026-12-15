import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

class AdminFinancialOperationsPage extends StatefulWidget {
  const AdminFinancialOperationsPage({super.key});

  @override
  State<AdminFinancialOperationsPage> createState() => _AdminFinancialOperationsPageState();
}

class _AdminFinancialOperationsPageState extends State<AdminFinancialOperationsPage> {
  final FirebaseFunctions _functions = FirebaseFunctions.instance;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  List<Map<String, dynamic>> _westernUnion = [];
  List<Map<String, dynamic>> _westernUnionSends = [];
  List<Map<String, dynamic>> _withdrawals = [];
  List<Map<String, dynamic>> _vertoTransfers = [];
  List<Map<String, dynamic>> _walletServices = [];

  @override
  void initState() {
    super.initState();
    _loadQueue();
  }

  Future<void> _loadQueue() async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final result = await _functions.httpsCallable('listAdminFinancialQueue').call();
      final data = Map<String, dynamic>.from(result.data as Map);
      if (!mounted) return;
      setState(() {
        _westernUnion = (data['westernUnion'] as List? ?? [])
            .map((item) => Map<String, dynamic>.from(item as Map)).toList();
        _westernUnionSends = (data['westernUnionSends'] as List? ?? [])
            .map((item) => Map<String, dynamic>.from(item as Map)).toList();
        _withdrawals = (data['withdrawals'] as List? ?? [])
            .map((item) => Map<String, dynamic>.from(item as Map)).toList();
        _vertoTransfers = (data['vertoTransfers'] as List? ?? [])
            .map((item) => Map<String, dynamic>.from(item as Map)).toList();
        _walletServices = (data['walletServices'] as List? ?? [])
            .map((item) => Map<String, dynamic>.from(item as Map)).toList();
        _loading = false;
      });
    } on FirebaseFunctionsException catch (e) {
      if (!mounted) return;
      setState(() { _loading = false; _error = e.message ?? e.code; });
    } catch (e) {
      if (!mounted) return;
      setState(() { _loading = false; _error = e.toString(); });
    }
  }

  Future<String?> _askValue(String title, String hint, {bool required = true}) async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 2,
          decoration: InputDecoration(hintText: hint),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () {
              final value = controller.text.trim();
              if (required && value.isEmpty) return;
              Navigator.pop(dialogContext, value);
            },
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  Future<void> _perform(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Server-side operation completed.'), backgroundColor: Colors.green),
      );
      await _loadQueue();
    } on FirebaseFunctionsException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message ?? e.code), backgroundColor: Colors.red),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString()), backgroundColor: Colors.red),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verifyReceive(Map<String, dynamic> tx) async {
    final reference = await _askValue(
      'Western Union verification reference',
      'Enter the reference from the official Western Union verification/payout record',
    );
    if (reference == null) return;
    final note = await _askValue('Admin note (optional)', 'Optional note', required: false);
    if (note == null) return;
    await _perform(() async {
      await _functions.httpsCallable('adminVerifyWesternUnionReceive').call({
        'transactionId': tx['id'],
        'decision': 'approve',
        'providerVerified': true,
        'verificationReference': reference,
        'adminNote': note,
      });
    });
  }

  Future<void> _rejectReceive(Map<String, dynamic> tx) async {
    final reason = await _askValue('Rejection reason', 'Explain why this MTCN could not be verified');
    if (reason == null) return;
    await _perform(() async {
      await _functions.httpsCallable('adminVerifyWesternUnionReceive').call({
        'transactionId': tx['id'],
        'decision': 'reject',
        'providerVerified': false,
        'adminNote': reason,
      });
    });
  }

  Future<void> _westernUnionSendAction(Map<String, dynamic> tx, String status) async {
    String reason = '';
    if (status == 'rejected') {
      final value = await _askValue('Rejection reason', 'Explain why the Western Union send cannot be processed');
      if (value == null) return;
      reason = value;
    }
    await _perform(() async {
      await _functions.httpsCallable('adminProcessWalletFundRequest').call({
        'collection': 'west_union',
        'transactionId': tx['id'],
        'status': status,
        'reason': reason,
      });
    });
  }

  Widget _westernUnionSendCard(Map<String, dynamic> tx) {
    final walletFunded = tx['wallet_debited'] == true ||
        tx['payment_method'] == 'fund_account';
    final providerRefundRequired = tx['payment_status'] == 'refund_required';
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Western Union send · ${tx['id']}', style: const TextStyle(fontWeight: FontWeight.bold)),
          Text('Recipient: ${tx['recipient_name']}'),
          Text('Destination: ${tx['recipient_city']}, ${tx['recipient_country']}'),
          Text('Phone: ${tx['recipient_phone']}'),
          Text(walletFunded
              ? 'Amount: ${tx['amount']} XAF · Fee: ${tx['fee']} · Wallet debit: ${tx['total']} XAF'
              : 'Amount: ${tx['amount']} XAF · Fee: ${tx['fee']} · Provider payment: ${tx['total']} XAF'),
          Text('User: ${tx['user_id']} · Status: ${tx['status']}'),
          if (providerRefundRequired)
            const Text('External provider refund required; complete it with the provider.',
                style: TextStyle(fontSize: 11, color: Colors.redAccent)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            if (tx['status'] == 'pending')
              ElevatedButton(
                onPressed: _busy ? null : () => _westernUnionSendAction(tx, 'approved'),
                child: const Text('Approve'),
              ),
            if (tx['status'] == 'pending')
              OutlinedButton(
                onPressed: _busy ? null : () => _westernUnionSendAction(tx, 'rejected'),
                child: Text(walletFunded ? 'Reject & refund' : 'Reject'),
              ),
            if (walletFunded && tx['status'] == 'rejected' && tx['refunded'] != true)
              ElevatedButton(
                onPressed: _busy ? null : () => _westernUnionSendAction(tx, 'rejected'),
                child: const Text('Reconcile refund'),
              ),
          ]),
          Text(
            walletFunded
                ? 'Rejection refunds the wallet debit once through the server.'
                : 'Provider-funded rejection requires a separate provider refund.',
            style: const TextStyle(fontSize: 11, color: Colors.grey),
          ),
        ]),
      ),
    );
  }

  Future<void> _walletServiceAction(Map<String, dynamic> tx, String status) async {
    var reason = '';
    if (status == 'rejected') {
      final value = await _askValue('Rejection reason', 'Explain why this request cannot be completed');
      if (value == null) return;
      reason = value;
    }
    await _perform(() async {
      await _functions.httpsCallable('adminProcessWalletFundRequest').call({
        'collection': 'mtn_payments',
        'transactionId': tx['id'],
        'status': status,
        'reason': reason,
      });
    });
  }

  Widget _walletServiceCard(Map<String, dynamic> tx) => Card(
    margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${tx['service_type']} · ${tx['id']}', style: const TextStyle(fontWeight: FontWeight.bold)),
        Text('Network: ${tx['carrier'] ?? '-'} · Recipient: ${tx['receiver_name'] ?? '-'}'),
        if (tx['bank'] != null && tx['bank'].toString().isNotEmpty)
          Text('Bank: ${tx['bank']} · Account: ${tx['bank_number'] ?? '-'}'),
        Text('Phone: ${tx['receiver_phone'] ?? '-'}'),
        Text('Amount: ${tx['amount']} XAF · Fee: ${tx['fee']} XAF · Wallet debit: ${tx['total']} XAF'),
        Text('User: ${tx['user_id']} · Status: ${tx['status']}'),
        Wrap(spacing: 8, children: [
          if (tx['status'] == 'pending')
            ElevatedButton(onPressed: _busy ? null : () => _walletServiceAction(tx, 'approved'), child: const Text('Mark fulfilled')),
          if (tx['status'] == 'pending')
            OutlinedButton(onPressed: _busy ? null : () => _walletServiceAction(tx, 'rejected'), child: const Text('Reject & refund')),
          if (tx['status'] == 'rejected' && tx['refunded'] != true)
            ElevatedButton(onPressed: _busy ? null : () => _walletServiceAction(tx, 'rejected'), child: const Text('Reconcile refund')),
        ]),
        const Text('Complete the bank transfer, Mobile Money payout or airtime recharge outside the app first, then mark it fulfilled. Rejection refunds the wallet debit once.', style: TextStyle(fontSize: 11, color: Colors.grey)),
      ]),
    ),
  );

  Future<void> _vertoAction(Map<String, dynamic> tx, String status) async {
    String note = '';
    if (status == 'failed') {
      final value = await _askValue('Reject transfer', 'Enter the rejection reason');
      if (value == null) return;
      note = value;
    } else {
      final value = await _askValue(
        status == 'success' ? 'Confirm manual payout' : 'Admin note (optional)',
        status == 'success'
            ? 'Confirm that the recipient has received the funds'
            : 'Optional processing note',
        required: false,
      );
      if (value == null) return;
      note = value;
    }
    await _perform(() async {
      await _functions.httpsCallable('adminUpdateVertoTransfer').call({
        'transactionId': tx['id'],
        'status': status,
        'adminNote': note,
      });
    });
  }

  Widget _vertoCard(Map<String, dynamic> tx) {
    final details = tx['recipient_details'] is Map
        ? Map<String, dynamic>.from(tx['recipient_details'] as Map)
        : <String, dynamic>{};
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Verto transfer · ${tx['id']}', style: const TextStyle(fontWeight: FontWeight.bold)),
            Text('Recipient: ${details.values.isEmpty ? '-' : details.values.first}'),
            Text('Destination: ${tx['country']} · ${tx['payout_method']}'),
            Text('Sent: ${tx['send_amount']} ${tx['send_currency']} · Fee: ${tx['fee']} ${tx['send_currency']}'),
            Text('Recipient gets: ${tx['receive_amount']} ${tx['receive_currency']}'),
            Text('Wallet debit: ${tx['total']} ${tx['send_currency']}'),
            Text('User: ${tx['user_id']} · Status: ${tx['status']}'),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 4, children: [
              if (tx['status'] == 'pending')
                OutlinedButton(
                  onPressed: _busy ? null : () => _vertoAction(tx, 'processing'),
                  child: const Text('Mark processing'),
                ),
              if (tx['status'] == 'pending' || tx['status'] == 'processing')
                ElevatedButton(
                  onPressed: _busy ? null : () => _vertoAction(tx, 'success'),
                  child: const Text('Mark paid'),
                ),
              if (tx['status'] == 'pending' || tx['status'] == 'processing')
                OutlinedButton(
                  onPressed: _busy ? null : () => _vertoAction(tx, 'failed'),
                  child: const Text('Reject & refund'),
                ),
              if (tx['status'] == 'failed' && tx['refunded'] != true)
                ElevatedButton(
                  onPressed: _busy ? null : () => _vertoAction(tx, 'failed'),
                  child: const Text('Reconcile refund'),
                ),
            ]),
            const Text(
              'The Super Admin performs the payout outside the app, then records the result here. Rejection refunds the wallet once.',
              style: TextStyle(fontSize: 11, color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _withdrawAction(Map<String, dynamic> tx, String status) async {
    String reference = '';
    String reason = '';
    if (status == 'paid') {
      final value = await _askValue('Payout reference', 'Enter MoMo/Orange payout reference');
      if (value == null) return;
      reference = value;
    }
    if (status == 'rejected' || status == 'failed') {
      final value = await _askValue('Reason', 'Explain why the withdrawal was not paid');
      if (value == null) return;
      reason = value;
    }
    await _perform(() async {
      await _functions.httpsCallable('adminProcessWithdrawal').call({
        'withdrawalId': tx['id'],
        'status': status,
        'paymentReference': reference,
        'rejectionReason': reason,
      });
    });
  }

  Widget _sectionTitle(String title, int count) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
    child: Row(children: [
      Expanded(child: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
      Chip(label: Text('$count')),
    ]),
  );

  Widget _westernUnionCard(Map<String, dynamic> tx) => Card(
    margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('MTCN: ${tx['mtcn_code']}', style: const TextStyle(fontWeight: FontWeight.bold)),
        Text('Sender: ${tx['sender_name']} · ${tx['sender_country']}'),
        Text('Receiver: ${tx['receiver_name']} · ${tx['receiver_phone']}'),
        Text('Requested credit: ${tx['amount']} ${tx['currency']}'),
        Text('User: ${tx['user_id']}'),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          if (tx['status'] == 'pending' || tx['status'] == 'approved')
            ElevatedButton.icon(
              onPressed: _busy ? null : () => _verifyReceive(tx),
              icon: const Icon(Icons.verified),
              label: Text(tx['status'] == 'approved' ? 'Reconcile & credit' : 'Verify & credit'),
            ),
          if (tx['status'] == 'pending')
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _rejectReceive(tx),
              icon: const Icon(Icons.close),
              label: const Text('Reject'),
            ),
        ]),
        const Text('Credit is applied once by the server after explicit provider verification.',
          style: TextStyle(fontSize: 11, color: Colors.grey)),
      ]),
    ),
  );

  Widget _withdrawalCard(Map<String, dynamic> tx) => Card(
    margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Withdrawal ${tx['id']}', style: const TextStyle(fontWeight: FontWeight.bold)),
        Text('Recipient: ${tx['receiver_name']} · ${tx['receiver_phone']}'),
        Text('Amount: ${tx['amount']} ${tx['currency']} · Fee: ${tx['fee']} · Total reserved: ${tx['total']}'),
        Text('Method: ${tx['method']} · Status: ${tx['status']}'),
        Text('User: ${tx['user_id']}'),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 4, children: [
          if (tx['status'] == 'pending')
            OutlinedButton(onPressed: _busy ? null : () => _withdrawAction(tx, 'approved'), child: const Text('Approve')),
          if (tx['status'] == 'pending' || tx['status'] == 'approved')
            OutlinedButton(onPressed: _busy ? null : () => _withdrawAction(tx, 'processing'), child: const Text('Processing')),
          if (tx['status'] == 'approved' || tx['status'] == 'processing')
            ElevatedButton(
              onPressed: _busy ? null : () => _withdrawAction(tx, 'paid'),
              child: const Text('Mark paid'),
            ),
          if (tx['status'] == 'pending')
            OutlinedButton(
              onPressed: _busy ? null : () => _withdrawAction(tx, 'rejected'),
              child: const Text('Reject & refund'),
            ),
          if (tx['status'] == 'pending' || tx['status'] == 'approved' || tx['status'] == 'processing')
            OutlinedButton(
              onPressed: _busy ? null : () => _withdrawAction(tx, 'failed'),
              child: const Text('Failed & refund'),
            ),
          if ((tx['status'] == 'rejected' || tx['status'] == 'failed') && tx['refunded'] != true)
            ElevatedButton(
              onPressed: _busy ? null : () => _withdrawAction(tx, tx['status'].toString()),
              child: const Text('Reconcile refund'),
            ),
        ]),
        const Text('A rejection/failure refunds the reserved amount exactly once in the same server transaction.',
          style: TextStyle(fontSize: 11, color: Colors.grey)),
      ]),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Financial operations'),
        actions: [IconButton(onPressed: _busy ? null : _loadQueue, icon: const Icon(Icons.refresh))],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.lock, size: 42),
                    const SizedBox(height: 12),
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    ElevatedButton(onPressed: _loadQueue, child: const Text('Retry')),
                  ]),
                ))
              : Stack(children: [
                  RefreshIndicator(
                    onRefresh: _loadQueue,
                    child: ListView(
                      children: [
                        _sectionTitle('Western Union receive verification', _westernUnion.length),
                        if (_westernUnion.isEmpty)
                          const Padding(padding: EdgeInsets.all(16), child: Text('No pending receive requests.'))
                        else
                          ..._westernUnion.map(_westernUnionCard),
                        _sectionTitle('Western Union sends · Wallet funded', _westernUnionSends.length),
                        if (_westernUnionSends.isEmpty)
                          const Padding(padding: EdgeInsets.all(16), child: Text('No pending Western Union sends.'))
                        else
                          ..._westernUnionSends.map(_westernUnionSendCard),
                        _sectionTitle('Wallet-funded bank, Mobile Money & airtime requests', _walletServices.length),
                        if (_walletServices.isEmpty)
                          const Padding(padding: EdgeInsets.all(16), child: Text('No pending wallet-funded service requests.'))
                        else
                          ..._walletServices.map(_walletServiceCard),
                        _sectionTitle('Verto transfers · Manual payout', _vertoTransfers.length),
                        if (_vertoTransfers.isEmpty)
                          const Padding(padding: EdgeInsets.all(16), child: Text('No pending Verto transfers.'))
                        else
                          ..._vertoTransfers.map(_vertoCard),
                        _sectionTitle('Withdrawals', _withdrawals.length),
                        if (_withdrawals.isEmpty)
                          const Padding(padding: EdgeInsets.all(16), child: Text('No pending withdrawals.'))
                        else
                          ..._withdrawals.map(_withdrawalCard),
                        const SizedBox(height: 32),
                      ],
                    ),
                  ),
                  if (_busy)
                    const Positioned.fill(
                      child: ColoredBox(
                        color: Color(0x66000000),
                        child: Center(child: CircularProgressIndicator()),
                      ),
                    ),
                ]),
    );
  }
}
