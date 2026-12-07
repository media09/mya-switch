import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';

class AccountPage extends StatefulWidget {
  @override
  _AccountPageState createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  String name = "Eric Soglo";
  String email = "myafrique5@gmail.com";
  String phone = "+33 7 45 59 07 25";
  String password = "********";

  void _showEditDialog(BuildContext context, String title, String initialValue, Function(String) onSave) {
    TextEditingController controller = TextEditingController(text: initialValue);

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        title: Text("${tr('edit')} $title", style: const TextStyle(color: Colors.white)),
        content: TextField(
          controller: controller,
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(
            labelText: title,
            labelStyle: const TextStyle(color: Colors.white70),
            focusedBorder: UnderlineInputBorder(
              borderSide: BorderSide(color: Theme.of(context).colorScheme.primary),
            ),
          ),
        ),
        actions: [
          TextButton(
            child: Text(tr('cancel'), style: TextStyle(color: Theme.of(context).colorScheme.primary)),
            onPressed: () => Navigator.pop(context),
          ),
          TextButton(
            child: Text(tr('save'), style: TextStyle(color: Theme.of(context).colorScheme.primary)),
            onPressed: () {
              onSave(controller.text.trim());
              Navigator.pop(context);
            },
          ),
        ],
      ),
    );
  }

  Widget _sectionHeader(String title) {
    return Container(
      width: double.infinity,
      color: const Color(0xFF1E1E1E),
      padding: const EdgeInsets.all(16),
      child: Text(
        title,
        style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
      ),
    );
  }

  Widget _editableItem(String label, String value, Function(String) onSave) {
    return ListTile(
      tileColor: const Color(0xFF121212),
      title: Text(label, style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
      subtitle: Text(value, style: const TextStyle(color: Colors.white70)),
      trailing: TextButton(
        onPressed: () => _showEditDialog(context, label, value, onSave),
        child: Text(tr('edit'), style: TextStyle(color: Theme.of(context).colorScheme.primary)),
      ),
    );
  }

  Widget _actionItem(String label, String subtext, String actionText, VoidCallback onTap) {
    return ListTile(
      tileColor: const Color(0xFF121212),
      title: Text(label, style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
      subtitle: Text(subtext, style: const TextStyle(color: Colors.white70)),
      trailing: TextButton(
        onPressed: onTap,
        child: Text(actionText, style: TextStyle(color: Theme.of(context).colorScheme.primary)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      appBar: AppBar(
        leading: BackButton(color: Theme.of(context).colorScheme.tertiary),
        title: Text(tr('account'), style: TextStyle(color: Theme.of(context).colorScheme.tertiary)),
        backgroundColor: Theme.of(context).colorScheme.primary,
        foregroundColor: Colors.white,
      ),
      body: ListView(
        children: [
          _sectionHeader(tr('personal_information')),
          _editableItem(tr('name'), name, (val) => setState(() => name = val)),

          _sectionHeader(tr('account_information')),
          _editableItem(tr('email_address'), email, (val) => setState(() => email = val)),
          _editableItem(tr('change_password'), password, (val) => setState(() => password = val)),
          _editableItem(tr('mobile_number'), phone, (val) => setState(() => phone = val)),

          _sectionHeader(tr('more')),
          _actionItem(
            tr('transfer_history'),
            "${tr('email_transfer_history_to')} $email",
            tr('send'),
            () {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text("${tr('transfer_history_sent_to')} $email")),
              );
            },
          ),

          const Divider(color: Colors.white24),

          ListTile(
            tileColor: const Color(0xFF121212),
            title: Text(
              tr('logout'),
              style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold),
            ),
            subtitle: Text(tr('logout_of_app'), style: const TextStyle(color: Colors.white70)),
            onTap: () {
              // Handle logout
            },
          ),
        ],
      ),
    );
  }
}
