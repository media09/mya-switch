import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

class LegalInformationPage extends StatelessWidget {
  final bool showPrivacy;
  const LegalInformationPage({super.key, required this.showPrivacy});

  @override
  Widget build(BuildContext context) {
    final title = showPrivacy ? 'privacy_policy_title'.tr() : 'terms_and_conditions_title'.tr();
    final sections = showPrivacy
      ? <(String, String)>[
          ('privacy_section1_title'.tr(), 'privacy_section1_content'.tr()),
          ('privacy_section2_title'.tr(), 'privacy_section2_content'.tr()),
          ('privacy_section3_title'.tr(), 'privacy_section3_content'.tr()),
          ('privacy_section4_title'.tr(), 'privacy_section4_content'.tr()),
          ('privacy_section5_title'.tr(), 'privacy_section5_content'.tr()),
          ('privacy_section6_title'.tr(), 'privacy_section6_content'.tr()),
        ]
      : <(String, String)>[
          ('terms_section1_title'.tr(), 'terms_section1_content'.tr()),
          ('terms_section2_title'.tr(), 'terms_section2_content'.tr()),
          ('terms_section3_title'.tr(), 'terms_section3_content'.tr()),
          ('terms_section4_title'.tr(), 'terms_section4_content'.tr()),
          ('terms_section5_title'.tr(), 'terms_section5_content'.tr()),
          ('terms_section6_title'.tr(), 'terms_section6_content'.tr()),
          ('terms_section7_title'.tr(), 'terms_section7_content'.tr()),
        ];
    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0A),
      appBar: AppBar(backgroundColor: Colors.orange, foregroundColor: Colors.black, title: Text(title)),
      body: ListView(padding: const EdgeInsets.all(18), children: [
        Text(title, style: const TextStyle(color: Colors.orange, fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 18),
        for (final section in sections) ...[
          Text(section.$1, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
          const SizedBox(height: 7),
          Text(section.$2, style: const TextStyle(color: Colors.white70, height: 1.5)),
          const SizedBox(height: 18),
        ],
        Text('contact_content'.tr(), style: const TextStyle(color: Colors.white60, height: 1.5)),
      ]),
    );
  }
}
