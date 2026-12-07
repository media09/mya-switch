import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';


class TermsAndConditionsPage extends StatelessWidget {
  const TermsAndConditionsPage({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final primaryColor = Theme.of(context).colorScheme.primary;
    return Scaffold(
      appBar: AppBar(
        title: Text('terms_and_conditions_title'.tr()),
        backgroundColor: primaryColor,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Main Title
            Text(
              'terms_and_conditions_heading'.tr(),
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: primaryColor,
                  ),
            ),
            const SizedBox(height: 8),
            Text(
              'terms_last_updated'.tr(),
            ),

            const SizedBox(height: 16),
            Text('terms_welcome'.tr()),

            _sectionTitle('terms_section1_title'.tr()),
            _sectionText('terms_section1_content'.tr()),

            _sectionTitle('terms_section2_title'.tr()),
            _sectionText('terms_section2_content'.tr()),

            _sectionTitle('terms_section3_title'.tr()),
            _sectionText('terms_section3_content'.tr()),

            _sectionTitle('terms_section4_title'.tr()),
            _sectionText('terms_section4_content'.tr()),

            _sectionTitle('terms_section5_title'.tr()),
            _sectionText('terms_section5_content'.tr()),

            _sectionTitle('terms_section6_title'.tr()),
            _sectionText('terms_section6_content'.tr()),

            _sectionTitle('terms_section7_title'.tr()),
            _sectionText('terms_section7_content'.tr()),

            _sectionTitle('privacy_policy_title'.tr()),
            _sectionSubTitle('privacy_section1_title'.tr()),
            _sectionText('privacy_section1_content'.tr()),

            _sectionSubTitle('privacy_section2_title'.tr()),
            _sectionText('privacy_section2_content'.tr()),

            _sectionSubTitle('privacy_section3_title'.tr()),
            _sectionText('privacy_section3_content'.tr()),

            _sectionSubTitle('privacy_section4_title'.tr()),
            _sectionText('privacy_section4_content'.tr()),

            _sectionSubTitle('privacy_section5_title'.tr()),
            _sectionText('privacy_section5_content'.tr()),

            _sectionSubTitle('privacy_section6_title'.tr()),
            _sectionText('privacy_section6_content'.tr()),

            _sectionTitle('acceptance_title'.tr()),
            _sectionText('acceptance_content'.tr()),

            _sectionTitle('contact_title'.tr()),
            _sectionText('contact_content'.tr()),
          ],
        ),
      ),
    );
  }

  Widget _sectionTitle(String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 4),
      child: Text(
        text,
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
      ),
    );
  }

  Widget _sectionSubTitle(String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 2),
      child: Text(
        text,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    );
  }

  Widget _sectionText(String text) {
    return Text(
      text,
      style: const TextStyle(fontSize: 14),
    );
  }
}
