import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:easy_localization/easy_localization.dart';
import 'transaction_list.dart';

class MyCardTransactionsPage extends StatefulWidget {
  const MyCardTransactionsPage({super.key});

  @override
  State<MyCardTransactionsPage> createState() => _MyCardTransactionsPageState();
}

class _MyCardTransactionsPageState extends State<MyCardTransactionsPage>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  String sendFilter = 'all';
  String receiveFilter = 'all';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  Widget _buildFilterChips(String card) {
    final selected = card == 'Access Prepaid Mastercard' ? sendFilter : receiveFilter;
    final onSelect = (String val) {
      setState(() {
        if (card == 'Access Prepaid Mastercard') sendFilter = val;
        if (card == 'UBA Prepaid VISA Card') receiveFilter = val;
      });
    };

    return Wrap(
      spacing: 8,
      children: ['all', 'pending', 'approved', 'rejected'].map((status) {
        final isSelected = selected == status;
        return ChoiceChip(
          label: Text(
            status.tr(),
            style: TextStyle(
              color: isSelected ? Colors.white : Colors.grey[300],
            ),
          ),
          selected: isSelected,
          onSelected: (_) => onSelect(status),
          selectedColor: Theme.of(context).colorScheme.primary,
          backgroundColor: Colors.grey[800],
        );
      }).toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return const SizedBox(); // Or redirect to login

    return Scaffold(
      backgroundColor: const Color(0xFF0B0B0B),
      appBar: AppBar(
        backgroundColor: const Color(0xFF141414),
        elevation: 0,
        title: Text('my_transactions'.tr(), style: const TextStyle(color: Colors.white)),
        bottom: TabBar(
          controller: _tabController,
          onTap: (_) => setState(() {}),
          indicatorColor: Theme.of(context).colorScheme.primary,
          labelColor: Theme.of(context).colorScheme.primary,
          unselectedLabelColor: Colors.grey[500],
          tabs: [
            Tab(text: 'Access Prepaid Mastercard'.tr()),
            Tab(text: 'UBA Prepaid VISA Card'.tr()),
          ],
        ),
      ),
      body: Column(
        children: [
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: _tabController.index == 0
                ? _buildFilterChips('Access Prepaid MasdterCard')
                : _buildFilterChips('UBA Prepaid VISA Card'),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                TransactionList(card: 'Access Prepaid Mastercard', filter: sendFilter),
                TransactionList(card: 'UBA Prepaid VISA Card', filter: receiveFilter),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
