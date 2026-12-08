import 'package:cloud_firestore/cloud_firestore.dart';

Future<void> sendMtnPaymentEmail({
  required String userId,
  required String? userEmail,
  required String fullName,
  required card,
  required String cardNumber,
  required double amount,
  required double fee,
  required double total,
  required String transactionId,
  required String paymentMethod,
  required String phone,
  required String currency,
  required DateTime timestamp,
}) async {
  if (userEmail == null || userEmail.isEmpty) return;

  final formattedDate = timestamp.toUtc().toIso8601String();

  final emailData = {
    "to": userEmail,
    "message": {
      "subject": "Prepaid Card Payment Submitted",
      "html": """
        <p>Hello $fullName,</p>
        <p>Your prepaid card transaction has been successfully submitted. Here are the details:</p>

        <ul>
          <li><strong>Transaction ID:</strong> $transactionId</li>
          <li><strong>Date:</strong> $formattedDate</li>
          <li><strong>Payment Method:</strong> $paymentMethod</li>
          <li><strong>Phone:</strong> $phone</li>
          <li><strong>Currency:</strong> $currency</li>
        </ul>

        <h3>Card Details</h3>
        <ul>
          <li><strong>Card Type:</strong> $card</li>
          <li><strong>Card Number:</strong> $cardNumber</li>
        </ul>

        <h3>Payment Summary</h3>
        <ul>
          <li><strong>Amount:</strong> ${amount.toStringAsFixed(0)} $currency</li>
          <li><strong>Fee:</strong> ${fee.toStringAsFixed(0)} $currency</li>
          <li><strong>Total:</strong> ${total.toStringAsFixed(0)} $currency</li>
          <li><strong>Status:</strong>Pending</li>
        </ul>


        <br>
        <p><em>Thank you for using MY AFRIQUE!</em></p>
      """,
    },
  };

  await FirebaseFirestore.instance.collection("mail").add(emailData); // ✅ this is the right collection
}
