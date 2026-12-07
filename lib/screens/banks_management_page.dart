// banks_management_page.dart
import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'; // for clipboard
// import 'package:easy_localization/easy_localization.dart'; // make sure your app has easy_localization configured

class BanksManagementPage extends StatefulWidget {
  const BanksManagementPage({super.key});

  @override
  State<BanksManagementPage> createState() => _BanksManagementPageState();
}

class _BanksManagementPageState extends State<BanksManagementPage> {
  final FirebaseFirestore firestore = FirebaseFirestore.instance;

  // Theme colors (from your app)
  static const backgroundColor = Color(0xFF0A0A0A);
  static final cardColor = Colors.grey[900];
  static const accentColor = Colors.orange;

  // Search + debounce
  final TextEditingController _searchController = TextEditingController();
  Timer? _debounce;
  String _search = '';

  // Pagination
  int itemsPerPage = 10;
  int currentPage = 0;

  // Undo delete
  Map<String, dynamic>? _lastDeletedDoc;
  String? _lastDeletedDocId;
  Timer? _undoTimer;

  @override
  void dispose() {
    _searchController.dispose();
    _debounce?.cancel();
    _undoTimer?.cancel();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      setState(() {
        _search = value.trim().toLowerCase();
        currentPage = 0;
      });
    });
  }

  void _showSnack(String message, {String? actionLabel, VoidCallback? onAction}) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    final snack = SnackBar(
      content: Text(message),
      action: actionLabel != null && onAction != null
          ? SnackBarAction(
              label: actionLabel,
              onPressed: onAction,
              textColor: Colors.white,
            )
          : null,
      backgroundColor: cardColor,
      duration: const Duration(seconds: 6),
    );
    ScaffoldMessenger.of(context).showSnackBar(snack);
  }

  Future<void> _toggleActive(String docId, bool newValue) async {
    await firestore.collection('banks').doc(docId).update({'active': newValue});
    _showSnack('Bank ${newValue ? 'activated' : 'deactivated'}'); // or tr()
  }

  Future<void> _deleteDoc(String docId) async {
    final docRef = firestore.collection('banks').doc(docId);
    final snapshot = await docRef.get();
    if (!snapshot.exists) return;
    _lastDeletedDoc = snapshot.data() as Map<String, dynamic>;
    _lastDeletedDocId = snapshot.id;
    await docRef.delete();

    // Start undo timer: clicking undo will restore
    _undoTimer?.cancel();
    _undoTimer = Timer(const Duration(seconds: 6), () {
      _lastDeletedDoc = null;
      _lastDeletedDocId = null;
    });

    _showSnack('Bank deleted', actionLabel: 'Undo', onAction: () async {
      if (_lastDeletedDoc != null && _lastDeletedDocId != null) {
        await firestore.collection('banks').doc(_lastDeletedDocId).set(_lastDeletedDoc!);
        _lastDeletedDoc = null;
        _lastDeletedDocId = null;
      }
    });
  }

  Future<void> _showBankForm({Map<String, dynamic>? initial, String? docId}) async {
    // initial == null => create mode, otherwise edit mode
    final isEdit = initial != null && docId != null;

    String bankName = initial?['bank_name']?.toString() ?? '';
    String accountName = initial?['account_name']?.toString() ?? '';
    String accountNumber = initial?['account_number']?.toString() ?? '';
    String country = initial?['country']?.toString() ?? '';
    String currency = initial?['currency']?.toString() ?? '';
    String iban = initial?['iban']?.toString() ?? '';
    String swift = initial?['swift']?.toString() ?? '';
    bool active = initial?['active'] == true;

    // custom fields (existing keys other than core ones)
    final coreKeys = {
      'bank_name',
      'account_name',
      'account_number',
      'country',
      'currency',
      'iban',
      'swift',
      'active'
    };
    final List<MapEntry<String, String>> customFields = [];
    if (initial != null) {
      for (final e in initial.entries) {
        if (!coreKeys.contains(e.key)) {
          customFields.add(MapEntry(e.key, e.value?.toString() ?? ''));
        }
      }
    }

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return StatefulBuilder(builder: (context, setStateDialog) {
          // validation examples
          String ibanHint = '';
          if (iban.isNotEmpty && iban.length < 10) {
            ibanHint = 'IBAN looks short';
          }

          bool valid = bankName.isNotEmpty && accountName.isNotEmpty;

          return Dialog(
            backgroundColor: backgroundColor,
            insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 860),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // header
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            isEdit ? 'Edit Bank' : 'Add Bank', // tr()
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close, color: Colors.white),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    // form
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Left column (core fields)
                        Expanded(
                          flex: 3,
                          child: Column(
                            children: [
                              _labelledTextField(
                                label: 'Bank name',
                                value: bankName,
                                onChanged: (v) => setStateDialog(() => bankName = v),
                                hint: 'e.g., BNP Paribas France',
                              ),
                              const SizedBox(height: 8),
                              _labelledTextField(
                                label: 'Account name',
                                value: accountName,
                                onChanged: (v) => setStateDialog(() => accountName = v),
                              ),
                              const SizedBox(height: 8),
                              _labelledTextField(
                                label: 'Account number',
                                value: accountNumber,
                                onChanged: (v) => setStateDialog(() => accountNumber = v),
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: _labelledTextField(
                                      label: 'Country',
                                      value: country,
                                      onChanged: (v) => setStateDialog(() => country = v),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: _labelledTextField(
                                      label: 'Currency',
                                      value: currency,
                                      onChanged: (v) => setStateDialog(() => currency = v),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              _labelledTextField(
                                label: 'IBAN',
                                value: iban,
                                onChanged: (v) => setStateDialog(() {
                                  iban = v;
                                }),
                                hint: ibanHint,
                                suffix: IconButton(
                                  icon: const Icon(Icons.copy, color: accentColor),
                                  onPressed: () {
                                    Clipboard.setData(ClipboardData(text: iban));
                                    _showSnack('Copied IBAN to clipboard');
                                  },
                                ),
                              ),
                              const SizedBox(height: 8),
                              _labelledTextField(
                                label: 'SWIFT',
                                value: swift,
                                onChanged: (v) => setStateDialog(() => swift = v),
                                suffix: IconButton(
                                  icon: const Icon(Icons.copy, color: accentColor),
                                  onPressed: () {
                                    Clipboard.setData(ClipboardData(text: swift));
                                    _showSnack('Copied SWIFT to clipboard');
                                  },
                                ),
                              ),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Switch(
                                    value: active,
                                    activeColor: accentColor,
                                    onChanged: (val) => setStateDialog(() => active = val),
                                  ),
                                  const SizedBox(width: 8),
                                  const Text('Active', style: TextStyle(color: Colors.white)),
                                ],
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(width: 16),

                        // Right column (custom fields)
                        Expanded(
                          flex: 2,
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: cardColor,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Custom fields', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                                const SizedBox(height: 8),
                                ...customFields.asMap().entries.map((entry) {
                                  final idx = entry.key;
                                  final kv = entry.value;
                                  return Padding(
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          flex: 5,
                                          child: TextFormField(
                                            initialValue: kv.key,
                                            style: const TextStyle(color: Colors.white),
                                            decoration: const InputDecoration(
                                              hintText: 'Key',
                                              hintStyle: TextStyle(color: Colors.white54),
                                              isDense: true,
                                              border: OutlineInputBorder(borderSide: BorderSide.none),
                                            ),
                                            onChanged: (v) => setStateDialog(() => customFields[idx] = MapEntry(v, customFields[idx].value)),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          flex: 6,
                                          child: TextFormField(
                                            initialValue: kv.value,
                                            style: const TextStyle(color: Colors.white),
                                            decoration: const InputDecoration(
                                              hintText: 'Value',
                                              hintStyle: TextStyle(color: Colors.white54),
                                              isDense: true,
                                              border: OutlineInputBorder(borderSide: BorderSide.none),
                                            ),
                                            onChanged: (v) => setStateDialog(() => customFields[idx] = MapEntry(customFields[idx].key, v)),
                                          ),
                                        ),
                                        IconButton(
                                          icon: const Icon(Icons.delete, color: Colors.red),
                                          onPressed: () => setStateDialog(() => customFields.removeAt(idx)),
                                        ),
                                      ],
                                    ),
                                  );
                                }),
                                TextButton.icon(
                                  onPressed: () => setStateDialog(() => customFields.add(const MapEntry('', ''))),
                                  icon: const Icon(Icons.add, color: accentColor),
                                  label: const Text('Add field', style: TextStyle(color: Colors.white)),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.of(context).pop(),
                          child: const Text('Cancel', style: TextStyle(color: Colors.white)),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(backgroundColor: accentColor),
                          onPressed: valid
                              ? () async {
                                  // assemble payload
                                  final payload = <String, dynamic>{
                                    'bank_name': bankName,
                                    'account_name': accountName,
                                    'account_number': accountNumber,
                                    'country': country,
                                    'currency': currency,
                                    'iban': iban,
                                    'swift': swift,
                                    'active': active,
                                    'timestamp': FieldValue.serverTimestamp(),
                                  };

                                  // merge custom
                                  for (final e in customFields) {
                                    if ((e.key).trim().isNotEmpty) {
                                      payload[e.key.trim()] = e.value;
                                    }
                                  }

                                  try {
                                    if (isEdit) {
                                      await firestore.collection('banks').doc(docId).update(payload);
                                      _showSnack('Bank updated');
                                    } else {
                                      await firestore.collection('banks').add(payload);
                                      _showSnack('Bank added');
                                    }
                                    Navigator.of(context).pop();
                                  } catch (err) {
                                    _showSnack('Error saving bank: $err');
                                  }
                                }
                              : null,
                          child: Text(isEdit ? 'Save' : 'Create', style: const TextStyle(color: Colors.black)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        });
      },
    );
  }

  Widget _labelledTextField({
    required String label,
    required String value,
    required ValueChanged<String> onChanged,
    String? hint,
    Widget? suffix,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: Colors.white70)),
        const SizedBox(height: 6),
        TextFormField(
          initialValue: value,
          onChanged: onChanged,
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: const TextStyle(color: Colors.white38),
            filled: true,
            fillColor: cardColor,
            suffixIcon: suffix,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    // stream
    final stream = firestore.collection('banks').orderBy('bank_name').snapshots();

    return Scaffold(
      backgroundColor: backgroundColor,
      appBar: AppBar(
        backgroundColor: accentColor,
        elevation: 0,
        title: const Text('Banks Management', style: TextStyle(color: Colors.black)), // tr()
        iconTheme: const IconThemeData(color: Colors.black),
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: accentColor,
        label: const Text('Add Bank', style: TextStyle(color: Colors.black)),
        icon: const Icon(Icons.add, color: Colors.black),
        onPressed: () => _showBankForm(),
      ),
      body: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            // top controls
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    onChanged: _onSearchChanged,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search, color: Colors.white54),
                      hintText: 'Search by bank, country, currency...', // tr()
                      hintStyle: const TextStyle(color: Colors.white54),
                      filled: true,
                      fillColor: cardColor,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                      contentPadding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(color: cardColor, borderRadius: BorderRadius.circular(10)),
                  child: Row(
                    children: [
                      const Icon(Icons.info_outline, color: Colors.white54),
                      const SizedBox(width: 8),
                      StreamBuilder<QuerySnapshot>(
                        stream: firestore.collection('banks').snapshots(),
                        builder: (context, s) {
                          final total = s.hasData ? s.data!.docs.length : 0;
                          final active = s.hasData ? s.data!.docs.where((d) => (d.data() as Map<String, dynamic>)['active'] == true).length : 0;
                          return Text('$total banks • $active active', style: const TextStyle(color: Colors.white70));
                        },
                      ),
                    ],
                  ),
                )
              ],
            ),
            const SizedBox(height: 12),

            // list area
            Expanded(
              child: StreamBuilder<QuerySnapshot>(
                stream: stream,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return Center(child: Text('Error: ${snapshot.error}', style: const TextStyle(color: Colors.white)));
                  }
                  if (!snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator(color: accentColor));
                  }

                  List<QueryDocumentSnapshot> docs = snapshot.data!.docs;

                  // client-side filter
                  if (_search.isNotEmpty) {
                    docs = docs.where((d) {
                      final m = d.data() as Map<String, dynamic>;
                      final combined = '${m['bank_name'] ?? ''} ${m['country'] ?? ''} ${m['currency'] ?? ''} ${d.id}';
                      return combined.toLowerCase().contains(_search);
                    }).toList();
                  }

                  final totalPages = (docs.length / itemsPerPage).ceil().clamp(1, 9999);
                  final paginated = docs.skip(currentPage * itemsPerPage).take(itemsPerPage).toList();

                  return LayoutBuilder(builder: (context, constraints) {
                    final wide = constraints.maxWidth > 900;
                    if (wide) {
                      // DataTable style
                      return Column(
                        children: [
                          Expanded(
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: DataTable(
                                headingRowColor: MaterialStateProperty.all(accentColor.withOpacity(0.95)),
                                dataRowColor: MaterialStateProperty.all(cardColor),
                                columns: const [
                                  DataColumn(label: Text('Doc ID', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold))),
                                  DataColumn(label: Text('Bank', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold))),
                                  DataColumn(label: Text('Country', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold))),
                                  DataColumn(label: Text('Currency', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold))),
                                  DataColumn(label: Text('IBAN', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold))),
                                  DataColumn(label: Text('SWIFT', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold))),
                                  DataColumn(label: Text('Active', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold))),
                                  DataColumn(label: Text('Actions', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold))),
                                ],
                                rows: paginated.map((doc) {
                                  final d = doc.data() as Map<String, dynamic>;
                                  final activeVal = d['active'] == true;
                                  return DataRow(cells: [
                                    DataCell(Text(doc.id, style: const TextStyle(color: Colors.white))),
                                    DataCell(Text(d['bank_name'] ?? '-', style: const TextStyle(color: Colors.white))),
                                    DataCell(Text(d['country'] ?? '-', style: const TextStyle(color: Colors.white))),
                                    DataCell(Text(d['currency'] ?? '-', style: const TextStyle(color: Colors.white))),
                                    DataCell(Row(
                                      children: [
                                        Expanded(child: Text(d['iban'] ?? '-', style: const TextStyle(color: Colors.white))),
                                        IconButton(
                                          icon: const Icon(Icons.copy, color: accentColor),
                                          onPressed: () {
                                            Clipboard.setData(ClipboardData(text: d['iban']?.toString() ?? ''));
                                            _showSnack('IBAN copied');
                                          },
                                        )
                                      ],
                                    )),
                                    DataCell(Text(d['swift'] ?? '-', style: const TextStyle(color: Colors.white))),
                                    DataCell(Switch(
                                      value: activeVal,
                                      activeColor: accentColor,
                                      onChanged: (v) => _toggleActive(doc.id, v),
                                    )),
                                    DataCell(Row(
                                      children: [
                                        IconButton(
                                          icon: const Icon(Icons.edit, color: accentColor),
                                          onPressed: () => _showBankForm(initial: d, docId: doc.id),
                                        ),
                                        IconButton(
                                          icon: const Icon(Icons.delete, color: Colors.red),
                                          onPressed: () async {
                                            final confirmed = await showDialog<bool>(
                                              context: context,
                                              builder: (ctx) => AlertDialog(
                                                backgroundColor: backgroundColor,
                                                title: const Text('Confirm delete', style: TextStyle(color: Colors.white)),
                                                content: const Text('Delete this bank?', style: TextStyle(color: Colors.white70)),
                                                actions: [
                                                  TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel', style: TextStyle(color: Colors.white))),
                                                  TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Delete', style: TextStyle(color: Colors.red))),
                                                ],
                                              ),
                                            );
                                            if (confirmed == true) _deleteDoc(doc.id);
                                          },
                                        ),
                                      ],
                                    )),
                                  ]);
                                }).toList(),
                              ),
                            ),
                          ),

                          // pagination
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.arrow_back, color: accentColor),
                                onPressed: currentPage > 0 ? () => setState(() => currentPage--) : null,
                              ),
                              Text('Page ${currentPage + 1} of $totalPages', style: const TextStyle(color: Colors.white)),
                              IconButton(
                                icon: const Icon(Icons.arrow_forward, color: accentColor),
                                onPressed: currentPage < totalPages - 1 ? () => setState(() => currentPage++) : null,
                              ),
                            ],
                          )
                        ],
                      );
                    }

                    // Mobile: cards
                    return ListView.builder(
                      itemCount: paginated.length,
                      itemBuilder: (context, idx) {
                        final doc = paginated[idx];
                        final d = doc.data() as Map<String, dynamic>;
                        return Card(
                          color: cardColor,
                          margin: const EdgeInsets.only(bottom: 12),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    CircleAvatar(
                                      backgroundColor: accentColor,
                                      child: Text(
                                        (d['bank_name']?.toString().split(' ').map((s) => s.isNotEmpty ? s[0] : '').take(2).join() ?? 'B').toUpperCase(),
                                        style: const TextStyle(color: Colors.black),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(d['bank_name'] ?? '-', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                                          const SizedBox(height: 4),
                                          Text('${d['country'] ?? '-'} • ${d['currency'] ?? '-'}', style: const TextStyle(color: Colors.white70)),
                                        ],
                                      ),
                                    ),
                                    Switch(
                                      value: d['active'] == true,
                                      activeColor: accentColor,
                                      onChanged: (v) => _toggleActive(doc.id, v),
                                    ),
                                    PopupMenuButton<String>(
                                      icon: const Icon(Icons.more_vert, color: accentColor),
                                      onSelected: (value) async {
                                        if (value == 'edit') {
                                          _showBankForm(initial: d, docId: doc.id);
                                        } else if (value == 'delete') {
                                          final confirmed = await showDialog<bool>(
                                            context: context,
                                            builder: (ctx) => AlertDialog(
                                              backgroundColor: backgroundColor,
                                              title: const Text('Confirm delete', style: TextStyle(color: Colors.white)),
                                              content: const Text('Delete this bank?', style: TextStyle(color: Colors.white70)),
                                              actions: [
                                                TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel', style: TextStyle(color: Colors.white))),
                                                TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Delete', style: TextStyle(color: Colors.red))),
                                              ],
                                            ),
                                          );
                                          if (confirmed == true) _deleteDoc(doc.id);
                                        }
                                      },
                                      itemBuilder: (context) => const [
                                        PopupMenuItem(value: 'edit', child: Text('Edit')),
                                        PopupMenuItem(value: 'delete', child: Text('Delete')),
                                      ],
                                    )
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Text('IBAN: ${d['iban'] ?? '-'}', style: const TextStyle(color: Colors.white70)),
                                const SizedBox(height: 4),
                                Text('SWIFT: ${d['swift'] ?? '-'}', style: const TextStyle(color: Colors.white70)),
                                const SizedBox(height: 8),
                                Row(
                                  children: [
                                    TextButton.icon(
                                      onPressed: () {
                                        Clipboard.setData(ClipboardData(text: d['iban']?.toString() ?? ''));
                                        _showSnack('IBAN copied');
                                      },
                                      icon: const Icon(Icons.copy, color: accentColor),
                                      label: const Text('Copy IBAN', style: TextStyle(color: Colors.white)),
                                    ),
                                    const Spacer(),
                                    TextButton(
                                      onPressed: () => _showBankForm(initial: d, docId: doc.id),
                                      child: const Text('View / Edit', style: TextStyle(color: Colors.white)),
                                    ),
                                  ],
                                )
                              ],
                            ),
                          ),
                        );
                      },
                    );
                  });
                },
              ),
            )
          ],
        ),
      ),
    );
  }
}
