const {FieldValue} = require("firebase-admin/firestore");
const {defineSecret} = require("firebase-functions/params");
const {onCall, HttpsError} = require("firebase-functions/v2/https");

const mtnApiUser = defineSecret("MTN_MOMO_API_USER");
const mtnApiKey = defineSecret("MTN_MOMO_API_KEY");
const mtnSubscriptionKey = defineSecret("MTN_MOMO_SUBSCRIPTION_KEY");
const FEE_DOC_ID = "FiUJtTbIkhH9GFbMdssD";
const MTN_BASE_URL = process.env.MTN_BASE_URL || "https://proxy.momoapi.mtn.com";
const TARGET_ENVIRONMENT = "mtncameroon";

module.exports = (admin) => {
  const db = admin.firestore();
  const callable = (handler) => onCall({
    secrets: [mtnApiUser, mtnApiKey, mtnSubscriptionKey],
  }, (request) => handler(request.data || {}, request));

  function requireUser(request) {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Sign in is required.");
    }
    return request.auth.uid;
  }

  function normalizeMtnPhone(value) {
    let digits = String(value || "").replace(/\D/g, "");
    if (digits.startsWith("237")) digits = digits.substring(3);
    const prefixes = [
      "670", "671", "672", "673", "674", "675", "676", "677", "678", "679",
      "650", "651", "652", "653", "654", "680", "681", "682", "683", "684",
    ];
    if (!/^6\d{8}$/.test(digits) ||
        !prefixes.some((prefix) => digits.startsWith(prefix))) {
      throw new HttpsError("invalid-argument", "A valid Cameroon MTN number is required.");
    }
    return "237" + digits;
  }

  async function getMtnToken() {
    const credentials = Buffer.from(
      mtnApiUser.value() + ":" + mtnApiKey.value()
    ).toString("base64");
    const response = await fetch(MTN_BASE_URL + "/collection/token/", {
      method: "POST",
      headers: {
        "Authorization": "Basic " + credentials,
        "Ocp-Apim-Subscription-Key": mtnSubscriptionKey.value(),
        "Content-Type": "application/json",
      },
    });
    const body = await response.json().catch(() => ({}));
    if (!response.ok || !body.access_token) {
      throw new Error("MTN authentication is temporarily unavailable.");
    }
    return body.access_token;
  }

  async function queryMtnStatus(referenceId) {
    const token = await getMtnToken();
    const response = await fetch(
      MTN_BASE_URL + "/collection/v1_0/requesttopay/" + encodeURIComponent(referenceId),
      {
        method: "GET",
        headers: {
          "Authorization": "Bearer " + token,
          "Ocp-Apim-Subscription-Key": mtnSubscriptionKey.value(),
          "X-Target-Environment": TARGET_ENVIRONMENT,
          "X-Reference-Id": referenceId,
        },
      }
    );
    if (response.status === 404) return {status: "PENDING"};
    const body = await response.json().catch(() => ({}));
    if (!response.ok) {
      throw new Error("MTN payment status is temporarily unavailable.");
    }
    return {
      status: String(body.status || "PENDING").toUpperCase(),
      reason: String(body.reason || ""),
      raw: body,
    };
  }

  async function recordFailedTopUp(
    transactionRef, transaction, reason, rawStatus, rawResponse
  ) {
    const failedRef = db.collection("failed_transactions").doc(transactionRef.id);
    await db.runTransaction(async (tx) => {
      const current = await tx.get(transactionRef);
      if (!current.exists || current.get("credited") === true) return;
      const status = String(current.get("status") || "").toUpperCase();
      if (status === "FAILED") return;
      const now = FieldValue.serverTimestamp();
      tx.set(failedRef, {
        transactionId: transactionRef.id,
        user_id: transaction.user_id,
        sender_name: transaction.sender_name,
        receiver_name: "MY AFRIQUE",
        sender: transaction.sender,
        receiver: "MY AFRIQUE",
        amount: transaction.amount,
        fee: transaction.fee,
        total: transaction.total,
        status: "FAILED",
        reason: reason || "Payment failed",
        timestamp: now,
        raw_response: {
          status_code: rawResponse && rawResponse.status_code != null ?
            rawResponse.status_code : null,
          body: rawResponse && rawResponse.body != null ?
            rawResponse.body : {status: rawStatus || "FAILED"},
        },
      }, {merge: true});
      tx.set(transactionRef, {
        status: "FAILED",
        payment_status: "FAILED",
        failure_reason: reason || "Payment failed",
        updated_at: now,
      }, {merge: true});
    });
  }

  async function applyConfirmedCredit(transactionRef, providerStatus) {
    return db.runTransaction(async (tx) => {
      const transactionSnap = await tx.get(transactionRef);
      if (!transactionSnap.exists) {
        throw new HttpsError("not-found", "Top-up transaction was not found.");
      }
      if (transactionSnap.get("credited") === true) {
        return {status: "SUCCESSFUL", credited: true, alreadyCredited: true};
      }
      const currentStatus = String(transactionSnap.get("status") || "").toUpperCase();
      if (currentStatus === "FAILED") {
        throw new HttpsError("failed-precondition", "A failed top-up cannot be credited.");
      }
      const uid = String(transactionSnap.get("user_id") || "");
      const amount = Number(transactionSnap.get("amount"));
      if (!uid || !Number.isFinite(amount) || amount <= 0) {
        throw new HttpsError("failed-precondition", "Top-up transaction data is invalid.");
      }
      const userRef = db.collection("users").doc(uid);
      const userSnap = await tx.get(userRef);
      if (!userSnap.exists) {
        throw new HttpsError("failed-precondition", "Wallet account was not found.");
      }
      const balance = Number(userSnap.get("account_balance") || 0);
      if (!Number.isFinite(balance)) {
        throw new HttpsError("failed-precondition", "Wallet balance is invalid.");
      }
      const now = FieldValue.serverTimestamp();
      tx.update(userRef, {account_balance: balance + amount});
      tx.update(transactionRef, {
        status: "SUCCESSFUL",
        payment_status: "SUCCESSFUL",
        provider_status: providerStatus,
        credited: true,
        credited_at: now,
        updated_at: now,
      });
      return {status: "SUCCESSFUL", credited: true, alreadyCredited: false};
    });
  }

  const startWalletTopUp = callable(async (data, request) => {
    const uid = requireUser(request);
    const requestId = String(data.requestId || "");
    const amount = Number(data.amount);
    const phone = String(data.phone || "").trim();
    const phoneForApi = normalizeMtnPhone(phone);
    if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(requestId)) {
      throw new HttpsError("invalid-argument", "Invalid top-up request reference.");
    }
    if (!Number.isSafeInteger(amount) || amount <= 0) {
      throw new HttpsError("invalid-argument", "Top-up amount must be a whole XAF amount.");
    }

    const transactionRef = db.collection("fund_transactions").doc(requestId);
    const userRef = db.collection("users").doc(uid);
    const feeRef = db.collection("fees").doc(FEE_DOC_ID);
    const profileAndFee = await db.runTransaction(async (tx) => {
      const [existing, userSnap, feeSnap] = await Promise.all([
        tx.get(transactionRef), tx.get(userRef), tx.get(feeRef),
      ]);
      if (existing.exists) {
        if (existing.get("user_id") !== uid ||
            Number(existing.get("amount")) !== amount ||
            String(existing.get("sender") || "") !== phone) {
          throw new HttpsError("already-exists", "This request reference is already in use.");
        }
        return {existing: true, status: String(existing.get("status") || "PENDING")};
      }
      if (!userSnap.exists) {
        throw new HttpsError("failed-precondition", "User profile was not found.");
      }
      const rawFee = feeSnap.exists ? feeSnap.get("wallet") : null;
      const feePercent = rawFee == null ? 2 : Number(rawFee);
      if (!Number.isFinite(feePercent) || feePercent < 0 || feePercent >= 100) {
        throw new HttpsError("failed-precondition", "Wallet fee configuration is unavailable.");
      }
      const fee = amount * feePercent / 100;
      const total = amount + fee;
      const now = FieldValue.serverTimestamp();
      tx.create(transactionRef, {
        user_id: uid,
        sender_name: String(userSnap.get("fullName") || request.auth.token.name || "Unknown"),
        receiver_name: "MY AFRIQUE",
        sender: phone,
        receiver: "MY AFRIQUE",
        amount: amount,
        fee: fee,
        total: total,
        timestamp: now,
        transactionId: requestId,
        status: "INITIATING",
        payment_status: "INITIATING",
        provider: "MTN_MOMO",
        provider_reference: requestId,
        credited: false,
        created_at: now,
        updated_at: now,
      });
      return {existing: false, fee: fee, total: total, senderName: String(userSnap.get("fullName") || request.auth.token.name || "Unknown")};
    });

    if (profileAndFee.existing) {
      return {requestId: requestId, status: profileAndFee.status, duplicateRequest: true};
    }

    let token;
    try {
      token = await getMtnToken();
    } catch {
      await recordFailedTopUp(transactionRef, {
        user_id: uid, sender_name: profileAndFee.senderName, sender: phone,
        amount: amount, fee: profileAndFee.fee, total: profileAndFee.total,
      }, "MTN service unavailable.");
      throw new HttpsError("unavailable", "MTN service is temporarily unavailable. No payment request was sent.");
    }

    const totalRounded = Math.round(profileAndFee.total).toString();
    let response;
    try {
      response = await fetch(MTN_BASE_URL + "/collection/v1_0/requesttopay", {
        method: "POST",
        headers: {
          "Authorization": "Bearer " + token,
          "Ocp-Apim-Subscription-Key": mtnSubscriptionKey.value(),
          "X-Target-Environment": TARGET_ENVIRONMENT,
          "X-Reference-Id": requestId,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          amount: totalRounded,
          currency: "XAF",
          externalId: requestId,
          payer: {partyIdType: "MSISDN", partyId: phoneForApi},
          payerMessage: "Funding Account",
          payeeNote: "Fund via MY AFRIQUE",
        }),
      });
    } catch {
      await transactionRef.set({
        status: "PENDING",
        payment_status: "PENDING",
        provider_status: "UNKNOWN",
        updated_at: FieldValue.serverTimestamp(),
      }, {merge: true});
      return {requestId: requestId, status: "PENDING", message: "Payment confirmation is pending."};
    }

    const responseBody = await response.text().catch(() => "");
    if (response.status === 202) {
      await transactionRef.set({
        status: "PENDING",
        payment_status: "PENDING",
        provider_status: "PENDING",
        updated_at: FieldValue.serverTimestamp(),
      }, {merge: true});
      return {requestId: requestId, status: "PENDING"};
    }

    if (response.status >= 500 || response.status === 408) {
      await transactionRef.set({
        status: "PENDING",
        payment_status: "PENDING",
        provider_status: "UNKNOWN",
        updated_at: FieldValue.serverTimestamp(),
      }, {merge: true});
      return {requestId: requestId, status: "PENDING"};
    }

    await recordFailedTopUp(transactionRef, {
      user_id: uid,
      sender_name: profileAndFee.senderName,
      sender: phone,
      amount: amount,
      fee: profileAndFee.fee,
      total: profileAndFee.total,
    }, "MTN rejected the payment request (HTTP " + response.status + ").",
    "REJECTED", {status_code: response.status, body: responseBody});
    return {requestId: requestId, status: "FAILED"};
  });

  const checkWalletTopUp = callable(async (data, request) => {
    const uid = requireUser(request);
    const requestId = String(data.requestId || "");
    if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(requestId)) {
      throw new HttpsError("invalid-argument", "Invalid top-up reference.");
    }
    const transactionRef = db.collection("fund_transactions").doc(requestId);
    const snap = await transactionRef.get();
    if (!snap.exists || snap.get("user_id") !== uid) {
      throw new HttpsError("not-found", "Top-up transaction was not found.");
    }
    if (snap.get("provider") !== "MTN_MOMO" ||
        snap.get("provider_reference") !== requestId) {
      throw new HttpsError("failed-precondition", "This is not a server-managed MTN top-up.");
    }
    if (snap.get("credited") === true) {
      return {requestId: requestId, status: "SUCCESSFUL", credited: true};
    }
    const currentStatus = String(snap.get("status") || "PENDING").toUpperCase();
    if (currentStatus === "FAILED") {
      return {requestId: requestId, status: "FAILED", credited: false};
    }

    let provider;
    try {
      provider = await queryMtnStatus(requestId);
    } catch {
      return {requestId: requestId, status: "PENDING", credited: false};
    }

    if (provider.status === "SUCCESSFUL") {
      const result = await applyConfirmedCredit(transactionRef, provider.status);
      return {requestId: requestId, ...result};
    }
    if (["FAILED", "REJECTED", "TIMEOUT"].includes(provider.status)) {
      const transaction = snap.data();
      await recordFailedTopUp(
        transactionRef, transaction, provider.reason || provider.status,
        provider.status, {status_code: 200, body: provider.raw}
      );
      return {requestId: requestId, status: "FAILED", credited: false};
    }
    return {requestId: requestId, status: "PENDING", credited: false};
  });


  // Legacy service-payment screens use the same server-held MTN credentials.
  // These callables only initiate/check collection payments; they never credit a wallet.
  const startMtnCollectionPayment = callable(async (data, request) => {
    const uid = requireUser(request);
    const requestId = String(data.requestId || "");
    const amount = Math.round(Number(data.amount));
    const phone = normalizeMtnPhone(data.phone);
    if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(requestId) ||
        !Number.isSafeInteger(amount) || amount <= 0 || amount > 100000000) {
      throw new HttpsError("invalid-argument", "Invalid MTN payment reference or amount.");
    }
    const service = String(data.service || "");
    // Direct provider collection is disabled for app services. MTN collection
    // credentials are reserved exclusively for startWalletTopUp.
    if (service !== "wallet_topup_disabled_legacy") {
      throw new HttpsError("failed-precondition", "MTN/Orange collection is available only for MYA wallet top-ups.");
    }

    if (service === "western_union_send") {
      const baseAmount = Number(data.baseAmount);
      if (!Number.isFinite(baseAmount) || baseAmount < 10000 || baseAmount > 100000000) {
        throw new HttpsError("invalid-argument", "Western Union amount is below the service minimum.");
      }
      const [feeSnap, kycSnap] = await Promise.all([
        db.collection("fees").doc(FEE_DOC_ID).get(),
        db.collection("kyc_submissions").where("user_id", "==", uid)
          .orderBy("timestamp", "desc").limit(1).get(),
      ]);
      const kycStatus = kycSnap.empty ? "" :
        String(kycSnap.docs[0].get("kycstatus") || "").toLowerCase();
      const feePercent = feeSnap.exists ? Number(feeSnap.get("western_union")) : NaN;
      const expectedTotal = Math.round(baseAmount + baseAmount * feePercent / 100);
      if (kycStatus !== "approved") {
        throw new HttpsError("failed-precondition", "Approved KYC is required for Western Union.");
      }
      if (!Number.isFinite(feePercent) || feePercent < 0 || feePercent >= 100 ||
          amount !== expectedTotal) {
        throw new HttpsError("failed-precondition", "Western Union fee or total is invalid.");
      }
    } else {
      const baseAmount = Number(data.baseAmount ?? amount);
      const minimum = service === "bank_transfer" ? 10000 : 1;
      if (!Number.isFinite(baseAmount) || baseAmount < minimum || baseAmount > 100000000) {
        throw new HttpsError("invalid-argument", "The MTN service amount is invalid.");
      }
      if (service === "bank_transfer" && baseAmount > 10000) {
        const kycSnap = await db.collection("kyc_submissions")
          .where("user_id", "==", uid)
          .orderBy("timestamp", "desc")
          .limit(1)
          .get();
        const kycStatus = kycSnap.empty ? "" :
          String(kycSnap.docs[0].get("kycstatus") || "").toLowerCase();
        if (kycStatus !== "approved") {
          throw new HttpsError("failed-precondition", "Approved KYC is required for this amount.");
        }
      }
    }

    const token = await getMtnToken();
    let response;
    try {
      response = await fetch(MTN_BASE_URL + "/collection/v1_0/requesttopay", {
        method: "POST",
        headers: {
          "Authorization": "Bearer " + token,
          "X-Reference-Id": requestId,
          "X-Target-Environment": TARGET_ENVIRONMENT,
          "Ocp-Apim-Subscription-Key": mtnSubscriptionKey.value(),
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          amount: String(amount),
          currency: "XAF",
          externalId: requestId,
          payer: {partyIdType: "MSISDN", partyId: phone},
          payerMessage: String(data.payerMessage || "MYA Switch payment").slice(0, 100),
          payeeNote: String(data.payeeNote || "MYA Switch service payment").slice(0, 100),
        }),
      });
    } catch {
      return {requestId: requestId, status: "PENDING"};
    }

    const body = await response.json().catch(() => ({}));
    if (response.status === 202) {
      return {requestId: requestId, status: "PENDING"};
    }
    if (response.status === 409 || response.status >= 500 || response.status === 408) {
      try {
        const existing = await queryMtnStatus(requestId);
        return {requestId: requestId, status: existing.status, reason: existing.reason};
      } catch {
        return {requestId: requestId, status: "PENDING"};
      }
    }
    if (response.ok) {
      return {requestId: requestId, status: String(body.status || "PENDING").toUpperCase()};
    }
    throw new HttpsError("failed-precondition", "MTN rejected the payment request.");
  });

  const checkMtnCollectionPayment = callable(async (data, request) => {
    requireUser(request);
    const requestId = String(data.requestId || "");
    if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(requestId)) {
      throw new HttpsError("invalid-argument", "Invalid MTN payment reference.");
    }
    try {
      const provider = await queryMtnStatus(requestId);
      return {requestId: requestId, status: provider.status, reason: provider.reason};
    } catch {
      return {requestId: requestId, status: "PENDING"};
    }
  });


  const completeMtnWesternUnionSend = callable(async (data, request) => {
    const uid = requireUser(request);
    const requestId = String(data.requestId || "");
    const amount = Number(data.amount);
    const details = data.details || {};
    if (String(data.service || "") !== "wallet_funded_western_union_disabled_legacy") {
      throw new HttpsError("failed-precondition", "Provider collection is disabled for service payments. Use the MYA wallet.");
    }
    if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(requestId) ||
        !Number.isFinite(amount) || amount < 10000 || amount > 100000000) {
      throw new HttpsError("invalid-argument", "Invalid Western Union payment reference or amount.");
    }

    const recipient = String(details.recipientName || "").trim();
    const country = String(details.country || "").trim();
    const city = String(details.city || "").trim();
    const phone = String(details.phone || "").trim();
    if (!recipient || recipient.length > 120 || !country || country.length > 100 ||
        !city || city.length > 100 || !phone || phone.length > 32) {
      throw new HttpsError("invalid-argument", "Western Union recipient details are incomplete.");
    }

    const provider = await queryMtnStatus(requestId);
    if (provider.status !== "SUCCESSFUL") {
      throw new HttpsError("failed-precondition", "MTN has not confirmed this payment as successful.");
    }
    const providerTotal = Number(provider.raw && provider.raw.amount);
    const requestedTotal = Number(data.total);
    if (String(provider.raw && provider.raw.externalId || "") !== requestId ||
        String(provider.raw && provider.raw.currency || "").toUpperCase() !== "XAF" ||
        !Number.isFinite(providerTotal) || !Number.isFinite(requestedTotal) ||
        Math.round(providerTotal) !== Math.round(requestedTotal)) {
      throw new HttpsError("failed-precondition", "The confirmed MTN payment does not match this request.");
    }
    const feeSnap = await db.collection("fees").doc(FEE_DOC_ID).get();
    const configuredFeePercent = feeSnap.exists ? Number(feeSnap.get("western_union")) : NaN;
    const expectedTotal = amount + amount * configuredFeePercent / 100;
    if (!Number.isFinite(configuredFeePercent) || configuredFeePercent < 0 ||
        configuredFeePercent >= 100 || Math.round(expectedTotal) !== Math.round(providerTotal)) {
      throw new HttpsError("failed-precondition", "The confirmed Western Union amount does not match the configured fee.");
    }
    const fee = amount * configuredFeePercent / 100;
    const userRef = db.collection("users").doc(uid);
    const transactionRef = db.collection("west_union").doc(requestId);
    const kycQuery = db.collection("kyc_submissions").where("user_id", "==", uid)
      .orderBy("timestamp", "desc").limit(1);
    return db.runTransaction(async (tx) => {
      const [existing, userSnap, kycSnap] = await Promise.all([
        tx.get(transactionRef), tx.get(userRef), tx.get(kycQuery),
      ]);
      if (existing.exists) {
        const same = existing.get("user_id") === uid &&
          Number(existing.get("amount")) === amount &&
          existing.get("type") === "send" &&
          existing.get("payment_method") === "momo" &&
          existing.get("payment_reference") === requestId &&
          String(existing.get("recipient_name") || "") === recipient &&
          String(existing.get("recipient_country") || "") === country &&
          String(existing.get("recipient_city") || "") === city &&
          String(existing.get("recipient_phone") || "") === phone;
        if (!same) {
          throw new HttpsError("already-exists", "This payment reference belongs to a different request.");
        }
        return {
          transactionId: requestId,
          duplicateRequest: true,
          status: String(existing.get("status") || "pending"),
          fee: Number(existing.get("fee") || 0),
          total: Number(existing.get("total") || amount),
        };
      }
      if (!userSnap.exists) {
        throw new HttpsError("not-found", "Western Union sender profile was not found.");
      }
      const kycStatus = kycSnap.empty ? "" :
        String(kycSnap.docs[0].get("kycstatus") || "").toLowerCase();
      if (kycStatus !== "approved") {
        throw new HttpsError("failed-precondition", "Approved KYC is required for Western Union.");
      }
      const total = providerTotal;
      const fullName = String(userSnap.get("fullName") || "");
      const now = FieldValue.serverTimestamp();
      tx.create(transactionRef, {
        transactionId: requestId,
        user_id: uid,
        user_name: fullName,
        sender_name: fullName,
        sender_phone: String(userSnap.get("phone") || ""),
        sender_email: String(userSnap.get("email") || ""),
        recipient_name: recipient,
        receiver_name: recipient,
        recipient_country: country,
        recipient_city: city,
        recipient_phone: phone,
        recipient_email: String(details.email || "").trim().slice(0, 254),
        reason: String(details.reason || "").slice(0, 500),
        relation: String(details.relation || "").slice(0, 120),
        type: "send",
        amount,
        fee,
        total,
        currency: "XAF",
        fee_percent: configuredFeePercent,
        payment_method: "momo",
        payment_status: "successful",
        payment_reference: requestId,
        payout_amount: amount,
        payout_currency: "XAF",
        status: "pending",
        refunded: false,
        timestamp: now,
        created_at: now,
        updated_at: now,
      });
      return {
        transactionId: requestId,
        duplicateRequest: false,
        status: "pending",
        fee,
        total,
      };
    });
  });

  // Only wallet funding may initiate a provider collection. Legacy service-payment callables are not exported.
  return {startWalletTopUp, checkWalletTopUp};
};
