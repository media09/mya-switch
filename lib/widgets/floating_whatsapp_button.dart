import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

class FloatingWhatsappButton extends StatelessWidget {
  const FloatingWhatsappButton({super.key});

  void _launchWhatsApp(BuildContext context) async {
    const phoneNumber = '+237695027805';
    final url = Uri.parse('https://wa.me/$phoneNumber');

    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open WhatsApp')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Positioned(
      bottom: 10,
      right: 20,
      child: SizedBox(
        width: 60,
        height: 60,
        child: FloatingActionButton(
          heroTag: "whatsapp_button",
          backgroundColor: Colors.orange,
          onPressed: () => _launchWhatsApp(context),
          child: const FaIcon(FontAwesomeIcons.whatsapp, color: Colors.white, size: 20),
        ),
      ),
    );
  }
}
