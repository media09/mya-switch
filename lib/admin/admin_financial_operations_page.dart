import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';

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

  String _friendlyError(Object error) {
    if (error is FirebaseFunctionsException) {
      switch (error.code) {
        case 'permission-denied': return 'admin_access_denied'.tr();
        case 'unauthenticated': return 'authentication_required'.tr();
        case 'unavailable':
        case 'deadline-exceeded': return 'service_temporarily_unavailable'.tr();
        default: return 'admin_generic_error'.tr();
      }
    }
    return 'admin_generic_error'.tr();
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
      setState(() { _loading = false; _error = _friendlyError(e); });
    } catch (e) {
      if (!mounted) return;
      setState(() { _loading = false; _error = _friendlyError(e); });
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
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text('cancel'.tr())),
          ElevatedButton(
            onPressed: () {
              final value = controller.text.trim();
              if (required && value.isEmpty) return;
              Navigator.pop(dialogContext, value);
            },
            child: Text('confirm'.tr()),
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
        SnackBar(content: Text('server_operation_completed'.tr()), backgroundColor: Colors.green),
      );
      await _loadQueue();
    } on FirebaseFunctionsException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_friendlyError(e)), backgroundColor: Colors.red),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_friendlyError(e)), backgroundColor: Colors.red),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verifyReceive(Map<String, dynamic> tx) async {
    final reference = await _askValue(
      'western_union_verification_reference'.tr(),
      'enter_wu_verification_reference'.tr(),
    );
    if (reference == null) return;
    final note = await _askValue('admin_note_optional'.tr(), 'optional_note'.tr(), required: false);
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
    final reason = await _askValue('rejection_reason'.tr(), 'explain_mtcn_rejection'.tr());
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
      final value = await _askValue('rejection_reason'.tr(), 'explain_wu_send_rejection'.tr());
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
          Text('western_union_send'.tr() + ' · ${tx['id']}', style: const TextStyle(fontWeight: FontWeight.bold)),
          Text('${'recipient'.tr()}: ${tx['recipient_name']}'),
          Text('${'destination'.tr()}: ${tx['recipient_city']}, ${tx['recipient_country']}'),
          Text('${'phone'.tr()}: ${tx['recipient_phone']}'),
          Text(walletFunded
              ? 'amount_fee_wallet_debit'.tr(namedArgs: {'amount': '${tx['amount']}', 'fee': '${tx['fee']}', 'total': '${tx['total']}'})
              : 'amount_fee_provider_payment'.tr(namedArgs: {'amount': '${tx['amount']}', 'fee': '${tx['fee']}', 'total': '${tx['total']}'})),
          Text('${'user'.tr()}: ${tx['user_id']} · ${'status'.tr()}: ${tx['status'].toString().tr()}'),
          if (providerRefundRequired)
            Text('external_provider_refund_required'.tr(),
                style: TextStyle(fontSize: 11, color: Colors.redAccent)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            if (tx['status'] == 'pending')
              ElevatedButton(
                onPressed: _busy ? null : () => _westernUnionSendAction(tx, 'approved'),
                child: Text('approve'.tr()),
              ),
            if (tx['status'] == 'pending')
              OutlinedButton(
                onPressed: _busy ? null : () => _westernUnionSendAction(tx, 'rejected'),
                child: Text(walletFunded ? 'reject_refund'.tr() : 'reject'.tr()),
              ),
            if (walletFunded && tx['status'] == 'rejected' && tx['refunded'] != true)
              ElevatedButton(
                onPressed: _busy ? null : () => _westernUnionSendAction(tx, 'rejected'),
                child: Text('reconcile_refund'.tr()),
              ),
          ]),
          Text(
            walletFunded
                ? 'wallet_rejection_refunds_once'.tr()
                : 'provider_funded_rejection_refund'.tr(),
            style: const TextStyle(fontSize: 11, color: Colors.grey),
          ),
        ]),
      ),
    );
  }

  Future<void> _walletServiceAction(Map<String, dynamic> tx, String status) async {
    var reason = '';
    if (status == 'rejected') {
      final value = await _askValue('rejection_reason'.tr(), 'explain_request_rejection'.tr());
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
        Text('${'network'.tr()}: ${tx['carrier'] ?? '-'} · ${'recipient'.tr()}: ${tx['receiver_name'] ?? '-'}'),
        if (tx['bank'] != null && tx['bank'].toString().isNotEmpty)
          Text('${'bank'.tr()}: ${tx['bank']} · ${'account'.tr()}: ${tx['bank_number'] ?? '-'}'),
        Text('${'phone'.tr()}: ${tx['receiver_phone'] ?? '-'}'),
        Text('Amount: ${tx['amount']} XAF · Fee: ${tx['fee']} XAF · Wallet debit: ${tx['total']} XAF'),
        Text('User: ${tx['user_id']} · Status: ${tx['status']}'),
        Wrap(spacing: 8, children: [
          if (tx['status'] == 'pending')
            ElevatedButton(onPressed: _busy ? null : () => _walletServiceAction(tx, 'approved'), child: Text('mark_fulfilled'.tr())),
          if (tx['status'] == 'pending')
            OutlinedButton(onPressed: _busy ? null : () => _walletServiceAction(tx, 'rejected'), child: Text('reject_refund'.tr())),
          if (tx['status'] == 'rejected' && tx['refunded'] != true)
            ElevatedButton(onPressed: _busy ? null : () => _walletServiceAction(tx, 'rejected'), child: Text('reconcile_refund'.tr())),
        ]),
        Text('complete_external_payout_first'.tr(), style: TextStyle(fontSize: 11, color: Colors.grey)),
      ]),
    ),
  );

  Future<void> _vertoAction(Map<String, dynamic> tx, String status) async {
    String note = '';
    if (status == 'failed') {
      final value = await _askValue('reject_transfer'.tr(), 'enter_rejection_reason'.tr());
      if (value == null) return;
      note = value;
    } else {
      final value = await _askValue(
        status == 'success' ? 'confirm_manual_payout'.tr() : 'admin_note_optional'.tr(),
        status == 'success'
            ? 'confirm_recipient_received_funds'.tr()
            : 'optional_processing_note'.tr(),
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
            Text('verto_manual_payout'.tr() + ' · ${tx['id']}', style: const TextStyle(fontWeight: FontWeight.bold)),
            Text('${'recipient'.tr()}: ${details.values.isEmpty ? '-' : details.values.first}'),
            Text('${'destination'.tr()}: ${tx['country']} · ${tx['payout_method']}'),
            Text('${'sent'.tr()}: ${tx['send_amount']} ${tx['send_currency']} · ${'fee'.tr()}: ${tx['fee']} ${tx['send_currency']}'),
            Text('${'recipient_gets'.tr()}: ${tx['receive_amount']} ${tx['receive_currency']}'),
            Text('${'wallet_debit'.tr()}: ${tx['total']} ${tx['send_currency']}'),
            Text('User: ${tx['user_id']} · Status: ${tx['status']}'),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 4, children: [
              if (tx['status'] == 'pending')
                OutlinedButton(
                  onPressed: _busy ? null : () => _vertoAction(tx, 'processing'),
                  child: Text('mark_processing'.tr()),
                ),
              if (tx['status'] == 'pending' || tx['status'] == 'processing')
                ElevatedButton(
                  onPressed: _busy ? null : () => _vertoAction(tx, 'success'),
                  child: Text('mark_paid'.tr()),
                ),
              if (tx['status'] == 'pending' || tx['status'] == 'processing')
                OutlinedButton(
                  onPressed: _busy ? null : () => _vertoAction(tx, 'failed'),
                  child: Text('reject_refund'.tr()),
                ),
              if (tx['status'] == 'failed' && tx['refunded'] != true)
                ElevatedButton(
                  onPressed: _busy ? null : () => _vertoAction(tx, 'failed'),
                  child: Text('reconcile_refund'.tr()),
                ),
            ]),
            Text(
              'super_admin_manual_payout_note'.tr(),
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
      final value = await _askValue('payout_reference'.tr(), 'enter_momo_orange_reference'.tr());
      if (value == null) return;
      reference = value;
    }
    if (status == 'rejected' || status == 'failed') {
      final value = await _askValue('rejection_reason'.tr(), 'explain_withdrawal_not_paid'.tr());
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
        Text('${'mtcn'.tr()}: ${tx['mtcn_code']}', style: const TextStyle(fontWeight: FontWeight.bold)),
        Text('${'sender'.tr()}: ${tx['sender_name']} · ${tx['sender_country']}'),
        Text('${'receiver'.tr()}: ${tx['receiver_name']} · ${tx['receiver_phone']}'),
        Text('${'requested_credit'.tr()}: ${tx['amount']} ${tx['currency']}'),
        Text('${'user'.tr()}: ${tx['user_id']}'),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          if (tx['status'] == 'pending' || tx['status'] == 'approved')
            ElevatedButton.icon(
              onPressed: _busy ? null : () => _verifyReceive(tx),
              icon: const Icon(Icons.verified),
              label: Text(tx['status'] == 'approved' ? 'reconcile_credit'.tr() : 'verify_credit'.tr()),
            ),
          if (tx['status'] == 'pending')
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _rejectReceive(tx),
              icon: const Icon(Icons.close),
              label: Text('reject'.tr()),
            ),
        ]),
        Text('credit_after_provider_verification'.tr(),
          style: TextStyle(fontSize: 11, color: Colors.grey)),
      ]),
    ),
  );

  Widget _withdrawalCard(Map<String, dynamic> tx) => Card(
    margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${'withdrawal'.tr()} ${tx['id']}', style: const TextStyle(fontWeight: FontWeight.bold)),
        Text('${'recipient'.tr()}: ${tx['receiver_name']} · ${tx['receiver_phone']}'),
        Text('${'amount'.tr()}: ${tx['amount']} ${tx['currency']} · ${'fee'.tr()}: ${tx['fee']} · ${'total_reserved'.tr()}: ${tx['total']}'),
        Text('${'method'.tr()}: ${tx['method']} · ${'status'.tr()}: ${tx['status'].toString().tr()}'),
        Text('${'user'.tr()}: ${tx['user_id']}'),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 4, children: [
          if (tx['status'] == 'pending')
            OutlinedButton(onPressed: _busy ? null : () => _withdrawAction(tx, 'approved'), child: Text('approve'.tr())),
          if (tx['status'] == 'pending' || tx['status'] == 'approved')
            OutlinedButton(onPressed: _busy ? null : () => _withdrawAction(tx, 'processing'), child: Text('processing'.tr())),
          if (tx['status'] == 'approved' || tx['status'] == 'processing')
            ElevatedButton(
              onPressed: _busy ? null : () => _withdrawAction(tx, 'paid'),
              child: Text('mark_paid'.tr()),
            ),
          if (tx['status'] == 'pending')
            OutlinedButton(
              onPressed: _busy ? null : () => _withdrawAction(tx, 'rejected'),
              child: Text('reject_refund'.tr()),
            ),
          if (tx['status'] == 'pending' || tx['status'] == 'approved' || tx['status'] == 'processing')
            OutlinedButton(
              onPressed: _busy ? null : () => _withdrawAction(tx, 'failed'),
              child: Text('failed_refund'.tr()),
            ),
          if ((tx['status'] == 'rejected' || tx['status'] == 'failed') && tx['refunded'] != true)
            ElevatedButton(
              onPressed: _busy ? null : () => _withdrawAction(tx, tx['status'].toString()),
              child: Text('reconcile_refund'.tr()),
            ),
        ]),
        Text('refund_reserved_amount_once'.tr(),
          style: TextStyle(fontSize: 11, color: Colors.grey)),
      ]),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('admin_financial_operations'.tr()),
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
                    ElevatedButton(onPressed: _loadQueue, child: Text('retry'.tr())),
                  ]),
                ))
              : Stack(children: [
                  RefreshIndicator(
                    onRefresh: _loadQueue,
                    child: ListView(
                      children: [
                        _sectionTitle('western_union_receive_verification'.tr(), _westernUnion.length),
                        if (_westernUnion.isEmpty)
                          Padding(padding: const EdgeInsets.all(16), child: Text('no_pending_receive_requests'.tr()))
                        else
                          ..._westernUnion.map(_westernUnionCard),
                        _sectionTitle('western_union_sends_wallet_funded'.tr(), _westernUnionSends.length),
                        if (_westernUnionSends.isEmpty)
                          Padding(padding: const EdgeInsets.all(16), child: Text('no_pending_western_union_sends'.tr()))
                        else
                          ..._westernUnionSends.map(_westernUnionSendCard),
                        _sectionTitle('wallet_funded_services'.tr(), _walletServices.length),
                        if (_walletServices.isEmpty)
                          Padding(padding: const EdgeInsets.all(16), child: Text('no_pending_wallet_services'.tr()))
                        else
                          ..._walletServices.map(_walletServiceCard),
                        _sectionTitle('verto_manual_payout'.tr(), _vertoTransfers.length),
                        if (_vertoTransfers.isEmpty)
                          Padding(padding: const EdgeInsets.all(16), child: Text('no_pending_verto_transfers'.tr()))
                        else
                          ..._vertoTransfers.map(_vertoCard),
                        _sectionTitle('withdrawals'.tr(), _withdrawals.length),
                        if (_withdrawals.isEmpty)
                          Padding(padding: const EdgeInsets.all(16), child: Text('no_pending_withdrawals'.tr()))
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
