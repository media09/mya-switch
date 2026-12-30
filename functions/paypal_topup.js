const {FieldValue} = require("firebase-admin/firestore");
const crypto = require("crypto");
const {defineSecret, defineString} = require("firebase-functions/params");
const {onCall, HttpsError} = require("firebase-functions/v2/https");

const paypalClientId = defineSecret("PAYPAL_CLIENT_ID");
const paypalClientSecret = defineSecret("PAYPAL_CLIENT_SECRET");
// Public PayPal merchant account ID required by the native Android SDK; not a secret.
const paypalMerchantId = defineString("PAYPAL_MERCHANT_ID", {default: ""});
const paypalEnvironment = defineString("PAYPAL_ENVIRONMENT", {default: "sandbox"});
const paypalTopUpSigningKey = defineSecret("PAYPAL_TOPUP_SIGNING_KEY");

const FEE_DOC_ID = "FiUJtTbIkhH9GFbMdssD";
const USD_TO_XAF_RATE = 656;
const RETURN_URL = "https://mya-switch.transfluo.com/paypal/return";
const CANCEL_URL = "https://mya-switch.transfluo.com/paypal/cancel";
const FALLBACK_SCHEME_URL = "myaswitch://paypal/return";

module.exports = (admin) => {
  const db = admin.firestore();

  function topUpSignature(data, requestId) {
    const payload = JSON.stringify([
      requestId,
      data.user_id,
      Number(data.amount_xaf),
      Number(data.fee_percent),
      Number(data.fee_xaf),
      Number(data.total_xaf),
      Number(data.exchange_rate_usd_xaf),
      String(data.amount_usd),
      String(data.paypal_order_id || ""),
      String(data.status || ""),
      data.credited === true,
      String(data.paypal_capture_id || ""),
    ]);
    return crypto.createHmac("sha256", paypalTopUpSigningKey.value())
      .update(payload)
      .digest("hex");
  }

  function hasValidTopUpSignature(data, requestId) {
    if (!data || typeof data.integrity_signature !== "string") return false;
    const expected = Buffer.from(topUpSignature(data, requestId), "hex");
    const actual = Buffer.from(data.integrity_signature, "hex");
    return expected.length === actual.length && crypto.timingSafeEqual(expected, actual);
  }

  function requireUser(request) {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Sign in is required.");
    }
    return request.auth.uid;
  }

  function paypalBaseUrl() {
    return String(paypalEnvironment.value() || "sandbox").toLowerCase() === "live" ?
      "https://api-m.paypal.com" : "https://api-m.sandbox.paypal.com";
  }

  async function getPayPalAccessToken() {
    const credentials = Buffer.from(
      paypalClientId.value() + ":" + paypalClientSecret.value()
    ).toString("base64");
    const response = await fetch(paypalBaseUrl() + "/v1/oauth2/token", {
      method: "POST",
      headers: {
        "Authorization": "Basic " + credentials,
        "Content-Type": "application/x-www-form-urlencoded",
      },
      body: "grant_type=client_credentials",
    });
    const body = await response.json().catch(() => ({}));
    if (!response.ok || !body.access_token) {
      console.error("PayPal OAuth failed:", response.status, body.name || body.error);
      throw new HttpsError("unavailable", "PayPal is temporarily unavailable. Please try again.");
    }
    return body.access_token;
  }

  async function paypalRequest(path, accessToken, options = {}) {
    const response = await fetch(paypalBaseUrl() + path, {
      method: options.method || "GET",
      headers: {
        "Authorization": "Bearer " + accessToken,
        "Content-Type": "application/json",
        ...(options.requestId ? {"PayPal-Request-Id": options.requestId} : {}),
        ...(options.clientMetadataId ? {"PayPal-Client-Metadata-Id": options.clientMetadataId} : {}),
      },
      ...(options.body ? {body: JSON.stringify(options.body)} : {}),
    });
    const body = await response.json().catch(() => ({}));
    if (!response.ok) {
      console.error("PayPal API error:", response.status, JSON.stringify({
        name: body.name || null,
        message: body.message || null,
        debug_id: body.debug_id || response.headers.get("paypal-debug-id") || null,
        details: (Array.isArray(body.details) ? body.details : []).map((item) => ({
          issue: item.issue || null,
          description: item.description || null,
          field: item.field || null,
          location: item.location || null,
        })),
      }));
      throw new HttpsError("unavailable", "PayPal could not process this request. Please try again.");
    }
    return body;
  }

  function formatUsdFromXaf(amountXaf) {
    const cents = Math.ceil(amountXaf * 100 / USD_TO_XAF_RATE);
    return (cents / 100).toFixed(2);
  }

  async function readWalletFeePercent() {
    const feeSnap = await db.collection("fees").doc(FEE_DOC_ID).get();
    const rawFee = feeSnap.exists ? feeSnap.get("wallet") : null;
    const feePercent = rawFee == null ? 2 : Number(rawFee);
    if (!Number.isFinite(feePercent) || feePercent < 0 || feePercent >= 100) {
      throw new HttpsError("failed-precondition", "Wallet fee configuration is unavailable.");
    }
    return feePercent;
  }

  const paypalGetMobileConfig = onCall({
    secrets: [paypalClientId],
  }, async (request) => {
    requireUser(request);
    const environment = String(paypalEnvironment.value() || "sandbox").toLowerCase() === "live" ?
      "live" : "sandbox";
    const merchantId = paypalMerchantId.value().trim();
    if (!merchantId) {
      throw new HttpsError("failed-precondition", "PayPal merchant account configuration is missing.");
    }
    const feePercent = await readWalletFeePercent();
    return {
      clientId: paypalClientId.value(),
      merchantId,
      feePercent,
      environment,
      returnUrl: RETURN_URL,
      cancelUrl: CANCEL_URL,
      fallbackSchemeUrl: FALLBACK_SCHEME_URL,
    };
  });

  const paypalCreateTopUpOrder = onCall({
    secrets: [paypalClientId, paypalClientSecret, paypalTopUpSigningKey],
  }, async (request) => {
    const uid = requireUser(request);
    const requestId = String(request.data && request.data.requestId || "");
    const amountXaf = Number(request.data && request.data.amountXaf);
    const clientMetadataId = String(request.data && request.data.clientMetadataId || "").trim();
    const payeeMerchantId = paypalMerchantId.value().trim();
    if (!payeeMerchantId) {
      throw new HttpsError("failed-precondition", "PayPal merchant account configuration is missing.");
    }
    if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(requestId)) {
      throw new HttpsError("invalid-argument", "Invalid top-up reference.");
    }
    if (!Number.isSafeInteger(amountXaf) || amountXaf <= 0) {
      throw new HttpsError("invalid-argument", "Enter a valid whole XAF amount.");
    }

    const topUpRef = db.collection("paypal_wallet_topups").doc(requestId);
    const existing = await topUpRef.get();
    if (existing.exists) {
      const data = existing.data();
      if (!hasValidTopUpSignature(data, requestId)) {
        throw new HttpsError("failed-precondition", "PayPal top-up integrity check failed.");
      }
      if (data.user_id !== uid || Number(data.amount_xaf) !== amountXaf) {
        throw new HttpsError("already-exists", "This top-up reference is already in use.");
      }
      if (data.paypal_order_id) {
        return {
          requestId,
          orderId: data.paypal_order_id,
          amountXaf: data.amount_xaf,
          feeXaf: data.fee_xaf,
          totalXaf: data.total_xaf,
          amountUsd: data.amount_usd,
          feePercent: data.fee_percent,
          rate: USD_TO_XAF_RATE,
          status: data.status,
        };
      }
      throw new HttpsError("aborted", "This payment request is already being prepared. Please try again shortly.");
    }

    const userRef = db.collection("users").doc(uid);
    const userSnap = await userRef.get();
    if (!userSnap.exists) {
      throw new HttpsError("failed-precondition", "User profile was not found.");
    }

    const feePercent = await readWalletFeePercent();
    const feeXaf = amountXaf * feePercent / 100;
    // Match MTN exactly: total is the requested XAF amount plus the configured percentage fee.
    const totalXaf = amountXaf + feeXaf;
    const amountUsd = formatUsdFromXaf(totalXaf);
    if (Number(amountUsd) <= 0) {
      throw new HttpsError("invalid-argument", "The top-up amount is too small for PayPal.");
    }

    const now = FieldValue.serverTimestamp();
    const initialRecord = {
      user_id: uid,
      provider: "PAYPAL",
      currency: "USD",
      wallet_currency: "XAF",
      amount_xaf: amountXaf,
      fee_percent: feePercent,
      fee_xaf: feeXaf,
      total_xaf: totalXaf,
      exchange_rate_usd_xaf: USD_TO_XAF_RATE,
      amount_usd: amountUsd,
      status: "CREATING",
      payment_status: "CREATING",
      credited: false,
      created_at: now,
      updated_at: now,
    };
    initialRecord.integrity_signature = topUpSignature(initialRecord, requestId);
    await topUpRef.create(initialRecord);

    try {
      const accessToken = await getPayPalAccessToken();
      const order = await paypalRequest("/v2/checkout/orders", accessToken, {
        method: "POST",
        requestId,
        clientMetadataId,
        body: {
          intent: "CAPTURE",
          payment_source: {
            paypal: {
              experience_context: {
                return_url: RETURN_URL,
                cancel_url: CANCEL_URL,
                user_action: "PAY_NOW",
                shipping_preference: "NO_SHIPPING",
              },
            },
          },
          purchase_units: [{
            payee: {merchant_id: payeeMerchantId},
            reference_id: requestId,
            custom_id: requestId,
            invoice_id: "MYA-" + requestId,
            description: "MYA SWITCH wallet top-up",
            amount: {
              currency_code: "USD",
              value: amountUsd,
            },
          }],
        },
      });
      if (!order.id || !["CREATED", "PAYER_ACTION_REQUIRED"].includes(order.status)) {
        throw new Error("PayPal did not return a valid order.");
      }
      const pendingRecord = {
        user_id: uid,
        amount_xaf: amountXaf,
        fee_percent: feePercent,
        fee_xaf: feeXaf,
        total_xaf: totalXaf,
        exchange_rate_usd_xaf: USD_TO_XAF_RATE,
        amount_usd: amountUsd,
        paypal_order_id: order.id,
        status: "PENDING_APPROVAL",
        credited: false,
      };
      await topUpRef.set({
        paypal_order_id: order.id,
        status: "PENDING_APPROVAL",
        payment_status: "PENDING_APPROVAL",
        integrity_signature: topUpSignature(pendingRecord, requestId),
        updated_at: FieldValue.serverTimestamp(),
      }, {merge: true});
      return {
        requestId,
        orderId: order.id,
        amountXaf,
        feeXaf,
        totalXaf,
        amountUsd,
        feePercent,
        rate: USD_TO_XAF_RATE,
        status: "PENDING_APPROVAL",
      };
    } catch (error) {
      const currentSnap = await topUpRef.get();
      const currentData = currentSnap.exists ? currentSnap.data() : initialRecord;
      const keepRecoverable = Boolean(currentData.paypal_order_id);
      const nextStatus = keepRecoverable ? "PENDING_APPROVAL" : "FAILED";
      const failedRecord = {...currentData, status: nextStatus};
      await topUpRef.set({
        status: nextStatus,
        payment_status: nextStatus,
        failure_reason: keepRecoverable ?
          "PayPal order was created; approval or confirmation is still recoverable." :
          "PayPal order creation failed.",
        integrity_signature: topUpSignature(failedRecord, requestId),
        updated_at: FieldValue.serverTimestamp(),
      }, {merge: true});
      if (error instanceof HttpsError) throw error;
      console.error("PayPal order creation failed:", error.message);
      throw new HttpsError("unavailable", "Unable to start PayPal checkout. No wallet credit was made.");
    }
  });

  const paypalCaptureTopUpOrder = onCall({
    secrets: [paypalClientId, paypalClientSecret, paypalTopUpSigningKey],
  }, async (request) => {
    const uid = requireUser(request);
    const requestId = String(request.data && request.data.requestId || "");
    const orderId = String(request.data && request.data.orderId || "");
    if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(requestId) ||
        !/^[A-Z0-9]{8,}$/i.test(orderId)) {
      throw new HttpsError("invalid-argument", "Invalid PayPal payment reference.");
    }

    const topUpRef = db.collection("paypal_wallet_topups").doc(requestId);
    const topUpSnap = await topUpRef.get();
    if (!topUpSnap.exists || topUpSnap.get("user_id") !== uid ||
        topUpSnap.get("paypal_order_id") !== orderId) {
      throw new HttpsError("not-found", "PayPal top-up was not found.");
    }
    if (!hasValidTopUpSignature(topUpSnap.data(), requestId)) {
      throw new HttpsError("failed-precondition", "PayPal top-up integrity check failed.");
    }
    if (topUpSnap.get("credited") === true) {
      return {status: "SUCCESSFUL", credited: true, alreadyCredited: true};
    }
    if (topUpSnap.get("status") === "FAILED") {
      throw new HttpsError("failed-precondition", "This PayPal payment has failed.");
    }

    const accessToken = await getPayPalAccessToken();
    let order = await paypalRequest("/v2/checkout/orders/" + encodeURIComponent(orderId), accessToken);
    if (order.status === "APPROVED") {
      try {
        await paypalRequest("/v2/checkout/orders/" + encodeURIComponent(orderId) + "/capture",
          accessToken, {method: "POST", requestId: requestId + "-capture", body: {}});
      } catch (captureError) {
        order = await paypalRequest("/v2/checkout/orders/" + encodeURIComponent(orderId), accessToken);
        if (order.status !== "COMPLETED") throw captureError;
      }
      if (order.status !== "COMPLETED") {
        order = await paypalRequest("/v2/checkout/orders/" + encodeURIComponent(orderId), accessToken);
      }
    }
    if (order.status === "VOIDED") {
      const voidedRecord = {
        ...topUpSnap.data(),
        status: "FAILED",
      };
      await topUpRef.set({
        status: "FAILED",
        payment_status: "FAILED",
        failure_reason: "PayPal order was voided.",
        integrity_signature: topUpSignature(voidedRecord, requestId),
        updated_at: FieldValue.serverTimestamp(),
      }, {merge: true});
      return {status: "FAILED", credited: false};
    }
    if (order.status !== "COMPLETED") {
      return {status: "PENDING", credited: false};
    }

    const expectedUsd = String(topUpSnap.get("amount_usd"));
    const purchaseUnits = Array.isArray(order.purchase_units) ? order.purchase_units : [];
    const purchaseUnit = purchaseUnits.length === 1 ? purchaseUnits[0] : null;
    const captures = purchaseUnit && purchaseUnit.payments &&
      Array.isArray(purchaseUnit.payments.captures) ? purchaseUnit.payments.captures : [];
    const capture = captures.length === 1 ? captures[0] : null;

    // Fail closed: only the exact PayPal order, purchase unit and completed capture
    // created for this signed top-up may authorize a wallet credit.
    if (order.id !== orderId || order.intent !== "CAPTURE" ||
        order.status !== "COMPLETED" || !purchaseUnit || !capture ||
        capture.status !== "COMPLETED" || !capture.id ||
        !capture.amount || capture.amount.currency_code !== "USD" ||
        capture.amount.value !== expectedUsd ||
        !purchaseUnit.amount || purchaseUnit.amount.currency_code !== "USD" ||
        purchaseUnit.amount.value !== expectedUsd ||
        purchaseUnit.reference_id !== requestId ||
        purchaseUnit.custom_id !== requestId ||
        !purchaseUnit.payee ||
        purchaseUnit.payee.merchant_id !== paypalMerchantId.value()) {
      throw new HttpsError("failed-precondition", "PayPal has not confirmed the exact payment. Your wallet has not been credited.");
    }

    const result = await db.runTransaction(async (tx) => {
      const current = await tx.get(topUpRef);
      if (!current.exists || current.get("user_id") !== uid ||
          current.get("paypal_order_id") !== orderId) {
        throw new HttpsError("not-found", "PayPal top-up was not found.");
      }
      if (!hasValidTopUpSignature(current.data(), requestId)) {
        throw new HttpsError("failed-precondition", "PayPal top-up integrity check failed.");
      }
      if (current.get("credited") === true) {
        return {status: "SUCCESSFUL", credited: true, alreadyCredited: true};
      }
      if (current.get("status") !== "PENDING_APPROVAL") {
        throw new HttpsError("failed-precondition", "This PayPal top-up is not in an eligible state for credit.");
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
      const amountXafToCredit = Number(current.get("amount_xaf"));
      if (!Number.isSafeInteger(amountXafToCredit) || amountXafToCredit <= 0) {
        throw new HttpsError("failed-precondition", "Wallet credit amount is invalid.");
      }
      const timestamp = FieldValue.serverTimestamp();
      const historyRef = db.collection("fund_transactions").doc("paypal_" + requestId);
      const existingHistory = await tx.get(historyRef);
      if (existingHistory.exists) {
        throw new HttpsError("already-exists", "A PayPal credit history record already exists. Manual reconciliation is required.");
      }
      tx.create(historyRef, {
        user_id: uid,
        sender_name: String(userSnap.get("fullName") || "PayPal"),
        receiver_name: "MY AFRIQUE",
        sender: "PayPal",
        receiver: "MY AFRIQUE",
        amount: amountXafToCredit,
        fee: Number(current.get("fee_xaf") || 0),
        total: Number(current.get("total_xaf") || 0),
        currency: "XAF",
        provider: "PAYPAL",
        provider_reference: orderId,
        transactionId: "paypal_" + requestId,
        status: "SUCCESSFUL",
        payment_status: "SUCCESSFUL",
        credited: true,
        timestamp: timestamp,
      });
      tx.update(userRef, {account_balance: balance + amountXafToCredit});
      const successfulRecord = {
        ...current.data(),
        status: "SUCCESSFUL",
        credited: true,
        paypal_capture_id: capture.id || "",
      };
      tx.update(topUpRef, {
        status: "SUCCESSFUL",
        payment_status: "SUCCESSFUL",
        paypal_capture_id: capture.id || null,
        paypal_capture_status: capture.status,
        credited: true,
        integrity_signature: topUpSignature(successfulRecord, requestId),
        credited_at: timestamp,
        updated_at: timestamp,
      });
      return {status: "SUCCESSFUL", credited: true, alreadyCredited: false};
    });
    return result;
  });

  const paypalListPendingTopUps = onCall({
    secrets: [paypalTopUpSigningKey],
  }, async (request) => {
    const uid = requireUser(request);
    const snapshot = await db.collection("paypal_wallet_topups")
      .where("user_id", "==", uid)
      .limit(20)
      .get();
    return {
      items: snapshot.docs
        .filter((doc) => doc.get("credited") !== true &&
          doc.get("status") !== "FAILED" && Boolean(doc.get("paypal_order_id")) &&
          hasValidTopUpSignature(doc.data(), doc.id))
        .map((doc) => ({
          requestId: doc.id,
          orderId: doc.get("paypal_order_id"),
          status: doc.get("status"),
        })),
    };
  });

  return {
    paypalGetMobileConfig,
    paypalCreateTopUpOrder,
    paypalCaptureTopUpOrder,
    paypalListPendingTopUps,
  };
};
