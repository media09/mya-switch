const {onCall, HttpsError} = require("firebase-functions/v2/https");
const {FieldValue} = require("firebase-admin/firestore");

module.exports = (admin) => {
  const db = admin.firestore();
  const call = (fn) => onCall((request) => fn(request.data || {}, request));
  const uidOf = (request) => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Sign in is required.");
    return request.auth.uid;
  };
  const adminOf = (request) => {
    const uid = uidOf(request);
    if (request.auth.token.admin !== true) {
      throw new HttpsError("permission-denied", "Administrator access is required.");
    }
    return uid;
  };
  const clean = (v, max) => String(v || "").trim().slice(0, max);

  const addBankAccount = call(async (data, request) => {
    const uid = uidOf(request);
    const bankName = clean(data.bankName, 80);
    const accountNumber = clean(data.accountNumber, 40).replace(/\s/g, "");
    const accountHolderName = clean(data.accountHolderName, 120);
    const phoneNumber = clean(data.phoneNumber, 32);
    if (!["ACCESS BANK", "UBA BANK"].includes(bankName) ||
        !/^[A-Za-z0-9-]{4,40}$/.test(accountNumber) ||
        !accountHolderName || !/^\+?[0-9]{8,16}$/.test(phoneNumber)) {
      throw new HttpsError("invalid-argument", "Bank account details are invalid.");
    }
    const ref = db.collection("users").doc(uid).collection("bank_accounts").doc();
    await db.runTransaction(async (tx) => {
      const existing = await tx.get(db.collection("users").doc(uid).collection("bank_accounts"));
      if (existing.size >= 5) throw new HttpsError("resource-exhausted", "You can register up to five bank accounts.");
      tx.create(ref, {
        user_id: uid, bank_name: bankName, account_number: accountNumber,
        account_holder_name: accountHolderName, phone_number: phoneNumber,
        status: "pending", created_at: FieldValue.serverTimestamp(),
        reviewed_at: null, reviewed_by: null, rejection_reason: null,
      });
    });
    return {success: true, accountId: ref.id, status: "pending"};
  });

  const listMyBankAccounts = call(async (_data, request) => {
    const uid = uidOf(request);
    const snap = await db.collection("users").doc(uid).collection("bank_accounts")
      .orderBy("created_at", "desc").get();
    return {accounts: snap.docs.map((d) => ({id: d.id, ...d.data(),
      account_number: "••••" + String(d.get("account_number") || "").slice(-4)}))};
  });

  const deleteMyBankAccount = call(async (data, request) => {
    const uid = uidOf(request);
    const accountId = clean(data.accountId, 128);
    if (!accountId) throw new HttpsError("invalid-argument", "Account ID is required.");
    const ref = db.collection("users").doc(uid).collection("bank_accounts").doc(accountId);
    await db.runTransaction(async (tx) => {
      const snap = await tx.get(ref);
      if (!snap.exists) throw new HttpsError("not-found", "Bank account not found.");
      tx.delete(ref);
    });
    return {success: true};
  });

  const listAdminBankAccounts = call(async (_data, request) => {
    adminOf(request);
    const snap = await db.collectionGroup("bank_accounts").orderBy("created_at", "desc").limit(200).get();
    return {accounts: snap.docs.map((d) => ({id: d.id, user_id: d.ref.parent.parent.id, ...d.data()}))};
  });

  const reviewBankAccount = call(async (data, request) => {
    const adminUid = adminOf(request);
    const uid = clean(data.userId, 128);
    const accountId = clean(data.accountId, 128);
    const status = clean(data.status, 20).toLowerCase();
    const reason = clean(data.rejectionReason, 500);
    if (!uid || !accountId || !["approved", "rejected"].includes(status) ||
        (status === "rejected" && !reason)) {
      throw new HttpsError("invalid-argument", "Review details are invalid.");
    }
    const ref = db.collection("users").doc(uid).collection("bank_accounts").doc(accountId);
    await db.runTransaction(async (tx) => {
      const snap = await tx.get(ref);
      if (!snap.exists) throw new HttpsError("not-found", "Bank account not found.");
      if (String(snap.get("status")) !== "pending") {
        throw new HttpsError("failed-precondition", "Only pending accounts can be reviewed.");
      }
      tx.update(ref, {
        status, reviewed_at: FieldValue.serverTimestamp(), reviewed_by: adminUid,
        rejection_reason: status === "rejected" ? reason : null,
      });
    });
    return {success: true, status};
  });

  return {addBankAccount, listMyBankAccounts, deleteMyBankAccount,
    listAdminBankAccounts, reviewBankAccount};
};
