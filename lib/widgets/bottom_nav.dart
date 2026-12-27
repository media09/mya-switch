import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:mya_switch/theme.dart';

class BottomNavBar extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;

  const BottomNavBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
  });

  static const Color mtnYellow = MyaColors.brand;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          border: Border(top: BorderSide(color: theme.dividerColor.withOpacity(.8))),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(dark ? .18 : .045),
              blurRadius: 18,
              offset: const Offset(0, -5),
            ),
          ],
        ),
        child: SizedBox(
          height: 70,
          child: Row(
            children: [
              Expanded(child: _item(context, icon: Icons.home_rounded, label: 'home'.tr(), index: 0)),
              Expanded(child: _item(context, icon: Icons.swap_horiz_rounded, label: 'exchange'.tr(), index: 1)),
              const SizedBox(width: 68),
              Expanded(child: _item(context, icon: Icons.account_balance_rounded, label: 'BANK'.tr(), index: 3)),
              Expanded(child: _item(context, icon: Icons.person_outline_rounded, label: 'profile'.tr(), index: 4)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _item(
    BuildContext context, {
    required IconData icon,
    required String label,
    required int index,
  }) {
    final theme = Theme.of(context);
    final selected = currentIndex == index;
    final active = theme.colorScheme.primary;
    final inactive = theme.colorScheme.onSurfaceVariant;

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        onTap: () => onTap(index),
        borderRadius: BorderRadius.circular(14),
        child: SizedBox.expand(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                decoration: BoxDecoration(
                  color: selected ? active.withOpacity(.14) : Colors.transparent,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, size: 22, color: selected ? active : inactive),
              ),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: selected ? active : inactive,
                  fontSize: 10.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
