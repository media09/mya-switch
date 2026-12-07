// lib/widgets/terms_link_widget.dart
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:easy_localization/easy_localization.dart';

class TermsLinkWidget extends StatelessWidget {
  const TermsLinkWidget({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: RichText(
        textAlign: TextAlign.center,
        text: TextSpan(
          style: TextStyle(
            color: Theme.of(context).colorScheme.primary,
            fontSize: 14,
          ),
          children: [
            TextSpan(text: tr('agree_terms_start')),
            WidgetSpan(
              child: GestureDetector(
                onTap: () async {
                  final url = Uri.parse('https://myaswitch.myafrique.org/MYA_SWITCH_Termes_Conditions.html');
                  try {
                    print('Trying to launch URL: $url');
                    if (await canLaunchUrl(url)) {
                      print('Can launch URL, launching...');
                      final success = await launchUrl(url, mode: LaunchMode.externalApplication);
                      print('Launch result: $success');
                      if (!success) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(tr('could_not_open_terms'))),
                        );
                      }
                    } else {
                      print('Cannot launch URL');
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(tr('could_not_open_terms'))),
                      );
                    }
                  } catch (e, stack) {
                    print('URL launch error: $e');
                    print(stack);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(tr('could_not_open_terms'))),
                    );
                  }
                },
                child: Text(
                  tr('agree_terms_link'),
                  style: TextStyle(
                    decoration: TextDecoration.underline,
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
            TextSpan(text: tr('agree_terms_end')),
          ],
        ),
      ),
    );
  }
}
