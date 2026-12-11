const {onDocumentWritten} = require("firebase-functions/v2/firestore");
const crypto = require("crypto");

const escapeHtml = (value) => String(value ?? "")
  .replace(/&/g, "&amp;")
  .replace(/</g, "&lt;")
  .replace(/>/g, "&gt;")
  .replace(/"/g, "&quot;")
  .replace(/'/g, "&#39;");

const normalizeStatus = (value) => String(value ?? "").trim().toLowerCase();

module.exports = (admin) => {
  const db = admin.firestore();

  // One Gen 2 Firestore trigger handles submission receipts and final KYC decisions.
  // Keep this function on Gen 2: the existing deployed notify_kyc is already Gen 2.
  // Deterministic mail document IDs make delivery idempotent if Firebase retries
  // the same Firestore event. The existing "mail" collection/extension is reused.
  const notifyKyc = onDocumentWritten(
    "kyc_submissions/{submissionId}",
    async (event) => {
      const beforeSnapshot = event.data?.before;
      const afterSnapshot = event.data?.after;
      if (!afterSnapshot?.exists) return null;

      const after = afterSnapshot.data() || {};
      const before = beforeSnapshot?.exists ? beforeSnapshot.data() || {} : null;
      const status = normalizeStatus(after.kycstatus);

      let eventType;
      if (!before && status === "pending") {
        eventType = "submitted";
      } else if (before) {
        const previousStatus = normalizeStatus(before.kycstatus);
        if (previousStatus === status) return null;
        if (status === "approved" || status === "rejected") {
          eventType = status;
        } else {
          return null;
        }
      } else {
        return null;
      }

      const userId = String(after.user_id || "").trim();
      if (!userId) {
        console.warn("KYC notification skipped: submission has no user_id.");
        return null;
      }

      const userSnapshot = await db.collection("users").doc(userId).get();
      const user = userSnapshot.exists ? userSnapshot.data() || {} : {};
      let email = String(user.email || "").trim();

      if (!email) {
        try {
          const authUser = await admin.auth().getUser(userId);
          email = String(authUser.email || "").trim();
        } catch (error) {
          console.warn("KYC notification skipped: user email unavailable.", {
            userId,
            code: error.code,
          });
          return null;
        }
      }

      if (!email) {
        console.warn("KYC notification skipped: user has no email.", {userId});
        return null;
      }

      const name = String(
        after.fullName || user.fullName || user.fullname || "MYA Switch user"
      ).trim();

      const messages = {
        submitted: {
          subject: "MYA Switch - KYC documents received",
          title: "KYC documents received",
          body: "We have received your identity verification documents. Your application is now pending review. We will notify you when a decision is made.",
        },
        approved: {
          subject: "MYA Switch - Identity verification approved",
          title: "Identity verification approved",
          body: "Your identity verification has been approved. You can now continue using the services available to verified accounts.",
        },
        rejected: {
          subject: "MYA Switch - Identity verification requires attention",
          title: "Identity verification not approved",
          body: "Your identity verification was not approved. Please open MYA Switch to review your KYC status and submit corrected documents if the app allows it.",
        },
      };
      const message = messages[eventType];

      // The same event can be delivered more than once. A stable ID prevents
      // duplicate emails without adding fields or collections to the app data.
      const idempotencyKey = crypto
        .createHash("sha256")
        .update(`${event.params.submissionId}:${eventType}`)
        .digest("hex");
      const mailRef = db.collection("mail").doc(`kyc_${idempotencyKey}`);

      try {
        await mailRef.create({
          to: [email],
          message: {
            subject: message.subject,
            text: `Hello ${name},\\n\\n${message.body}\\n\\nMYA Switch`,
            html: `<p>Hello <strong>${escapeHtml(name)}</strong>,</p><h2>${message.title}</h2><p>${message.body}</p><p>MYA Switch</p>`,
          },
        });
        console.info("KYC email queued.", {
          submissionId: event.params.submissionId,
          eventType,
        });
      } catch (error) {
        if (error.code === 6 || error.code === "already-exists") {
          console.info("Duplicate KYC notification ignored.", {
            submissionId: event.params.submissionId,
            eventType,
          });
          return null;
        }
        throw error;
      }

      return null;
    }
  );

  return {notify_kyc: notifyKyc};
};
