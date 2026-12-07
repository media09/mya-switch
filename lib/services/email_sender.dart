import 'dart:convert';
import 'package:http/http.dart' as http;

Future<void> sendEmail({
  required String to,
  required String subject,
  required String htmlContent,
}) async {
  // Replace with your backend URL for sending emails (e.g. Firebase Function or other)
  final url = Uri.parse('https://your-cloud-function-url/sendEmail');

  final response = await http.post(
    url,
    headers: {'Content-Type': 'application/json'},
    body: jsonEncode({
      'to': to,
      'subject': subject,
      'html': htmlContent,
    }),
  );

  if (response.statusCode != 200) {
    throw Exception('Failed to send email');
  }
}