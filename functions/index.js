const functions = require("firebase-functions");
const admin = require("firebase-admin");
admin.initializeApp();

// Format plain-text email content
function buildWUReceiveEmail(data, fullName, formattedDate) {
  return `
Hello ${fullName},

We have received your Western Union transaction request.

Transaction Details:
- MTCN Code: ${data.mtcn_code}
- Sender: ${data.sender_name} from ${data.sender_country}
- Amount: ${data.amount.toFixed(2)} XAF
- Receive Method: ${data.receive_method}
- Receiver Phone: ${data.receiver_phone}
- Status: ${data.status}
- Transaction ID: ${data.transactionId}
- Submitted At: ${formattedDate}

You will be notified again when the transaction status changes.

Best regards,
Your App Team
  `;
}

// Trigger email when user submits a Western Union RECEIVE transaction
exports.sendWUReceiveEmail = functions.firestore
  .document("west_union/{txnId}")
  .onCreate(async (snap, context) => {
    const data = snap.data();

    // Only process 'receive' type transactions
    if (data.type !== "receive") return;

    const userId = data.user_id;

    // Get user email and full name from the 'users' collection
    const userSnap = await admin.firestore().collection("users").doc(userId).get();
    const user = userSnap.data();

    if (!user || !user.email) return;

    const fullName = user.fullName || "User";
    const email = user.email;

    const formattedDate = new Date().toLocaleString("en-US");

    const body = buildWUReceiveEmail(data, fullName, formattedDate);

    // Write to 'mail' collection so Firebase Extension sends the email
    await admin.firestore().collection("mail").add({
      to: [email],
      message: {
        subject: "Your Western Union Transaction Receipt",
        text: body,
      },
    });

    console.log(`Email queued to ${email} for WU receive transaction.`);
  });

// Listen to status change

exports.sendWUStatusUpdateEmail = functions.firestore
  .document("west_union/{transactionId}")
  .onUpdate(async (change, context) => {
    const before = change.before.data();
    const after = change.after.data();

    // Check if status actually changed
    if (before.status === after.status) {
      return null;
    }

    // ✅ Only continue if type is "receive"
    if (after.type !== "receive") {
      console.log("⛔ Skipping: type is not 'receive'");
      return null;
    }

    // Only act if status changed to approved or rejected
    const newStatus = after.status;
    if (newStatus !== "approved" && newStatus !== "rejected") {
      return null;
    }

    // Fetch user info from users collection
    const userDoc = await admin.firestore().collection("users").doc(after.user_id).get();
    const userData = userDoc.data();
    const userEmail = userData?.email;
    const userFullName = userData?.fullName || "User";

    // Send email through 'mail' collection
    const mailRef = admin.firestore().collection("mail").doc();
    await mailRef.set({
      to: userEmail,
      message: {
        subject: `WU Transaction ${newStatus.toUpperCase()}`,
        html: `
          <p>Hi <strong>${userFullName}</strong>,</p>
          <p>Your Western Union transaction has been <strong>${newStatus.toUpperCase()}</strong>.</p>
          <p><strong>MTCN:</strong> ${after.mtcn_code}</p>
          <p><strong>Sender:</strong> ${after.sender_name} (${after.sender_country})</p>
          <p><strong>Amount:</strong> ${after.amount} XAF</p>
          <p><strong>Receive Method:</strong> ${after.receive_method}</p>
          <p><strong>Receiver Phone:</strong> ${after.receiver_phone}</p>
          <p><strong>Updated Status:</strong> ${after.status}</p>
          <br/>
          <p>Thank you for using our service!</p>
        `,
      },
    });

    return null;
  });

// westernunionsendpage starts

exports.sendApprovedTransactionEmail = functions.firestore
  .document("west_union/{transactionId}")
  .onUpdate(async (change, context) => {
    const before = change.before.data();
    const after = change.after.data();

    // ✅ Only proceed if status changed to "approved"
    if (before.status === after.status || after.status !== "approved") {
      return null;
    }

    // ✅ Only continue if type is "send"
    if (after.type !== "send") {
      console.log("⛔ Skipping: type is not 'send'");
      return null;
    }

    const userId = after.user_id || after.userId;
    if (!userId) {
      console.log("Western Union send approval email skipped: user_id missing");
      return null;
    }
    const userDoc = await admin.firestore().collection("users").doc(userId).get();
    const userData = userDoc.data();

    if (!userData || !userData.email) {
      console.log("❌ User data or email missing");
      return null;
    }

    const emailHtml = `
      <h2>🎉 Your Western Union Transaction Was Successful</h2>
      <p>Hello ${userData.fullName || userData.fullname || after.user_name || "User"},</p>
      <p>Your transaction of <strong>${after.amount} ${after.currency || "XAF"}</strong> has been approved.</p>
      <p><strong>Transaction ID:</strong> ${after.transactionId || context.params.transactionId}</p>
      <p><strong>Transfer Method:</strong> ${after.payment_method || "-"}</p>
      <p><strong>Status:</strong> ${after.status}</p>
      <p>Thank you for using our service.</p>
    `;

    // ✅ Write to Firestore mail collection to trigger Firebase Extension
    return admin.firestore().collection("mail").add({
      to: userData.email,
      message: {
        subject: "Your Transaction Has Been Successful 🎉",
        html: emailHtml,
      },
    });
  });

    // MTN TO PREPAID starts
exports.sendApprovalEmail = functions.firestore
  .document("mtn_payments/{transactionId}")
  .onUpdate(async (change, context) => {
    const before = change.before.data();
    const after = change.after.data();

    // Only trigger if status changed to "approved"
    if (before.status !== "approved" && after.status === "approved") {
      const transactionId = context.params.transactionId;

      const userEmail = after.userEmail;
      const fullName = after.fullName || "User";
      const card = after.card;
      const rawCardNumber = String(after.cardNumber || "").replace(/\D/g, "");
      const cardNumber = rawCardNumber.length >= 4 ?
        "•••• •••• •••• " + rawCardNumber.slice(-4) : "••••";
      const amount = after.amount;
      const currency = after.currency || "XAF";
      const approvedAt = new Date().toISOString();

      const emailData = {
        to: userEmail,
        message: {
          subject: "Transaction Approved",
          html: `
            <p>Hello ${fullName},</p>
            <p>Your prepaid card transaction <strong>${transactionId}</strong> has been <strong>approved</strong> on ${approvedAt}.</p>

            <h3>Transaction Details</h3>
            <ul>
              <li><strong>Card:</strong> ${card}</li>
              <li><strong>Card Number:</strong> ${cardNumber}</li>
              <li><strong>Amount:</strong> ${amount} ${currency}</li>
              <li><strong>Status:</strong> Approved ✅</li>
            </ul>

            <br>
            <p><em>Thank you for using MY AFRIQUE!</em></p>
          `,
        },
      };

      // Send email via Extensions by writing to `mail` collection
      await admin
        .firestore()
        .collection("mail")
        .add(emailData);
    }
  });

// Secure financial operations: callable functions with server-side PIN and admin authorization.
Object.assign(exports, require("./financial_security")(admin));
Object.assign(exports, require("./bank_accounts")(admin));
Object.assign(exports, require("./wallet_topup")(admin));
Object.assign(exports, require("./kyc_notifications")(admin));
Object.assign(exports, require("./phone_registry"));
