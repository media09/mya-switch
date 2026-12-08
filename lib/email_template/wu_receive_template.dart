import 'package:cloud_firestore/cloud_firestore.dart';

Future<void> sendWesternUnionReceiveEmail({
  required String userEmail,
  required String userName,
  required Map<String, dynamic> transactionData,
}) async {
  final status = transactionData['status'] ?? 'pending';
  final amount = transactionData['amount'];
  final mtcn = transactionData['mtcn_code'];
  final sender = transactionData['sender_name'];
  final country = transactionData['sender_country'];
  final phone = transactionData['receiver_phone'];
  final method = transactionData['receive_method'];

  final htmlContent = """
    <div style="font-family: Arial, sans-serif; line-height: 1.6;">
      <h2>Western Union Transaction Receipt</h2>
      <p><strong>Hi $userName,</strong></p>
      <p>This is a receipt for your Western Union receive transaction.</p>
      <ul>
        <li><strong>Status:</strong> $status</li>
        <li><strong>Amount:</strong> $amount XAF</li>
        <li><strong>MTCN Code:</strong> $mtcn</li>
        <li><strong>Sender:</strong> $sender</li>
        <li><strong>Country:</strong> $country</li>
        <li><strong>Phone:</strong> $phone</li>
        <li><strong>Receive Method:</strong> $method</li>
      </ul>
      <p><em>Thank you for using <strong>MY AFRIQUE!</strong></em></p>
    </div>
  """;

  await FirebaseFirestore.instance.collection('mail').add({
    'to': userEmail,
    'message': {
      'subject': 'Western Union Transaction - $status',
      'html': htmlContent,
    },
  });
}
