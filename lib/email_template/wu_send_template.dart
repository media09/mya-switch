String westernUnionSendEmailTemplate({
  required String userName,
  required Map<String, dynamic> transactionData,
}) {
  final transactionId = transactionData['transactionId'] ?? '';
  final recipientName = transactionData['recipient_name'] ?? '';
  final recipientCountry = transactionData['recipient_country'] ?? '';
  final recipientCity = transactionData['recipient_city'] ?? '';
  final amount = transactionData['amount'] ?? '';
  final fee = transactionData['fee'] ?? '';
  final total = transactionData['total'] ?? '';
  final phone = transactionData['recipient_phone'] ?? '';
  final email = transactionData['recipient_email'] ?? '';
  final paymentMethod = transactionData['payment_method'] ?? '';
  final status = transactionData['status'] ?? 'pending';
  final date = DateTime.now().toString().split('.')[0];

  return '''
  <html>
  <body>
  <h2>Western Union Transaction Receipt</h2>
  <p>Hello $userName,</p>
  <p>Your Western Union send transaction details:</p>
  <ul>
    <li><b>Transaction ID:</b> $transactionId</li>
    <li><b>Recipient Name:</b> $recipientName</li>
    <li><b>Recipient Country:</b> $recipientCountry</li>
    <li><b>Recipient City:</b> $recipientCity</li>
    <li><b>Amount:</b> ${amount} XAF</li>
    <li><b>Fee:</b> ${fee} XAF</li>
    <li><b>Total Paid:</b> ${total} XAF</li>
    <li><b>Phone:</b> $phone</li>
    <li><b>Email:</b> $email</li>
    <li><b>Payment Method:</b> $paymentMethod</li>
    <li><b>Status:</b> $status</li>
    <li><b>Date:</b> $date</li>
  </ul>
  <p><em>Thank you for using <strong>MY AFRIQUE!</strong></em></p>
  </body>
  </html>
  ''';
}