import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:mya_switch/theme.dart';
import 'transaction_list.dart';

class MyTransactionsPage extends StatefulWidget {
  const MyTransactionsPage({super.key});

  @override
  State<MyTransactionsPage> createState() => _MyTransactionsPageState();
}

class _MyTransactionsPageState extends State<MyTransactionsPage>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  String sendFilter = 'all';
  String receiveFilter = 'all';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Widget _buildFilterChips(String type) {
    final scheme = Theme.of(context).colorScheme;
    final selected = type == 'send' ? sendFilter : receiveFilter;
    final onSelect = (String val) {
      setState(() {
        if (type == 'send') sendFilter = val;
        if (type == 'receive') receiveFilter = val;
      });
    };

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: ['all', 'pending', 'approved', 'rejected'].map((status) {
        final isSelected = selected == status;
        return ChoiceChip(
          label: Text(status.tr()),
          selected: isSelected,
          onSelected: (_) => onSelect(status),
          selectedColor: MyaColors.brand,
          backgroundColor: scheme.surfaceContainerLow,
          side: BorderSide(
            color: isSelected ? MyaColors.brand : scheme.outline,
          ),
          labelStyle: TextStyle(
            color: isSelected
                ? scheme.onPrimary
                : scheme.onSurface,
            fontWeight: FontWeight.w600,
          ),
          showCheckmark: isSelected,
          checkmarkColor: scheme.onPrimary,
        );
      }).toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return const SizedBox.shrink();

    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text('my_transactions'.tr()),
        bottom: TabBar(
          controller: _tabController,
          onTap: (_) => setState(() {}),
          indicatorColor: scheme.primary,
          labelColor: scheme.primary,
          unselectedLabelColor: scheme.onSurfaceVariant,
          tabs: [
            Tab(text: 'send'.tr()),
            Tab(text: 'receive'.tr()),
          ],
        ),
      ),
      body: Column(
        children: [
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Align(
              alignment: Alignment.centerLeft,
              child: _buildFilterChips(
                _tabController.index == 0 ? 'send' : 'receive',
              ),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                TransactionList(type: 'send', filter: sendFilter),
                TransactionList(type: 'receive', filter: receiveFilter),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
