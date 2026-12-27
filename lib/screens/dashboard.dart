import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'legal_information_page.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:mya_switch/user_data/transactionhistorypage.dart';
import 'mtn_to_prepaid.dart';
import 'local_transfer_screen.dart';
import 'bank_transfer_screen.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:mya_switch/theme.dart';
import 'package:mya_switch/wu_trans/my_transactions_page.dart';
import 'westernunionsendpage.dart';
import 'westernunionreceivepage.dart';
import 'package:mya_switch/prepaid_trans/my_transactions_page.dart';
// ignore: unused_import
import 'package:mya_switch/verto_transfer/SendMoneyHomePage.dart';

class AppColors {
  static const Color scaffoldBg = Color(0xFF000000); // true black background
  static const Color topBar = Color(0xFF0B0B0B);     // black app bar area
  static const Color cardBg = Color(0xFF141414);
  static const Color cardBgSoft = Color(0xFF0D0D0D); // slight contrast area
  static const Color cardBorder = Color(0xFF252525);
  static const Color orange = MyaColors.brand;
  static const Color orangeDark = MyaColors.brandDeep;
  static const Color muted = Color(0xFF9B9B9B);
  static const Color onBlackSoft = Color(0xFFCCCCCC);
}

/// Breakpoints (phones vs tablets) _ServiceCardCentered WelcomeHeader
class AppBreakpoints {
  static const double tabletMinWidth = 720; // tablets only
  static bool isTablet(BuildContext context) =>
      MediaQuery.of(context).size.width >= tabletMinWidth;
}

class DashboardPage extends StatefulWidget {
  final Function(int) onTabChange;
  const DashboardPage({Key? key, required this.onTabChange}) : super(key: key);
  
  

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  String userName = 'Utilisateur'; // Default value

   @override
  void initState() {
    super.initState();
    _checkAuthAndFetchData();
  }

Future<void> _checkAuthAndFetchData() async {
  final user = FirebaseAuth.instance.currentUser;

  if (user == null) {
    // Delay to ensure build context is ready before navigation
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Navigator.of(context).pushReplacementNamed('/login');
    });
    return;
  }

  try {
    final userDoc = await FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid)
        .get();

    if (userDoc.exists) {
      setState(() {
        userName = userDoc['fullName'] ?? 'User';
      });
    }
  } catch (e) {
    debugPrint('Error fetching user data: $e');
  }
}



  EdgeInsets _pagePadding(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    // Slightly larger horizontal padding on wide phones / tablets
    final horizontal = width >= 420 ? 20.0 : 16.0;
    return EdgeInsets.fromLTRB(horizontal, 16, horizontal, 16);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            TopBar(userName: userName),
            Expanded(
              child: SingleChildScrollView(
                padding: _pagePadding(context),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children:  [
                    WelcomeHeader(),
                    SizedBox(height: 18),
                    QuickActionsRow(onRecharge: () => widget.onTabChange(1)),
                    SizedBox(height: 22),
                    SectionHeader(text: tr('available_services')),
                    SizedBox(height: 12),

                    /// ✅ Services Grid Wrapper for contrast background
                    ServicesSectionWrapper(),

                    SizedBox(height: 20),
                    BottomPromoBanner(onTap: _showWesternUnionOptions),
                    SizedBox(height: 26),
                    FooterNote(),
                    SizedBox(height: 24),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
 
  void _showWesternUnionOptions() {
  showDialog(
    context: context,
    builder: (_) => AlertDialog(
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Center(
        child: Text(
          'WESTERN UNION',
          style: TextStyle(
            color: Theme.of(context).colorScheme.primary,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ElevatedButton.icon(
            icon: const Icon(Icons.send),
            label: Text('send_money'.tr()),
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.primary,
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
              minimumSize: const Size(double.infinity, 45),
            ),
            onPressed: () {
              Navigator.pop(context); // close dialog
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const WesternUnionSendPage()),
              );
            },
          ),
          const SizedBox(height: 10),
          ElevatedButton.icon(
            icon: const Icon(Icons.download),
            label: Text('receive_money'.tr()),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orange,
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
              minimumSize: const Size(double.infinity, 45),
            ),
            onPressed: () {
              Navigator.pop(context); // close dialog
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const WesternUnionReceivePage()),
              );
            },
          ),
          const SizedBox(height: 10),
          ElevatedButton.icon(
            icon: const Icon(Icons.view_array),
            label: Text('transaction_status'.tr()),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orange,
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
              minimumSize: const Size(double.infinity, 45),
            ),
            onPressed: () {
              Navigator.pop(context); // close dialog
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const MyTransactionsPage()),
              );
            },
          ),
        ],
      ),
    ),
  );
}
void _showPrepaidOptions() {
  showDialog(
    context: context,
    builder: (_) => AlertDialog(
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Center(
        child: Text(
          'PREPAID CARD',
          style: const TextStyle(
            color: Colors.orange,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ElevatedButton.icon(
            icon: const Icon(Icons.send),
            label: Text('send_money_prepaid'.tr()),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orange,
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
              minimumSize: const Size(double.infinity, 45),
            ),
            onPressed: () {
              Navigator.pop(context); // close dialog
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const MtnToPrepaidCardPage()),
              );
            },
          ),

          const SizedBox(height: 10),
          ElevatedButton.icon(
            icon: const Icon(Icons.view_array),
            label: Text('transaction_status_prepaid'.tr()),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orange,
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
              minimumSize: const Size(double.infinity, 45),
            ),
            onPressed: () {
              Navigator.pop(context); // close dialog
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const MyCardTransactionsPage()),
              );
            },
          ),
        ],
      ),
    ),
  );
}



}

class TopBar extends StatelessWidget {
  final String userName;
  const TopBar({super.key, required this.userName});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface),
      child: Row(
        children: [
          // Logo
          Image.asset(
            'assets/images/mya.png',
            height: 34,
            filterQuality: FilterQuality.high,
          ),
          const SizedBox(width: 10),

          // App name + user name stacked
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'MYA SWITCH',
                style: TextStyle(
                  color: AppColors.orange,
                  fontWeight: FontWeight.w800,
                  fontSize: 20,
                  letterSpacing: 0.2,
                ),
              ),
              Text(
                userName,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),

          const Spacer(),

          // Open the same official support channel as the floating WhatsApp button.
          InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () async {
              final uri = Uri.parse('https://wa.me/237695027805');
              if (await canLaunchUrl(uri)) {
                await launchUrl(uri, mode: LaunchMode.externalApplication);
              }
            },
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: Theme.of(context).cardColor,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Theme.of(context).dividerColor),
              ),
              child: const Icon(
                Icons.chat_bubble_outline,
                color: AppColors.orange,
                size: 20,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class WelcomeHeader extends StatelessWidget {
  const WelcomeHeader({super.key});

  @override
  Widget build(BuildContext context) {
    // Fixed sizes (not scaled by width) to match the screenshot
    return  Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'welcome_title'.tr(),
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w700,
            color: Theme.of(context).colorScheme.onSurface,
            height: 1.2,
          ),
        ),
        SizedBox(height: 6),
        Text(
          'welcome_subtitle'.tr(),
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 14,
            height: 1.35,
          ),
        ),
      ],
    );
  }
}

class QuickActionsRow extends StatelessWidget {
  final VoidCallback onRecharge;

  const QuickActionsRow({super.key, required this.onRecharge});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // Three columns on phones, four on tablets. Each tile receives a
        // strict width derived from the actual available viewport width.
        final columns = constraints.maxWidth < 340
            ? 2
            : constraints.maxWidth < 720
                ? 3
                : 4;
        const spacing = 8.0;
        final itemWidth =
            (constraints.maxWidth - spacing * (columns - 1)) / columns;

        final actions = <Widget>[
          _QuickAction(
            icon: Icons.compare_arrows,
            label: 'send_money'.tr(),
            isPrimary: true,
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const SendMoneyHomePage(),
                ),
              );
            },
          ),
          _QuickAction(
            icon: Icons.phone_android,
            label: 'airtime_and_data'.tr(),
            onTap: onRecharge,
          ),
          _QuickAction(
            icon: Icons.credit_card,
            label: 'prepaid_card_recharge'.tr(),
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const MtnToPrepaidCardPage(),
                ),
              );
            },
          ),
          _QuickAction(
            icon: Icons.history,
            label: 'transaction_history'.tr(),
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const TransactionHistoryPage(),
                ),
              );
            },
          ),
        ];

        return Wrap(
          spacing: spacing,
          runSpacing: 14,
          children: actions
              .map(
                (action) => SizedBox(
                  width: itemWidth,
                  child: action,
                ),
              )
              .toList(growable: false),
        );
      },
    );
  }
}


class _QuickAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool isPrimary;

  const _QuickAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.isPrimary = false,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth = constraints.maxWidth;
        final iconBoxSize = (availableWidth * 0.62).clamp(44.0, 70.0).toDouble();
        final iconSize = (iconBoxSize * 0.40).clamp(20.0, 28.0).toDouble();
        final labelStyle = TextStyle(
          color: isPrimary
              ? AppColors.orange
              : Theme.of(context).colorScheme.onSurface,
          fontSize: 11.5,
          height: 1.12,
          fontWeight: FontWeight.w700,
        );

        // Put every word on its own line so translated labels never force
        // the tile wider than its allocated column.
        final stackedLabel = label
            .trim()
            .split(RegExp(r'\s+'))
            .where((word) => word.isNotEmpty)
            .join('\n');

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: GestureDetector(
                onTap: onTap,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: iconBoxSize,
                  height: iconBoxSize,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    gradient: isPrimary
                        ? const LinearGradient(
                            colors: [AppColors.orange, AppColors.orangeDark],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          )
                        : null,
                    color: isPrimary ? null : Theme.of(context).cardColor,
                    border: Border.all(
                      color: isPrimary
                          ? Colors.transparent
                          : Theme.of(context).dividerColor,
                    ),
                    boxShadow: isPrimary
                        ? [
                            BoxShadow(
                              color: AppColors.orange.withOpacity(0.35),
                              blurRadius: 12,
                              spreadRadius: 1,
                            ),
                          ]
                        : const [],
                  ),
                  child: Center(
                    child: Icon(
                      icon,
                      color: isPrimary ? Colors.black : AppColors.orange,
                      size: iconSize,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              stackedLabel,
              textAlign: TextAlign.center,
              softWrap: true,
              overflow: TextOverflow.clip,
              style: labelStyle,
            ),
          ],
        );
      },
    );
  }
}


class SectionHeader extends StatelessWidget {
  final String text;
  const SectionHeader({super.key, required this.text});

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        color: AppColors.orange,
        fontWeight: FontWeight.w700,
        fontSize: 15, // ✅ Smaller, matches design
        letterSpacing: 0.2,
      ),
    );
  }
}

class ServicesSectionWrapper extends StatelessWidget {
  const ServicesSectionWrapper({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.all(Radius.circular(16)),
      ),
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
      child: const ServicesGrid(),
    );
  }
}

class ServicesGrid extends StatelessWidget {
  const ServicesGrid({super.key});

  static final List<_ServiceCardData> items = [
    _ServiceCardData(
      id: 'mobile_money',
  icon: Icons.sync_alt,
  title: tr('mobile_money_transfer'),
  subtitle: tr('mtn_orange_transfer'),
),
_ServiceCardData(
  id: 'card_recharge',
  icon: Icons.credit_card,
  title: tr('prepaid_card_recharge'),
  subtitle: tr('uba_access_bank'),
),
_ServiceCardData(
  id: 'bank_transfer',
  icon: Icons.account_balance,
  title: tr('bank_transfer'),
  subtitle: tr('to_your_uba_access'),
),
_ServiceCardData(
  id: 'western_union',
  icon: Icons.public,
  title: tr('western_union1'),
  subtitle: tr('wu_digital_transfer'),
),
_ServiceCardData(
  id: 'support',
  icon: Icons.headset_mic,
  title: tr('customer_support'),
  subtitle: tr('online_assistance'),
),
_ServiceCardData(
  id: 'gdpr_security',
  icon: Icons.lock_outline,
  title: tr('rgpd_security'),
  subtitle: tr('data_protection'),
),

  ];

  @override
  Widget build(BuildContext context) {
    final isTablet = AppBreakpoints.isTablet(context);
    final crossAxisCount = isTablet ? 3 : 2;

    return GridView.builder(
      itemCount: items.length,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        mainAxisExtent: 145,
        mainAxisSpacing: 14,
        crossAxisSpacing: 12,
      ),
      itemBuilder: (context, index) {
        final item = items[index];

        // ✅ Ajout des redirections en fonction du titre
        return _ServiceCardCentered(
  item: item,
  onTap: () {
    switch (item.id) {
      case 'mobile_money':
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const LocalTransferScreen()),
        );
        break;

      case 'card_recharge':
        final dashboardState = context.findAncestorStateOfType<_DashboardPageState>();
        dashboardState?._showPrepaidOptions();
        break;

      case 'bank_transfer':
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const BankTransferPage()),
        );
        break;

      case 'western_union':
        final dashboardState = context.findAncestorStateOfType<_DashboardPageState>();
        dashboardState?._showWesternUnionOptions();
        break;

      case 'support':
        launchUrl(
          Uri.parse('https://wa.me/237695027805'),
          mode: LaunchMode.externalApplication,
        );
        break;

      case 'gdpr_security':
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => const LegalInformationPage(showPrivacy: true),
          ),
        );
        break;
    }
  },
);

      },
    );
  }
}

class _ServiceCardCentered extends StatelessWidget {
  final _ServiceCardData item;
  final VoidCallback? onTap;

  const _ServiceCardCentered({required this.item, this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Theme.of(context).dividerColor),
        ),
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(item.icon, color: AppColors.orange, size: 34),
              const SizedBox(height: 10),
              Text(
                item.title,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.fade,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  height: 1.2,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                item.subtitle,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.fade,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 9,
                  height: 1.2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ServiceCardData {
  final String id;
  final IconData icon;
  final String title;
  final String subtitle;

  const _ServiceCardData({
    required this.id,
    required this.icon,
    required this.title,
    required this.subtitle,
  });
}

class BottomPromoBanner extends StatelessWidget {
  final VoidCallback onTap;

  const BottomPromoBanner({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: const LinearGradient(
          colors: [AppColors.orange, AppColors.orangeDark],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ),
      ),
      child: Row(
        children: [
           Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
  'wu_banner_title'.tr(),
  style: TextStyle(
    color: Theme.of(context).colorScheme.onPrimary,
    fontSize: 18,
    fontWeight: FontWeight.w800,
    height: 1.1,
  ),
),
SizedBox(height: 6),
Text(
  'wu_banner_subtitle'.tr(),
  style: TextStyle(
    color: Theme.of(context).colorScheme.onPrimary,
    fontSize: 14,
    height: 1.25,
  ),
),

              ],
            ),
          ),
          const SizedBox(width: 10),
          const Icon(
            Icons.arrow_forward_ios,
            color: Colors.black,
            size: 18,
          ),
        ],
      ),
      ),
    );
  }
}

class FooterNote extends StatelessWidget {
  const FooterNote({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Text(
        'footer_note'.tr(),
        textAlign: TextAlign.center,
        style: TextStyle(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          fontSize: 12,
          letterSpacing: 0.3,
        ),
      ),
    );
  }
}



