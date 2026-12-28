const crypto = require("crypto");
const {FieldValue} = require("firebase-admin/firestore");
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
      updated_at: FieldValue.serverTimestamp(),
    };
  }

  async function storePin(uid, pin) {
    const userRef = db.collection("users").doc(uid);
    const pinRef = userRef.collection("private_security").doc("withdrawal_pin");
    const salt = crypto.randomBytes(16).toString("hex");
    const hash = await scryptAsync(pin, salt);

    // Save the new hash and remove any legacy PIN in one atomic operation.
    await db.runTransaction(async (tx) => {
      const user = await tx.get(userRef);
      tx.set(pinRef, pinRecord(salt, hash), {merge: true});
      if (user.exists && user.get("pin") != null) {
        tx.update(userRef, {pin: FieldValue.delete()});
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
    const hash = await scryptAsync(legacyPin, salt);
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
          tx.update(userRef, {pin: FieldValue.delete()});
        }
        return {hasPin: true, migrated: false};
      }
      if (currentLegacyPin !== legacyPin) {
        return {hasPin: false, migrated: false};
      }

      tx.set(pinRef, pinRecord(salt, hash), {merge: true});
      tx.update(userRef, {pin: FieldValue.delete()});
      return {hasPin: true, migrated: true};
    });
  }

  async function verifyPinAndUpdateAttempts(uid, pin) {
    const pinRef = db.collection("users").doc(uid)
      .collection("private_security").doc("withdrawal_pin");
    await migrateLegacyPin(uid);
    const pinState = await pinRef.get();
    const salt = pinState.exists ? pinState.get("pin_salt") : null;
    const expected = pinState.exists ? pinState.get("pin_hash") : null;
    if (!salt || !expected) {
      throw new HttpsError("failed-precondition", "No withdrawal PIN is configured.");
    }
    const actual = await scryptAsync(pin, salt);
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
          updated_at: FieldValue.serverTimestamp(),
        }, {merge: true});
        return {locked: false, remaining: MAX_PIN_ATTEMPTS};
      }

      const attempts = Number(state.get("failed_attempts") || 0) + 1;
      const locked = attempts >= MAX_PIN_ATTEMPTS;
      tx.set(pinRef, {
        failed_attempts: locked ? 0 : attempts,
        locked_until: locked ? now + PIN_LOCK_MS : 0,
        updated_at: FieldValue.serverTimestamp(),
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
    const {hasPin} = await migrateLegacyPin(uid);
    return {hasPin};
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
    if (!Number.isSafeInteger(amount) || amount < 1000 || amount > 100000000) {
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
      if (!Number.isFinite(feePercent) || feePercent < 0 || feePercent >= 100) {
        throw new HttpsError("failed-precondition", "Withdrawal fee configuration is unavailable.");
      }
      const balance = Number(userSnap.get("account_balance") || 0);
      const fee = Math.round(amount * feePercent / 100);
      const total = amount + fee;
      if (!Number.isFinite(balance) || balance < total) {
        throw new HttpsError("failed-precondition", "Insufficient wallet balance.");
      }

      const registeredName = String(userSnap.get("fullName") || "");
      const now = FieldValue.serverTimestamp();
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


  // Verto is an in-app transfer request. The Super Admin handles the recipient payout manually.
  // The wallet debit and the existing transactions document are committed atomically.
  const createVertoTransfer = callable(async (data, context) => {
    const uid = requireUser(context);
    const pin = data && data.pin;
    const requestId = data && data.requestId;
    const amount = Number(data && data.amount);
    const country = String(data && data.country || "").trim();
    const payoutMethod = String(data && data.payoutMethod || "").trim().toLowerCase().replace(/\s+/g, "_");
    const recipientDetails = data && data.recipientDetails;

    if (!validatePin(pin)) {
      throw new HttpsError("invalid-argument", "A valid four-digit PIN is required.");
    }
    if (typeof requestId !== "string" || !/^[A-Za-z0-9_-]{16,100}$/.test(requestId)) {
      throw new HttpsError("invalid-argument", "Invalid transfer request reference.");
    }
    if (!Number.isInteger(amount) || amount < 5000 || amount > 100000000) {
      throw new HttpsError("invalid-argument", "Transfer amount must be between 5,000 and 100,000,000 XAF.");
    }
    if (!country || country.length > 100 ||
        !payoutMethod || payoutMethod.length > 40) {
      throw new HttpsError("invalid-argument", "Destination details are invalid.");
    }
    if (!recipientDetails || typeof recipientDetails !== "object" ||
        Array.isArray(recipientDetails)) {
      throw new HttpsError("invalid-argument", "Recipient details are required.");
    }
    const recipientEntries = Object.entries(recipientDetails);
    if (recipientEntries.length < 1 || recipientEntries.length > 10 ||
        recipientEntries.some(([key, value]) =>
          !String(key).trim() || String(key).length > 80 ||
          typeof value !== "string" || !value.trim() || value.length > 200)) {
      throw new HttpsError("invalid-argument", "Recipient details are incomplete or too long.");
    }

    const transferRef = db.collection("transactions").doc(requestId);
    const canonicalDetails = (details) => JSON.stringify(
      Object.fromEntries(Object.entries(details || {}).sort(([a], [b]) => a.localeCompare(b)))
    );
    const matchesRequest = (snapshot) =>
      Number(snapshot.get("send_amount")) === amount &&
      String(snapshot.get("country") || "") === country &&
      String(snapshot.get("payout_method") || "").toLowerCase() === payoutMethod &&
      canonicalDetails(snapshot.get("recipient_details")) === canonicalDetails(recipientDetails);
    const previous = await transferRef.get();
    if (previous.exists) {
      if (previous.get("user_id") !== uid || previous.get("transfer_type") !== "verto" ||
          !matchesRequest(previous)) {
        throw new HttpsError("already-exists", "This request reference is already in use.");
      }
      return {
        transactionId: transferRef.id,
        duplicateRequest: true,
        sendAmount: Number(previous.get("send_amount") || amount),
        fee: Number(previous.get("fee") || 0),
        total: Number(previous.get("total") || amount),
        fullConversion: Number(previous.get("full_conversion") || 0),
        receiveAmount: Number(previous.get("receive_amount") || 0),
        exchangeRate: Number(previous.get("exchange_rate") || 0),
        receiveCurrency: String(previous.get("receive_currency") || ""),
        status: String(previous.get("status") || "pending"),
        refunded: previous.get("refunded") === true,
      };
    }

    // PIN verification is server-side, hashed, rate-limited and shared with the protected wallet flows.
    await verifyPinAndUpdateAttempts(uid, pin);

    const userRef = db.collection("users").doc(uid);
    const feeRef = db.collection("fees").doc(FEE_DOC_ID);
    const rateRef = db.collection("exchange_rates");
    const countryQuery = db.collection("countries").where("name", "==", country).limit(1);
    const kycQuery = db.collection("kyc_submissions")
      .where("user_id", "==", uid)
      .orderBy("timestamp", "desc")
      .limit(1);

    const result = await db.runTransaction(async (tx) => {
      const [existing, userSnap, feeSnap, countrySnap, kycSnap] =
        await Promise.all([
          tx.get(transferRef),
          tx.get(userRef),
          tx.get(feeRef),
          tx.get(countryQuery),
          tx.get(kycQuery),
        ]);

      if (existing.exists) {
        if (existing.get("user_id") !== uid || existing.get("transfer_type") !== "verto" ||
            !matchesRequest(existing)) {
          throw new HttpsError("already-exists", "This request reference is already in use.");
        }
        return {
          transactionId: transferRef.id,
          duplicateRequest: true,
          sendAmount: Number(existing.get("send_amount") || amount),
          fee: Number(existing.get("fee") || 0),
          total: Number(existing.get("total") || amount),
          fullConversion: Number(existing.get("full_conversion") || 0),
          receiveAmount: Number(existing.get("receive_amount") || 0),
          exchangeRate: Number(existing.get("exchange_rate") || 0),
          receiveCurrency: String(existing.get("receive_currency") || ""),
          status: String(existing.get("status") || "pending"),
          refunded: existing.get("refunded") === true,
        };
      }
      if (!userSnap.exists) {
        throw new HttpsError("failed-precondition", "User profile is missing.");
      }
      if (countrySnap.empty || countrySnap.docs[0].get("is_active") !== true) {
        throw new HttpsError("failed-precondition", "This destination country is not available.");
      }
      const countryCode = String(countrySnap.docs[0].get("code") || "").trim().toUpperCase();
      if (!/^[A-Z]{2}$/.test(countryCode)) {
        throw new HttpsError("failed-precondition", "Destination country configuration is invalid.");
      }
      const payoutSnap = await tx.get(db.collection("payout_methods").doc(countryCode));
      const configuredMethods = payoutSnap.exists && Array.isArray(payoutSnap.get("methods"))
        ? payoutSnap.get("methods").map((method) => String(method).trim().toLowerCase().replace(/\s+/g, "_"))
        : [];
      if (!configuredMethods.includes(payoutMethod)) {
        throw new HttpsError("failed-precondition", "This payout method is not available for the selected country.");
      }

      const countryCurrency = String(countrySnap.docs[0].get("currency") || "").trim().toUpperCase();
      if (!countryCurrency) {
        throw new HttpsError("failed-precondition", "Destination currency is not configured.");
      }
      const rateSnap = await tx.get(rateRef.doc(countryCurrency));
      const rate = rateSnap.exists ? Number(rateSnap.get("rate")) : NaN;
      if (!Number.isFinite(rate) || rate <= 0 || rate > 1000000) {
        throw new HttpsError("failed-precondition", "The exchange rate is unavailable.");
      }

      const rawFee = feeSnap.exists ? feeSnap.get("money_transfer_fee") : null;
      const feePercent = rawFee == null ? NaN : Number(rawFee);
      if (!Number.isFinite(feePercent) || feePercent < 0 || feePercent >= 100) {
        throw new HttpsError("failed-precondition", "The transfer fee configuration is unavailable.");
      }

      const latestKyc = kycSnap.empty ? "" :
        String(kycSnap.docs[0].get("kycstatus") || "").toLowerCase();
      const profileKyc = String(userSnap.get("kycstatus") || "").toLowerCase();
      if ((latestKyc || profileKyc) !== "approved") {
        throw new HttpsError("failed-precondition", "Your KYC must be approved before sending money.");
      }

      const balance = Number(userSnap.get("account_balance"));
      if (!Number.isFinite(balance) || balance < amount) {
        throw new HttpsError("failed-precondition", "Insufficient wallet balance.");
      }

      const roundDown2 = (value) => Math.floor((value + Number.EPSILON) * 100) / 100;
      const fee = Math.floor(amount * feePercent / 100);
      const fullConversion = roundDown2(amount * rate);
      const receiveAmount = roundDown2((amount - fee) * rate);
      if (!Number.isFinite(receiveAmount) || receiveAmount <= 0) {
        throw new HttpsError("failed-precondition", "The calculated receive amount is invalid.");
      }

      const now = FieldValue.serverTimestamp();
      tx.create(transferRef, {
        transactionId: requestId,
        request_id: requestId,
        transfer_type: "verto",
        user_id: uid,
        country: country,
        country_code: countryCode,
        payout_method: payoutMethod,
        send_amount: amount,
        full_conversion: fullConversion,
        receive_amount: receiveAmount,
        fee: fee,
        fee_percent: feePercent,
        total: amount,
        exchange_rate: rate,
        send_currency: "XAF",
        receive_currency: countryCurrency,
        recipient_details: Object.fromEntries(recipientEntries.map(([key, value]) =>
          [String(key).trim(), String(value).trim()])),
        status: "pending",
        payment_status: "awaiting_manual_payout",
        wallet_debited: true,
        refunded: false,
        failure_reason: null,
        admin_note: "",
        timestamp: now,
        created_at: now,
        updated_at: now,
      });
      tx.update(userRef, {account_balance: balance - amount});

      return {
        transactionId: requestId,
        duplicateRequest: false,
        sendAmount: amount,
        fee: fee,
        total: amount,
        fullConversion: fullConversion,
        receiveAmount: receiveAmount,
        exchangeRate: rate,
        receiveCurrency: countryCurrency,
        status: "pending",
      };
    });
    return result;
  });

  const listAdminFinancialQueue = callable(async (data, context) => {
    requireAdmin(context);
    const [wuPending, wuSends, withdrawals, vertoTransfers, walletServiceRequests] = await Promise.all([
      db.collection("west_union").where("type", "==", "receive").limit(200).get(),
      db.collection("west_union").where("type", "==", "send").limit(200).get(),
      db.collection("withdrawals").where("status", "in", ["pending", "approved", "processing", "rejected", "failed"]).limit(100).get(),
      db.collection("transactions").where("transfer_type", "==", "verto").get(),
      db.collection("mtn_payments").where("wallet_debited", "==", true).limit(200).get(),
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
    const vertoQueue = vertoTransfers.docs
      .filter((doc) => ["pending", "processing"].includes(String(doc.get("status") || "").toLowerCase()) ||
        (String(doc.get("status") || "").toLowerCase() === "failed" && doc.get("refunded") !== true))
      .sort((a, b) => {
        const at = a.get("timestamp") && typeof a.get("timestamp").toMillis === "function" ? a.get("timestamp").toMillis() : 0;
        const bt = b.get("timestamp") && typeof b.get("timestamp").toMillis === "function" ? b.get("timestamp").toMillis() : 0;
        return bt - at;
      }).slice(0, 50).map((doc) => {
        const value = doc.data();
        const timestamp = value.timestamp && typeof value.timestamp.toMillis === "function" ?
          value.timestamp.toMillis() : null;
        return {
          id: doc.id,
          user_id: value.user_id || "",
          country: value.country || "",
          payout_method: value.payout_method || "",
          send_amount: Number(value.send_amount || 0),
          fee: Number(value.fee || 0),
          total: Number(value.total || 0),
          receive_amount: Number(value.receive_amount || 0),
          receive_currency: value.receive_currency || "",
          send_currency: value.send_currency || "XAF",
          recipient_details: value.recipient_details || {},
          status: String(value.status || "pending").toLowerCase(),
          timestamp: timestamp,
          refunded: value.refunded === true,
        };
      });
    const westernUnionSends = wuSends.docs
      .filter((doc) => {
        const method = String(doc.get("payment_method") || "");
        const status = String(doc.get("status") || "pending").toLowerCase();
        const walletFunded = method === "fund_account" || doc.get("wallet_debited") === true;
        const providerFunded = method === "momo" &&
          String(doc.get("payment_status") || "").toLowerCase() === "successful";
        return (status === "pending" && (walletFunded || providerFunded)) ||
          (status === "rejected" && (
            (walletFunded && doc.get("refunded") !== true) ||
            (method === "momo" &&
              String(doc.get("payment_status") || "").toLowerCase() === "refund_required")
          ));
      })
      .sort((a, b) => {
        const at = a.get("timestamp") && typeof a.get("timestamp").toMillis === "function" ? a.get("timestamp").toMillis() : 0;
        const bt = b.get("timestamp") && typeof b.get("timestamp").toMillis === "function" ? b.get("timestamp").toMillis() : 0;
        return bt - at;
      }).slice(0, 50).map((doc) => {
        const value = doc.data();
        return {
          id: doc.id, user_id: value.user_id || "",
          recipient_name: value.recipient_name || value.receiver_name || "",
          recipient_country: value.recipient_country || "",
          recipient_city: value.recipient_city || "",
          recipient_phone: value.recipient_phone || "",
          amount: Number(value.amount || 0), fee: Number(value.fee || 0),
          total: Number(value.total || 0),
          status: String(value.status || "pending").toLowerCase(),
          payment_method: String(value.payment_method || ""),
          payment_status: String(value.payment_status || ""),
          wallet_debited: value.wallet_debited === true,
          refunded: value.refunded === true,
        };
      });
    const walletServices = walletServiceRequests.docs
      .filter((doc) => ["bank_transfer", "local_transfer", "airtime"].includes(String(doc.get("service_type") || "")) &&
        (["pending", "processing", "rejected", "failed"].includes(String(doc.get("status") || "").toLowerCase()) &&
          (String(doc.get("status") || "").toLowerCase() !== "rejected" || doc.get("refunded") !== true)))
      .sort((a, b) => {
        const at = a.get("timestamp") && typeof a.get("timestamp").toMillis === "function" ? a.get("timestamp").toMillis() : 0;
        const bt = b.get("timestamp") && typeof b.get("timestamp").toMillis === "function" ? b.get("timestamp").toMillis() : 0;
        return bt - at;
      }).slice(0, 100).map((doc) => {
        const value = doc.data();
        return {
          id: doc.id, user_id: value.user_id || "",
          service_type: value.service_type, receiver_name: value.receiver_name || value.bankHolder || "",
          receiver_phone: value.receiver_phone || value.phone || "", carrier: value.carrier || "",
          bank: value.bank || "", bank_number: value.bankNumber || "",
          amount: Number(value.amount || 0), fee: Number(value.fee || 0),
          total: Number(value.total || 0), note: value.note || "",
          status: String(value.status || "pending").toLowerCase(),
          refunded: value.refunded === true,
        };
      });
    return {
      westernUnion: wu.docs.map(queueItem),
      westernUnionSends,
      withdrawals: withdrawalQueue.docs.map(queueItem),
      vertoTransfers: vertoQueue,
      walletServices,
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
          verified_at: FieldValue.serverTimestamp(),
          admin_note: adminNote,
          updated_at: FieldValue.serverTimestamp(),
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
      if (duplicates.docs.some((doc) => {
        if (doc.id === transactionId) return false;
        const otherStatus = String(doc.get("status") || "pending").toLowerCase();
        return doc.get("credited") === true || otherStatus === "approved";
      })) {
        throw new HttpsError("already-exists", "This MTCN has already been approved or credited on another transaction.");
      }

      // A deterministic lock document makes the MTCN globally unique even when
      // two different receive requests are approved concurrently.
      const mtcnKey = crypto.createHash("sha256").update(mtcn).digest("hex");
      const mtcnRef = db.collection("withdrawal_payout_references").doc("wu-mtcn-" + mtcnKey);
      const mtcnLock = await tx.get(mtcnRef);
      if (mtcnLock.exists && mtcnLock.get("transaction_id") !== transactionId) {
        throw new HttpsError("already-exists", "This MTCN has already been credited or reserved.");
      }

      const amount = Number(wuSnap.get("payout_amount") || wuSnap.get("amount"));
      if (!Number.isFinite(amount) || amount <= 0) {
        throw new HttpsError("failed-precondition", "Western Union payout amount is invalid.");
      }
      const balance = Number(userSnap.get("account_balance") || 0);
      if (!Number.isFinite(balance)) {
        throw new HttpsError("failed-precondition", "Recipient wallet balance is invalid.");
      }
      if (!mtcnLock.exists) {
        tx.create(mtcnRef, {
          mtcn_code: mtcn,
          transaction_id: transactionId,
          user_id: uid,
          created_at: FieldValue.serverTimestamp(),
        });
      }
      tx.update(userRef, {account_balance: balance + amount});
      tx.update(wuRef, {
        status: "approved",
        verification_status: "verified",
        payment_status: "credited",
        credited: true,
        credited_at: FieldValue.serverTimestamp(),
        verified_by: adminUid,
        verified_at: FieldValue.serverTimestamp(),
        verification_reference: verificationReference,
        admin_note: adminNote,
        updated_at: FieldValue.serverTimestamp(),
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
        updated_at: FieldValue.serverTimestamp(),
        last_admin_action_by: adminUid,
      };
      if (nextStatus === "approved") {
        update.approved_by = adminUid;
        update.approved_at = FieldValue.serverTimestamp();
      }
      if (nextStatus === "rejected") {
        update.rejected_by = adminUid;
        update.rejected_at = FieldValue.serverTimestamp();
        update.rejection_reason = rejectionReason;
      }
      if (nextStatus === "failed") {
        update.failure_reason = rejectionReason;
        update.failed_at = FieldValue.serverTimestamp();
      }
      if (nextStatus === "paid") {
        const referenceId = crypto.createHash("sha256").update(paymentReference).digest("hex");
        const payoutReferenceRef = db.collection("withdrawal_payout_references").doc(referenceId);
        const payoutReferenceSnap = await tx.get(payoutReferenceRef);
        if (payoutReferenceSnap.exists &&
            payoutReferenceSnap.get("withdrawal_id") !== withdrawalId) {
          throw new HttpsError("already-exists", "This payout reference has already been used.");
        }
        if (!payoutReferenceSnap.exists) {
          tx.create(payoutReferenceRef, {
            withdrawal_id: withdrawalId,
            user_id: uid,
            payment_reference: paymentReference,
            recorded_by: adminUid,
            created_at: FieldValue.serverTimestamp(),
          });
        }
        update.paid_at = FieldValue.serverTimestamp();
        update.payment_reference = paymentReference;
        update.payment_status = "paid";
      }
      if (nextStatus === "processing") update.processing_at = FieldValue.serverTimestamp();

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
        update.refunded_at = FieldValue.serverTimestamp();
        update.refund_reference = "withdrawal-refund-" + withdrawalId;
        update.payment_status = "refunded";
        update.refund_reason = rejectionReason;
      }
      tx.update(withdrawalRef, update);
    });
    return {success: true};
  });


  const adminUpdateVertoTransfer = callable(async (data, context) => {
    const adminUid = requireAdmin(context);
    const transactionId = String(data && data.transactionId || "").trim();
    const nextStatus = String(data && data.status || "").trim().toLowerCase();
    const adminNote = String(data && data.adminNote || "").trim().slice(0, 500);
    if (!transactionId || !["processing", "success", "failed"].includes(nextStatus)) {
      throw new HttpsError("invalid-argument", "Invalid Verto transaction update.");
    }

    const transferRef = db.collection("transactions").doc(transactionId);
    await db.runTransaction(async (tx) => {
      const transferSnap = await tx.get(transferRef);
      if (!transferSnap.exists || transferSnap.get("transfer_type") !== "verto" ||
          transferSnap.get("wallet_debited") !== true) {
        throw new HttpsError("not-found", "Verto transfer request not found.");
      }
      const current = String(transferSnap.get("status") || "pending").toLowerCase();
      const refundReconciliation = current === "failed" && nextStatus === "failed" &&
        transferSnap.get("refunded") !== true;
      if (current === nextStatus && !refundReconciliation) return;
      const transitions = {
        pending: ["processing", "success", "failed"],
        processing: ["success", "failed"],
      };
      if (!refundReconciliation && !(transitions[current] || []).includes(nextStatus)) {
        throw new HttpsError("failed-precondition", "This Verto transaction can no longer be updated.");
      }

      const update = {
        status: nextStatus,
        updated_at: FieldValue.serverTimestamp(),
        processed_by: adminUid,
        admin_note: adminNote,
      };
      if (nextStatus === "processing") {
        update.payment_status = "processing";
        update.processing_at = FieldValue.serverTimestamp();
      } else if (nextStatus === "success") {
        update.payment_status = "paid";
        update.paid_at = FieldValue.serverTimestamp();
        update.completed_at = FieldValue.serverTimestamp();
      } else {
        if (transferSnap.get("refunded") === true) {
          throw new HttpsError("already-exists", "This Verto transfer has already been refunded.");
        }
        const uid = String(transferSnap.get("user_id") || "");
        const refundAmount = Number(transferSnap.get("total") || transferSnap.get("send_amount"));
        if (!uid || !Number.isFinite(refundAmount) || refundAmount <= 0) {
          throw new HttpsError("failed-precondition", "The Verto refund details are invalid.");
        }
        const userRef = db.collection("users").doc(uid);
        const userSnap = await tx.get(userRef);
        if (!userSnap.exists) throw new HttpsError("not-found", "Wallet owner was not found.");
        const balance = Number(userSnap.get("account_balance"));
        if (!Number.isFinite(balance)) {
          throw new HttpsError("failed-precondition", "Wallet balance is invalid.");
        }
        tx.update(userRef, {account_balance: balance + refundAmount});
        update.payment_status = "refunded";
        update.refunded = true;
        update.refunded_at = FieldValue.serverTimestamp();
        update.failure_reason = adminNote || "Rejected by administrator";
      }
      tx.update(transferRef, update);
    });
    return {success: true};
  });


  // Bank-account management is callable-only: clients can never set review status.
  const addBankAccount = callable(async (data, context) => {
    const uid = requireUser(context);
    const bankName = String(data.bankName || "").trim().toUpperCase();
    const accountNumber = String(data.accountNumber || "").replace(/\s/g, "");
    const accountHolderName = String(data.accountHolderName || "").trim();
    const phoneNumber = String(data.phoneNumber || "").replace(/[^0-9+]/g, "");
    if (!["ACCESS BANK", "UBA BANK"].includes(bankName) ||
        !/^[0-9]{6,30}$/.test(accountNumber) ||
        !accountHolderName || accountHolderName.length > 120 ||
        !/^\+?237[0-9]{9}$/.test(phoneNumber)) {
      throw new HttpsError("invalid-argument", "Bank account details are invalid.");
    }
    const certificateStoragePath = String(data.certificateStoragePath || "").trim();
    const certificateContentType = String(data.certificateContentType || "").trim().toLowerCase();
    const certificateSize = Number(data.certificateSize);
    if (!certificateStoragePath.startsWith(`users/${uid}/bank_account_certificates/`) ||
        !/^[^/]+\.(pdf|jpg|jpeg|png)$/i.test(certificateStoragePath.split("/").pop() || "") ||
        !["application/pdf", "image/jpeg", "image/png"].includes(certificateContentType) ||
        !Number.isSafeInteger(certificateSize) || certificateSize <= 0 || certificateSize > 10 * 1024 * 1024) {
      throw new HttpsError("invalid-argument", "A valid bank certificate is required.");
    }
    const certificateFile = admin.storage().bucket().file(certificateStoragePath);
    let certificateMetadata;
    try {
      [certificateMetadata] = await certificateFile.getMetadata();
    } catch (_) {
      throw new HttpsError("failed-precondition", "The bank certificate upload could not be verified.");
    }
    const storedSize = Number(certificateMetadata.size);
    const customMetadata = certificateMetadata.metadata || {};
    if (storedSize !== certificateSize ||
        String(certificateMetadata.contentType || "").toLowerCase() !== certificateContentType ||
        String(customMetadata.uid || "") !== uid ||
        String(customMetadata.documentType || "") !== "bank_account_certificate") {
      throw new HttpsError("failed-precondition", "The uploaded bank certificate is invalid.");
    }
    const accountsRef = db.collection("users").doc(uid).collection("bank_accounts");
    const accountRef = accountsRef.doc();
    await db.runTransaction(async (tx) => {
      const current = await tx.get(accountsRef);
      if (current.size >= 5) {
        throw new HttpsError("resource-exhausted", "You can save up to five bank accounts.");
      }
      const duplicate = current.docs.some((doc) =>
        String(doc.get("bankName") || "").toUpperCase() === bankName &&
        String(doc.get("accountNumber") || "") === accountNumber);
      if (duplicate) {
        throw new HttpsError("already-exists", "This bank account is already saved.");
      }
      tx.create(accountRef, {
        userId: uid, bankName, accountNumber, accountHolderName, phoneNumber,
        certificateStoragePath,
        certificateContentType,
        certificateFileName: String(data.certificateFileName || "").slice(0, 180),
        certificateSize: storedSize,
        status: "pending", rejectionReason: "",
        createdAt: FieldValue.serverTimestamp(),
        reviewedAt: null, reviewedBy: null,
      });
    });
    return {success: true, accountId: accountRef.id, status: "pending"};
  });

  const listBankAccounts = callable(async (data, context) => {
    const uid = requireUser(context);
    const snapshot = await db.collection("users").doc(uid)
      .collection("bank_accounts").orderBy("createdAt", "desc").get();
    return {
      accounts: snapshot.docs.map((doc) => {
        const value = doc.data();
        return {
          id: doc.id, bankName: value.bankName || "",
          accountNumber: value.accountNumber || "",
          accountHolderName: value.accountHolderName || "",
          phoneNumber: value.phoneNumber || "",
          status: value.status || "pending",
          rejectionReason: value.rejectionReason || "",
          createdAt: value.createdAt && typeof value.createdAt.toMillis === "function" ?
            value.createdAt.toMillis() : null,
        };
      }),
    };
  });

  const deleteBankAccount = callable(async (data, context) => {
    const uid = requireUser(context);
    const accountId = String(data.accountId || "").trim();
    if (!/^[A-Za-z0-9_-]{1,150}$/.test(accountId)) {
      throw new HttpsError("invalid-argument", "Invalid bank account reference.");
    }
    const accountRef = db.collection("users").doc(uid).collection("bank_accounts").doc(accountId);
    await db.runTransaction(async (tx) => {
      const account = await tx.get(accountRef);
      if (!account.exists) throw new HttpsError("not-found", "Bank account not found.");
      const status = String(account.get("status") || "pending").toLowerCase();
      if (!["pending", "rejected"].includes(status)) {
        throw new HttpsError("failed-precondition", "Only pending or rejected accounts can be removed.");
      }
      tx.delete(accountRef);
    });
    return {success: true};
  });

  // All wallet-funded app services use the same server-side PIN verifier and
  // atomically debit the existing wallet while creating the existing request document.
  const createWalletFundDebit = callable(async (data, context) => {
    const uid = requireUser(context);
    const operation = String(data.operation || "");
    const requestId = String(data.requestId || "");
    const pin = data.pin;
    const amount = Number(data.amount);
    const details = data.details && typeof data.details === "object" ? data.details : {};
    if (!["prepaid_card", "bank_transfer", "western_union_send", "local_transfer", "airtime"].includes(operation)) {
      throw new HttpsError("invalid-argument", "Unsupported wallet operation.");
    }
    const minimumAmount = ({prepaid_card: 5000, bank_transfer: 10000, western_union_send: 10000, local_transfer: 500, airtime: 500})[operation];
    if (!/^[A-Za-z0-9_-]{16,100}$/.test(requestId) || !validatePin(pin) ||
        !Number.isSafeInteger(amount) || amount < minimumAmount || amount > 100000000) {
      throw new HttpsError("invalid-argument", "Transaction reference, PIN or amount is invalid.");
    }
    await verifyPinAndUpdateAttempts(uid, pin);

    const userRef = db.collection("users").doc(uid);
    const feeRef = db.collection("fees").doc(FEE_DOC_ID);
    const collectionName = operation === "western_union_send" ? "west_union" : "mtn_payments";
    const transactionRef = db.collection(collectionName).doc(requestId);
    const bankAccountId = operation === "bank_transfer" ? String(details.bankAccountId || "").trim() : "";
    const bankAccountRef = operation === "bank_transfer" && bankAccountId ?
      userRef.collection("bank_accounts").doc(bankAccountId) : null;
    return db.runTransaction(async (tx) => {
      const [existing, userSnap, feeSnap, kycSnap, bankAccountSnap] = await Promise.all([
        tx.get(transactionRef), tx.get(userRef), tx.get(feeRef),
        tx.get(db.collection("kyc_submissions").where("user_id", "==", uid)
          .orderBy("timestamp", "desc").limit(1)),
        bankAccountRef ? tx.get(bankAccountRef) : Promise.resolve(null),
      ]);
      if (existing.exists) {
        const sameOwner = existing.get("user_id") === uid;
        const sameAmount = Number(existing.get("amount")) === amount;
        const sameOperation = operation === "western_union_send" ?
          existing.get("type") === "send" && existing.get("payment_method") === "fund_account" &&
            String(existing.get("recipient_name") || "") === String(details.recipientName || "").trim() &&
            String(existing.get("recipient_country") || "") === String(details.country || "").trim() &&
            String(existing.get("recipient_city") || "") === String(details.city || "").trim() &&
            String(existing.get("recipient_phone") || "") === String(details.phone || "").trim() :
          operation === "local_transfer" ?
            existing.get("service_type") === "local_transfer" &&
              String(existing.get("receiver_phone") || "") === String(details.receiverPhone || "").trim() &&
              String(existing.get("receiver_name") || "") === String(details.receiverName || "").trim() :
          operation === "airtime" ?
            existing.get("service_type") === "airtime" &&
              String(existing.get("receiver_phone") || "") === String(details.phone || "").trim() &&
              String(existing.get("carrier") || "") === String(details.carrier || "").toUpperCase() :
          existing.get("payment_method") === "fund_account" &&
            (operation === "prepaid_card" ?
              existing.get("card") === String(details.card || "") &&
                String(existing.get("cardNumber") || "") === String(details.cardNumber || "").replace(/\s/g, "") :
              existing.get("service_type") === "bank_transfer" &&
                String(existing.get("bank_account_id") || "") === bankAccountId);
        if (!sameOwner || !sameAmount || !sameOperation) {
          throw new HttpsError("already-exists", "This transaction reference belongs to a different request.");
        }
        return {transactionId: requestId, duplicateRequest: true,
          status: String(existing.get("status") || "pending")};
      }
      if (!userSnap.exists || !feeSnap.exists) {
        throw new HttpsError("failed-precondition", "Wallet or fee configuration is unavailable.");
      }
      const kyc = kycSnap.empty ? "" : String(kycSnap.docs[0].get("kycstatus") || "").toLowerCase();
      const requiresKyc = operation === "western_union_send" || amount > 10000;
      if (requiresKyc && kyc !== "approved") {
        throw new HttpsError("failed-precondition", "Approved KYC is required for this amount or service.");
      }
      const fixedFee = ["local_transfer", "airtime"].includes(operation) ? 0 : Number(feeSnap.get("fixed") || 0);
      const percentage = operation === "western_union_send" ?
        Number(feeSnap.get("western_union")) :
        operation === "local_transfer" ? Number(feeSnap.get("momo_om")) :
        operation === "airtime" ? 0 : Number(feeSnap.get("access_uba"));
      if (!Number.isFinite(fixedFee) || fixedFee < 0 ||
          !Number.isFinite(percentage) || percentage < 0 || percentage >= 100) {
        throw new HttpsError("failed-precondition", "Fee configuration is invalid.");
      }
      const fee = operation === "western_union_send" ?
        amount * percentage / 100 : fixedFee + amount * percentage / 100;
      const total = amount + fee;
      const balance = Number(userSnap.get("account_balance") || 0);
      if (!Number.isFinite(balance) || balance < total) {
        throw new HttpsError("failed-precondition", "Insufficient wallet balance.");
      }
      const fullName = String(userSnap.get("fullName") || "");
      const now = FieldValue.serverTimestamp();
      let record;
      if (operation === "local_transfer" || operation === "airtime") {
        const isAirtime = operation === "airtime";
        const receiverPhone = String(isAirtime ? details.phone : details.receiverPhone || "").replace(/[^0-9+]/g, "");
        const receiverName = String(details.receiverName || "").trim();
        const carrier = String(details.carrier || "").toUpperCase();
        const nationalNumber = receiverPhone.replace(/^\+?237/, "");
        const mtnPrefixes = ["67", "650", "651", "652", "653", "654", "680", "681", "682", "683", "684"];
        const orangePrefixes = ["69", "655", "656", "657", "658", "659", "685", "686", "687", "688", "689"];
        const prefixMatchesCarrier = carrier === "MTN" ?
          mtnPrefixes.some((prefix) => nationalNumber.startsWith(prefix)) :
          orangePrefixes.some((prefix) => nationalNumber.startsWith(prefix));
        if (!/^\+?237[0-9]{9}$/.test(receiverPhone) ||
            !["MTN", "ORANGE"].includes(carrier) || !prefixMatchesCarrier ||
            (!isAirtime && (!receiverName || receiverName.length > 120))) {
          throw new HttpsError("invalid-argument", "Recipient phone, carrier or name is invalid.");
        }
        record = {
          transactionId: requestId, user_id: uid,
          userEmail: String(userSnap.get("email") || ""), fullName,
          service_type: operation, type: operation,
          receiver_phone: receiverPhone, receiver_name: receiverName,
          carrier, amount, fixed_fee: fixedFee, percentage_fee: percentage,
          fee, total, note: String(details.note || "").slice(0, 500),
          status: "pending", payment_method: "wallet",
          wallet_debited: true, refunded: false,
          timestamp: now, created_at: now, updated_at: now,
        };
      } else if (operation === "prepaid_card") {
        const card = String(details.card || "");
        const cardNumber = String(details.cardNumber || "").replace(/\s/g, "");
        const holder = String(details.cardHolder || "");
        if (!["Access Prepaid Mastercard", "UBA Prepaid VISA Card"].includes(card) ||
            !/^\d{12,19}$/.test(cardNumber) || !holder || holder.length > 120) {
          throw new HttpsError("invalid-argument", "Prepaid card details are invalid.");
        }
        record = {
          transactionId: requestId, user_id: uid, userEmail: String(userSnap.get("email") || ""),
          fullName, card, cardNumber, cardHolder: holder, amount, fixed_fee: fixedFee,
          percentage_fee: percentage, fee, total,
          note: String(details.note || "").slice(0, 500),
          status: "pending", payment_method: "fund_account",
          timestamp: now, wallet_debited: true, refunded: false,
        };
      } else if (operation === "bank_transfer") {
        if (!bankAccountId || !bankAccountSnap || !bankAccountSnap.exists) {
          throw new HttpsError("failed-precondition", "Add a bank account before requesting a transfer.");
        }
        const account = bankAccountSnap.data();
        const bank = String(account.bankName || "").toUpperCase();
        const bankNumber = String(account.accountNumber || "");
        const holder = String(account.accountHolderName || "").trim();
        const phone = String(account.phoneNumber || "").trim();
        if (String(account.userId || "") !== uid ||
            String(account.status || "").toLowerCase() !== "approved") {
          throw new HttpsError("failed-precondition", "This bank account has not been approved yet.");
        }
        if (!["ACCESS BANK", "UBA BANK"].includes(bank) ||
            !/^[0-9]{6,30}$/.test(bankNumber) || !holder || holder.length > 120 ||
            !/^\+?237[0-9]{9}$/.test(phone)) {
          throw new HttpsError("failed-precondition", "The approved bank account details are invalid.");
        }
        record = {
          transactionId: requestId, user_id: uid, userEmail: String(userSnap.get("email") || ""),
          fullName, service_type: "bank_transfer", type: "bank_transfer",
          bank_account_id: bankAccountId,
          bank, bankNumber, bankHolder: holder, phone, amount,
          fixed_fee: fixedFee, percentage_fee: percentage, fee, total,
          note: String(details.note || "").slice(0, 500),
          status: "pending", payment_method: "fund_account",
          timestamp: now, wallet_debited: true, refunded: false,
        };
      } else {
        const recipient = String(details.recipientName || "").trim();
        const country = String(details.country || "").trim();
        const city = String(details.city || "").trim();
        const phone = String(details.phone || "").trim();
        if (!recipient || recipient.length > 120 || !country || country.length > 100 ||
            !city || city.length > 100 || !phone || phone.length > 32) {
          throw new HttpsError("invalid-argument", "Western Union recipient details are incomplete.");
        }
        record = {
          transactionId: requestId, user_id: uid, user_name: fullName,
          sender_name: fullName, recipient_name: recipient, receiver_name: recipient,
          recipient_country: country, recipient_city: city, recipient_phone: phone,
          recipient_email: String(details.email || "").slice(0, 254),
          reason: String(details.reason || ""), relation: String(details.relation || ""),
          amount, fee, total, currency: "XAF", fee_percent: percentage,
          payment_method: "fund_account", payment_status: "debited_from_wallet",
          payment_reference: requestId, payout_amount: amount, payout_currency: "XAF",
          type: "send", status: "pending", timestamp: now, created_at: now,
          updated_at: now, wallet_debited: true, refunded: false,
        };
      }
      tx.create(transactionRef, record);
      tx.update(userRef, {account_balance: balance - total});
      return {transactionId: requestId, duplicateRequest: false, status: record.status,
        amount, fee, total};
    });
  });


  const adminProcessWalletFundRequest = callable(async (data, context) => {
    const adminUid = requireAdmin(context);
    const collectionName = String(data.collection || "");
    const transactionId = String(data.transactionId || "");
    const nextStatus = String(data.status || "").toLowerCase();
    const reason = String(data.reason || "").trim().slice(0, 500);
    if (!["mtn_payments", "west_union"].includes(collectionName) ||
        !transactionId || !["approved", "rejected"].includes(nextStatus)) {
      throw new HttpsError("invalid-argument", "Invalid wallet-funded request update.");
    }
    const requestRef = db.collection(collectionName).doc(transactionId);
    await db.runTransaction(async (tx) => {
      const requestSnap = await tx.get(requestRef);
      if (!requestSnap.exists ||
          (collectionName === "west_union" && requestSnap.get("type") !== "send")) {
        throw new HttpsError("not-found", "Wallet-funded request was not found.");
      }
      const currentStatus = String(requestSnap.get("status") || "pending").toLowerCase();
      const isWalletDebit = requestSnap.get("wallet_debited") === true ||
        requestSnap.get("payment_method") === "fund_account";
      const isProviderFundedWesternUnion =
        collectionName === "west_union" &&
        requestSnap.get("type") === "send" &&
        requestSnap.get("payment_method") === "momo" &&
        String(requestSnap.get("payment_status") || "").toLowerCase() === "successful";
      if (!isWalletDebit) {
        // Provider-funded requests are reviewed without an artificial wallet refund.
        if (collectionName !== "mtn_payments" && !isProviderFundedWesternUnion) {
          throw new HttpsError("failed-precondition", "This request has no supported funding source.");
        }
        if (currentStatus === nextStatus) return;
        if (currentStatus !== "pending") {
          throw new HttpsError("failed-precondition", "This request has already been processed.");
        }
        const providerUpdate = {
          status: nextStatus,
          updated_at: FieldValue.serverTimestamp(),
          processed_by: adminUid,
          admin_note: reason,
          ...(nextStatus === "approved" ? {
            approved_by: adminUid,
            approved_at: FieldValue.serverTimestamp(),
          } : {
            rejected_by: adminUid,
            rejected_at: FieldValue.serverTimestamp(),
            rejection_reason: reason,
          }),
        };
        if (isProviderFundedWesternUnion && nextStatus === "rejected") {
          providerUpdate.payment_status = "refund_required";
        }
        tx.update(requestRef, providerUpdate);
        return;
      }
      if (currentStatus === nextStatus) {
        if (nextStatus === "rejected" && requestSnap.get("refunded") !== true) {
          // Continue below to reconcile an earlier rejected request without a refund.
        } else {
          return;
        }
      } else if (currentStatus !== "pending") {
        throw new HttpsError("failed-precondition", "This request has already been processed.");
      }
      const uid = String(requestSnap.get("user_id") || requestSnap.get("userId") || "");
      if (!uid) throw new HttpsError("failed-precondition", "Request has no wallet owner.");
      const update = {
        status: nextStatus,
        updated_at: FieldValue.serverTimestamp(),
        processed_by: adminUid,
        admin_note: reason,
      };
      if (nextStatus === "rejected") {
        update.rejection_reason = reason;
        if (requestSnap.get("refunded") === true) {
          throw new HttpsError("already-exists", "This request has already been refunded.");
        }
        const amount = Number(requestSnap.get("total") ||
          (Number(requestSnap.get("amount") || 0) + Number(requestSnap.get("fee") || 0)));
        if (!Number.isFinite(amount) || amount <= 0) {
          throw new HttpsError("failed-precondition", "Refund amount is invalid.");
        }
        const userRef = db.collection("users").doc(uid);
        const userSnap = await tx.get(userRef);
        if (!userSnap.exists) throw new HttpsError("not-found", "Wallet owner was not found.");
        const balance = Number(userSnap.get("account_balance"));
        if (!Number.isFinite(balance)) {
          throw new HttpsError("failed-precondition", "Wallet balance is invalid.");
        }
        tx.update(userRef, {account_balance: balance + amount});
        update.refunded = true;
        update.refunded_at = FieldValue.serverTimestamp();
        update.refund_reference = "wallet-request-refund-" + transactionId;
        update.payment_status = "refunded";
      }
      tx.update(requestRef, update);
    });
    return {success: true};
  });

  return {
    migrateLegacyWithdrawalPin,
    getWithdrawalPinStatus,
    setWithdrawalPin,
    createWithdrawal,
    createWalletFundDebit,
    addBankAccount,
    listBankAccounts,
    deleteBankAccount,
    adminProcessWalletFundRequest,
    createVertoTransfer,
    listAdminFinancialQueue,
    adminUpdateVertoTransfer,
    adminVerifyWesternUnionReceive,
    adminProcessWithdrawal,
  };
};
