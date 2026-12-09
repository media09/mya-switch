const crypto = require("crypto");
const {onCall, HttpsError} = require("firebase-functions/v2/https");

const MAX_PIN_ATTEMPTS = 5;
const PIN_LOCK_MS = 15 * 60 * 1000;
const FEE_DOC_ID = "FiUJtTbIkhH9GFbMdssD";

module.exports = (admin) => {
  const db = admin.firestore();
  const callable = (handler) => onCall((request) => handler(request.data || {}, request));
  const scryptAsync = (password, salt) => new Promise((resolve, reject) => {
    crypto.scrypt(password, salt, 64, {N: 16384, r: 8, p: 1, maxmem: 64 * 1024 * 1024},
      (error, derivedKey) => error ? reject(error) : resolve(derivedKey.toString("hex")));
  });

  function requireUser(context) {
    if (!context.auth) {
      throw new HttpsError("unauthenticated", "Sign in is required.");
    }
    return context.auth.uid;
  }

  function requireAdmin(context) {
    const uid = requireUser(context);
    if (context.auth.token.admin !== true) {
      throw new HttpsError("permission-denied", "Administrator access is required.");
    }
    return uid;
  }

  async function pinDigest(salt, pin) {
    return scryptAsync(pin, salt);
  }

  function safeEqualHex(a, b) {
    if (typeof a !== "string" || typeof b !== "string" ||
        !/^[a-f0-9]{128}$/i.test(a) || !/^[a-f0-9]{128}$/i.test(b)) return false;
    return crypto.timingSafeEqual(Buffer.from(a, "hex"), Buffer.from(b, "hex"));
  }

  function validatePin(pin) {
    return typeof pin === "string" && /^\d{4}$/.test(pin);
  }

  function requireRecentAuthentication(context) {
    const authTime = Number(context.auth.token.auth_time || 0) * 1000;
    const age = Date.now() - authTime;
    if (!authTime || age < 0 || age > 10 * 60 * 1000) {
      throw new HttpsError(
        "failed-precondition",
        "Please sign in again before changing your withdrawal PIN."
      );
    }
  }

  function pinRecord(salt, hash) {
    return {
      pin_salt: salt,
      pin_hash: hash,
      pin_version: 2,
      failed_attempts: 0,
      locked_until: 0,
      updated_at: admin.firestore.FieldValue.serverTimestamp(),
    };
  }

  async function storePin(uid, pin) {
    const userRef = db.collection("users").doc(uid);
    const pinRef = userRef.collection("private_security").doc("withdrawal_pin");
    const salt = crypto.randomBytes(16).toString("hex");
    const hash = await pinDigest(salt, pin);

    // Save the new hash and remove any legacy PIN in one atomic operation.
    await db.runTransaction(async (tx) => {
      const user = await tx.get(userRef);
      tx.set(pinRef, pinRecord(salt, hash), {merge: true});
      if (user.exists && user.get("pin") != null) {
        tx.update(userRef, {pin: admin.firestore.FieldValue.delete()});
      }
    });
  }

  async function migrateLegacyPin(uid) {
    const userRef = db.collection("users").doc(uid);
    const pinRef = userRef.collection("private_security").doc("withdrawal_pin");
    const [profile, pinState] = await Promise.all([userRef.get(), pinRef.get()]);
    const legacyPin = profile.exists ? profile.get("pin") : null;
    const hasStoredPin = pinState.exists &&
      typeof pinState.get("pin_hash") === "string" &&
      typeof pinState.get("pin_salt") === "string";

    if (hasStoredPin && legacyPin == null) {
      return {hasPin: true, migrated: false};
    }
    if (typeof legacyPin !== "string" || !validatePin(legacyPin)) {
      return {hasPin: hasStoredPin, migrated: false};
    }

    // Hash outside the transaction, then confirm the legacy value has not changed.
    const salt = crypto.randomBytes(16).toString("hex");
    const hash = await pinDigest(salt, legacyPin);
    return db.runTransaction(async (tx) => {
      const [currentUser, currentPin] = await Promise.all([
        tx.get(userRef),
        tx.get(pinRef),
      ]);
      const currentLegacyPin = currentUser.exists ? currentUser.get("pin") : null;
      const currentHasPin = currentPin.exists &&
        typeof currentPin.get("pin_hash") === "string" &&
        typeof currentPin.get("pin_salt") === "string";

      if (currentHasPin) {
        if (currentLegacyPin != null) {
          tx.update(userRef, {pin: admin.firestore.FieldValue.delete()});
        }
        return {hasPin: true, migrated: false};
      }
      if (currentLegacyPin !== legacyPin) {
        return {hasPin: false, migrated: false};
      }

      tx.set(pinRef, pinRecord(salt, hash), {merge: true});
      tx.update(userRef, {pin: admin.firestore.FieldValue.delete()});
      return {hasPin: true, migrated: true};
    });
  }

  async function verifyPinAndUpdateAttempts(uid, pin) {
    const userRef = db.collection("users").doc(uid);
    const pinRef = userRef.collection("private_security").doc("withdrawal_pin");
    await migrateLegacyPin(uid);
    const pinState = await pinRef.get();
    const salt = pinState.exists ? pinState.get("pin_salt") : null;
    const expected = pinState.exists ? pinState.get("pin_hash") : null;
    if (!salt || !expected) {
      throw new HttpsError("failed-precondition", "No withdrawal PIN is configured.");
    }
    const actual = await pinDigest(salt, pin);
    const matched = safeEqualHex(expected, actual);
    const now = Date.now();
    const attemptState = await db.runTransaction(async (tx) => {
      const state = await tx.get(pinRef);
      // Do not accept a PIN checked against a hash that has since been replaced.
      if (!state.exists || state.get("pin_salt") !== salt ||
          state.get("pin_hash") !== expected) {
        throw new HttpsError("failed-precondition", "The withdrawal PIN changed. Please try again.");
      }

      const lockedUntil = Number(state.get("locked_until") || 0);
      if (lockedUntil > now) return {locked: true, remaining: 0};
      if (matched) {
        tx.set(pinRef, {
          failed_attempts: 0,
          locked_until: 0,
          updated_at: admin.firestore.FieldValue.serverTimestamp(),
        }, {merge: true});
        return {locked: false, remaining: MAX_PIN_ATTEMPTS};
      }

      const attempts = Number(state.get("failed_attempts") || 0) + 1;
      const locked = attempts >= MAX_PIN_ATTEMPTS;
      tx.set(pinRef, {
        failed_attempts: locked ? 0 : attempts,
        locked_until: locked ? now + PIN_LOCK_MS : 0,
        updated_at: admin.firestore.FieldValue.serverTimestamp(),
      }, {merge: true});
      return {locked, remaining: Math.max(0, MAX_PIN_ATTEMPTS - attempts)};
    });
    if (attemptState.locked) {
      throw new HttpsError("resource-exhausted", "PIN temporarily locked for 15 minutes.");
    }
    if (!matched) {
      throw new HttpsError("permission-denied",
        "Incorrect PIN. " + attemptState.remaining + " attempt(s) remaining.");
    }
  }

  const migrateLegacyWithdrawalPin = callable(async (data, context) => {
    const uid = requireUser(context);
    return migrateLegacyPin(uid);
  });

  const getWithdrawalPinStatus = callable(async (data, context) => {
    const uid = requireUser(context);
    const pinRef = db.collection("users").doc(uid)
      .collection("private_security").doc("withdrawal_pin");
    return migrateLegacyPin(uid).then(({hasPin}) => ({hasPin}));
  });

  const setWithdrawalPin = callable(async (data, context) => {
    const uid = requireUser(context);
    requireRecentAuthentication(context);
    const pin = data && data.pin;
    if (!validatePin(pin)) {
      throw new HttpsError("invalid-argument", "PIN must contain exactly four digits.");
    }
    await storePin(uid, pin);
    return {success: true};
  });

  const createWithdrawal = callable(async (data, context) => {
    const uid = requireUser(context);
    const pin = data && data.pin;
    const requestId = data && data.requestId;
    const amount = Number(data && data.amount);
    const phone = String(data && data.phone || "").trim();
    const recipientName = String(data && data.fullName || "").trim();
    const method = String(data && data.method || "");

    if (!validatePin(pin)) throw new HttpsError("invalid-argument", "A valid four-digit PIN is required.");
    if (typeof requestId !== "string" || !/^[A-Za-z0-9_-]{16,100}$/.test(requestId)) {
      throw new HttpsError("invalid-argument", "Invalid withdrawal request reference.");
    }
    if (!Number.isFinite(amount) || amount < 1000 || amount > 100000000) {
      throw new HttpsError("invalid-argument", "Withdrawal amount is invalid.");
    }
    if (!phone || phone.length > 32 || !recipientName || recipientName.length > 120 ||
        !["MoMo", "OM"].includes(method)) {
      throw new HttpsError("invalid-argument", "Withdrawal details are incomplete.");
    }

    await verifyPinAndUpdateAttempts(uid, pin);

    const userRef = db.collection("users").doc(uid);
    const feeRef = db.collection("fees").doc(FEE_DOC_ID);
    const withdrawalRef = db.collection("withdrawals").doc(requestId);
    const result = await db.runTransaction(async (tx) => {
      const existing = await tx.get(withdrawalRef);
      if (existing.exists) {
        const sameRequest = existing.get("user_id") === uid &&
          Number(existing.get("amount")) === amount &&
          String(existing.get("phone") || "") === phone &&
          String(existing.get("full_name") || "") === recipientName &&
          String(existing.get("method") || "") === method;
        if (!sameRequest) {
          throw new HttpsError("already-exists", "This request reference belongs to a different withdrawal.");
        }
        return {withdrawalId: withdrawalRef.id, duplicateRequest: true};
      }
      const userSnap = await tx.get(userRef);
      const feeSnap = await tx.get(feeRef);
      if (!userSnap.exists) throw new HttpsError("failed-precondition", "User profile is missing.");
      const rawFee = feeSnap.exists ? feeSnap.get("fund_local") : null;
      const feePercent = rawFee == null ? NaN : Number(rawFee);
      if (!Number.isFinite(feePercent) || feePercent < 0 || feePercent > 100) {
        throw new HttpsError("failed-precondition", "Withdrawal fee configuration is unavailable.");
      }
      const balance = Number(userSnap.get("account_balance") || 0);
      const fee = amount * feePercent / 100;
      const total = amount + fee;
      if (!Number.isFinite(balance) || balance < total) {
        throw new HttpsError("failed-precondition", "Insufficient wallet balance.");
      }

      const registeredName = String(userSnap.get("fullName") || "");
      const now = admin.firestore.FieldValue.serverTimestamp();
      tx.create(withdrawalRef, {
        withdrawal_id: withdrawalRef.id,
        request_id: requestId,
        user_id: uid,
        phone: phone,
        full_name: recipientName,
        registered_name: registeredName,
        amount: amount,
        fee: fee,
        base_amount: amount,
        total: total,
        currency: "XAF",
        fee_percent: feePercent,
        method: method,
        payment_method: method,
        status: "pending",
        payment_status: "awaiting_manual_payout",
        timestamp: now,
        created_at: now,
        updated_at: now,
        approved_by: null,
        approved_at: null,
        rejected_by: null,
        rejected_at: null,
        rejection_reason: "",
        paid_at: null,
        payment_reference: "",
        credited: false,
        refunded: false,
        refund_reference: "",
      });
      tx.update(userRef, {account_balance: balance - total});
      return {withdrawalId: withdrawalRef.id, duplicateRequest: false};
    });
    return result;
  });

  const listAdminFinancialQueue = callable(async (data, context) => {
    requireAdmin(context);
    const [wuPending, withdrawals] = await Promise.all([
      db.collection("west_union").where("type", "==", "receive").limit(200).get(),
      db.collection("withdrawals").where("status", "in", ["pending", "approved", "processing", "rejected", "failed"]).limit(100).get(),
    ]);
    const wu = {docs: wuPending.docs.filter((doc) => {
      const status = String(doc.get("status") || "").toLowerCase();
      return status === "pending" || (status === "approved" && doc.get("credited") !== true);
    }).slice(0, 50)};
    const withdrawalQueue = {
      docs: withdrawals.docs.filter((doc) =>
        !["rejected", "failed"].includes(doc.get("status")) || doc.get("refunded") !== true
      ).slice(0, 50),
    };
    const queueItem = (doc) => {
      const value = doc.data();
      const timestamp = value.timestamp && typeof value.timestamp.toMillis === "function" ?
        value.timestamp.toMillis() : null;
      return {
        id: doc.id,
        user_id: value.user_id || "",
        status: String(value.status || "pending").toLowerCase(),
        amount: Number(value.payout_amount || value.amount || 0),
        currency: value.payout_currency || value.currency || "XAF",
        timestamp: timestamp,
        mtcn_code: value.mtcn_code || "",
        sender_name: value.sender_name || "",
        sender_country: value.sender_country || "",
        receiver_name: value.receiver_name || value.full_name || value.recipient_name || value.user_name || "",
        receiver_phone: value.receiver_phone || value.phone || "",
        method: value.method || value.payment_method || "",
        fee: Number(value.fee || 0),
        total: Number(value.total || 0),
        credited: value.credited === true,
        refunded: value.refunded === true,
      };
    };
    return {
      westernUnion: wu.docs.map(queueItem),
      withdrawals: withdrawalQueue.docs.map(queueItem),
    };
  });

  const adminVerifyWesternUnionReceive = callable(async (data, context) => {
    const adminUid = requireAdmin(context);
    const transactionId = String(data && data.transactionId || "");
    const decision = String(data && data.decision || "");
    const verificationReference = String(data && data.verificationReference || "").trim();
    const adminNote = String(data && data.adminNote || "").trim();
    const providerVerified = data && data.providerVerified === true;
    if (!transactionId || !["approve", "reject"].includes(decision)) {
      throw new HttpsError("invalid-argument", "Invalid Western Union decision.");
    }
    if (decision === "approve" && (!providerVerified || !verificationReference)) {
      throw new HttpsError("failed-precondition", "Confirm provider MTCN verification and enter its reference before crediting.");
    }

    const wuRef = db.collection("west_union").doc(transactionId);
    await db.runTransaction(async (tx) => {
      const wuSnap = await tx.get(wuRef);
      if (!wuSnap.exists || wuSnap.get("type") !== "receive") {
        throw new HttpsError("not-found", "Western Union receive transaction not found.");
      }
      const status = String(wuSnap.get("status") || "pending").toLowerCase();
      if (status !== "pending" &&
          !(status === "approved" && wuSnap.get("credited") !== true)) {
        if (status === "approved" && wuSnap.get("credited") === true) return;
        throw new HttpsError("failed-precondition", "This transaction has already been processed.");
      }
      if (decision === "reject" && status !== "pending") {
        throw new HttpsError("failed-precondition", "An approved Western Union request cannot be rejected through reconciliation.");
      }
      const uid = String(wuSnap.get("user_id") || "");
      if (!uid) throw new HttpsError("failed-precondition", "Transaction has no user owner.");
      const userRef = db.collection("users").doc(uid);
      const userSnap = await tx.get(userRef);
      if (!userSnap.exists) throw new HttpsError("not-found", "Recipient wallet was not found.");

      if (decision === "reject") {
        tx.update(wuRef, {
          status: "rejected",
          verification_status: "rejected",
          verified_by: adminUid,
          verified_at: admin.firestore.FieldValue.serverTimestamp(),
          admin_note: adminNote,
          updated_at: admin.firestore.FieldValue.serverTimestamp(),
        });
        return;
      }

      if (wuSnap.get("credited") === true) {
        throw new HttpsError("already-exists", "Wallet credit has already been applied.");
      }
      const mtcn = String(wuSnap.get("mtcn_code") || "");
      if (!/^\d{15}$/.test(mtcn)) {
        throw new HttpsError("failed-precondition", "MTCN must contain exactly 15 digits.");
      }
      const duplicateQuery = db.collection("west_union").where("mtcn_code", "==", mtcn).limit(2);
      const duplicates = await tx.get(duplicateQuery);
      if (duplicates.docs.some((doc) => doc.id !== transactionId)) {
        throw new HttpsError("already-exists", "This MTCN is already attached to another transaction.");
      }
      const amount = Number(wuSnap.get("payout_amount") || wuSnap.get("amount"));
      if (!Number.isFinite(amount) || amount <= 0) {
        throw new HttpsError("failed-precondition", "Western Union payout amount is invalid.");
      }
      const balance = Number(userSnap.get("account_balance") || 0);
      if (!Number.isFinite(balance)) {
        throw new HttpsError("failed-precondition", "Recipient wallet balance is invalid.");
      }
      tx.update(userRef, {account_balance: balance + amount});
      tx.update(wuRef, {
        status: "approved",
        verification_status: "verified",
        payment_status: "credited",
        credited: true,
        credited_at: admin.firestore.FieldValue.serverTimestamp(),
        verified_by: adminUid,
        verified_at: admin.firestore.FieldValue.serverTimestamp(),
        verification_reference: verificationReference,
        admin_note: adminNote,
        updated_at: admin.firestore.FieldValue.serverTimestamp(),
      });
    });
    return {success: true};
  });

  const adminProcessWithdrawal = callable(async (data, context) => {
    const adminUid = requireAdmin(context);
    const withdrawalId = String(data && data.withdrawalId || "");
    const nextStatus = String(data && data.status || "");
    const paymentReference = String(data && data.paymentReference || "").trim();
    const rejectionReason = String(data && data.rejectionReason || "").trim();
    const allowed = ["approved", "processing", "paid", "rejected", "failed"];
    if (!withdrawalId || !allowed.includes(nextStatus)) {
      throw new HttpsError("invalid-argument", "Invalid withdrawal update.");
    }
    if (nextStatus === "paid" && !paymentReference) {
      throw new HttpsError("invalid-argument", "A payout reference is required to mark a withdrawal as paid.");
    }
    const withdrawalRef = db.collection("withdrawals").doc(withdrawalId);
    await db.runTransaction(async (tx) => {
      const withdrawalSnap = await tx.get(withdrawalRef);
      if (!withdrawalSnap.exists) throw new HttpsError("not-found", "Withdrawal not found.");
      const current = String(withdrawalSnap.get("status") || "pending");
      const uid = String(withdrawalSnap.get("user_id") || "");
      if (!uid) throw new HttpsError("failed-precondition", "Withdrawal has no owner.");
      const refundReconciliation = current === nextStatus &&
        ["rejected", "failed"].includes(current) && withdrawalSnap.get("refunded") !== true;
      if (current === nextStatus && !refundReconciliation) return;
      const transitions = {
        pending: ["approved", "processing", "rejected", "failed"],
        approved: ["processing", "paid", "failed"],
        processing: ["paid", "failed"],
      };
      if (!refundReconciliation && !(transitions[current] || []).includes(nextStatus)) {
        throw new HttpsError("failed-precondition", "Invalid withdrawal status transition.");
      }
      const userRef = db.collection("users").doc(uid);
      const userSnap = await tx.get(userRef);
      if (!userSnap.exists) throw new HttpsError("not-found", "Withdrawal wallet owner not found.");

      const update = {
        status: nextStatus,
        updated_at: admin.firestore.FieldValue.serverTimestamp(),
        last_admin_action_by: adminUid,
      };
      if (nextStatus === "approved") update.approved_by = adminUid;
      if (nextStatus === "approved") update.approved_at = admin.firestore.FieldValue.serverTimestamp();
      if (nextStatus === "rejected") {
        update.rejected_by = adminUid;
        update.rejected_at = admin.firestore.FieldValue.serverTimestamp();
        update.rejection_reason = rejectionReason;
      }
      if (nextStatus === "failed") {
        update.failure_reason = rejectionReason;
        update.failed_at = admin.firestore.FieldValue.serverTimestamp();
      }
      if (nextStatus === "paid") {
        update.paid_at = admin.firestore.FieldValue.serverTimestamp();
        update.payment_reference = paymentReference;
        update.payment_status = "paid";
      }
      if (nextStatus === "processing") update.processing_at = admin.firestore.FieldValue.serverTimestamp();

      if (nextStatus === "rejected" || nextStatus === "failed") {
        if (withdrawalSnap.get("refunded") === true) {
          throw new HttpsError("already-exists", "This withdrawal has already been refunded.");
        }
        const total = Number(withdrawalSnap.get("total") ||
          (Number(withdrawalSnap.get("amount") || 0) + Number(withdrawalSnap.get("fee") || 0)));
        if (!Number.isFinite(total) || total <= 0) {
          throw new HttpsError("failed-precondition", "Withdrawal refund amount is invalid.");
        }
        const balance = Number(userSnap.get("account_balance") || 0);
        if (!Number.isFinite(balance)) {
          throw new HttpsError("failed-precondition", "Withdrawal wallet balance is invalid.");
        }
        tx.update(userRef, {account_balance: balance + total});
        update.refunded = true;
        update.refunded_at = admin.firestore.FieldValue.serverTimestamp();
        update.refund_reference = "withdrawal-refund-" + withdrawalId;
        update.payment_status = "refunded";
        update.refund_reason = rejectionReason;
      }
      tx.update(withdrawalRef, update);
    });
    return {success: true};
  });

  return {
    migrateLegacyWithdrawalPin,
    getWithdrawalPinStatus,
    setWithdrawalPin,
    createWithdrawal,
    listAdminFinancialQueue,
    adminVerifyWesternUnionReceive,
    adminProcessWithdrawal,
  };
};
