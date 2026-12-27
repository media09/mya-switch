import 'package:flutter/material.dart';

Future<void> showAnimatedFeedbackDialog({
  required BuildContext context,
  required bool success,
  required String message,
  String buttonLabel = 'OK',
  String? title,
  VoidCallback? onAction,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierLabel: success ? 'Success' : 'Error',
    barrierColor: Colors.black.withOpacity(0.68),
    transitionDuration: const Duration(milliseconds: 360),
    pageBuilder: (dialogContext, animation, secondaryAnimation) => Center(
      child: Material(
        type: MaterialType.transparency,
        child: AlertDialog(
          backgroundColor: Theme.of(dialogContext).colorScheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: BorderSide(color: success ? Colors.greenAccent.withOpacity(0.35) : Colors.redAccent.withOpacity(0.35)),
          ),
          title: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0.45, end: 1),
                duration: const Duration(milliseconds: 520),
                curve: Curves.elasticOut,
                builder: (context, scale, child) => Transform.scale(scale: scale, child: child),
                child: Icon(
                  success ? Icons.check_circle_rounded : Icons.error_rounded,
                  color: success ? Colors.greenAccent : Colors.redAccent,
                  size: 68,
                ),
              ),
              if (title != null && title.trim().isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: success ? Colors.greenAccent : Colors.redAccent,
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                  ),
                ),
              ],
            ],
          ),
          content: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: Theme.of(dialogContext).colorScheme.onSurfaceVariant, fontWeight: FontWeight.w500, fontSize: 15, height: 1.45),
            ),
          ),
          actionsAlignment: MainAxisAlignment.center,
          actions: [
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: success ? Colors.green : Colors.redAccent,
                foregroundColor: Theme.of(dialogContext).colorScheme.onPrimary,
                padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: () { Navigator.of(dialogContext, rootNavigator: true).pop(); onAction?.call(); },
              child: Text(buttonLabel),
            ),
          ],
        ),
      ),
    ),
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutBack);
      return FadeTransition(opacity: animation, child: ScaleTransition(scale: curved, child: child));
    },
  );
}
