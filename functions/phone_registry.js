"use strict";

const crypto = require("crypto");
const functions = require("firebase-functions");

const db = () => require("firebase-admin").firestore();
const auth = () => require("firebase-admin").auth();
const MAX_VERIFIED_PHONES = 3;

function normalizePhone(value) {
  let phone = String(value || "").trim().replace(/[()\s.-]/g, "");
  if (/^\d{9}$/.test(phone)) phone = "+237" + phone;
  else if (/^237\d{9}$/.test(phone)) phone = "+" + phone;
  if (!/^\+[1-9]\d{7,14}$/.test(phone)) {
    throw new functions.https.HttpsError("invalid-argument", "Enter a valid phone number in international format.");
  }
  return phone;
}

function getPhoneRegistrationRole(primaryPhone, phone, activeOwned) {
  const primaryRecord = activeOwned.find((record) => record.role === "primary");
  const alreadyOwnsPrimary = !!primaryRecord;
  if (primaryRecord && normalizePhone(primaryRecord.phone) !== primaryPhone) {
    throw new functions.https.HttpsError("failed-precondition", "The primary phone ownership record does not match your profile. Contact support.");
  }
  if (activeOwned.length >= MAX_VERIFIED_PHONES) {
    throw new functions.https.HttpsError("resource-exhausted", "A maximum of three verified phone numbers is allowed.");
  }
  if (!alreadyOwnsPrimary && (!primaryPhone || phone !== primaryPhone)) {
    throw new functions.https.HttpsError("failed-precondition", "Verify the primary phone number saved during registration first.");
  }
  if (alreadyOwnsPrimary && phone === primaryPhone) {
    throw new functions.https.HttpsError("already-exists", "The primary phone number is already verified on this account.");
  }
  return alreadyOwnsPrimary ? "secondary" : "primary";
}

function phoneProofDocId(idToken) {
  return crypto.createHmac("sha256", process.env.PHONE_REGISTRY_HMAC_KEY)
    .update("proof:" + idToken)
    .digest("hex");
}

function phoneDocId(phone) {
  const secret = process.env.PHONE_REGISTRY_HMAC_KEY;
  if (!secret || secret.length < 32) {
    throw new functions.https.HttpsError("failed-precondition", "Phone registry secret is not configured.");
  }
  return crypto.createHmac("sha256", secret).update(normalizePhone(phone)).digest("hex");
}

function requireAppCheck(context) {
  if (!context.app) {
    throw new functions.https.HttpsError("failed-precondition", "App verification is required.");
  }
}

function requireAuth(context) {
  if (!context.auth || !context.auth.uid) {
    throw new functions.https.HttpsError("unauthenticated", "Sign in to manage phone numbers.");
  }
  return context.auth.uid;
}

function validatePhoneTokenClaims(decoded, expectedPhone, nowSeconds = Date.now() / 1000) {
  const tokenPhone = normalizePhone(decoded.phone_number);
  const signInProvider = decoded.firebase && decoded.firebase.sign_in_provider;
  if (signInProvider !== "phone") {
    throw new functions.https.HttpsError("permission-denied", "A fresh phone authentication is required.");
  }
  const authTime = Number(decoded.auth_time || 0);
  const authAgeSeconds = nowSeconds - authTime;
  if (!authTime || authAgeSeconds < -60 || authAgeSeconds > 300) {
    throw new functions.https.HttpsError("permission-denied", "The phone verification proof is too old. Request a new code.");
  }
  if (tokenPhone !== expectedPhone) {
    throw new functions.https.HttpsError("permission-denied", "The verified phone does not match the requested number.");
  }
  return decoded;
}

async function verifyPhoneProof(idToken, expectedPhone) {
  if (typeof idToken !== "string" || idToken.length < 20) {
    throw new functions.https.HttpsError("invalid-argument", "A verified phone session is required.");
  }
  let decoded;
  try {
    decoded = await auth().verifyIdToken(idToken, true);
  } catch (_) {
    throw new functions.https.HttpsError("permission-denied", "The phone verification session is invalid or expired.");
  }
  validatePhoneTokenClaims(decoded, expectedPhone);
  const proofRef = db().collection("phone_proof_uses").doc(phoneProofDocId(idToken));
  await db().runTransaction(async (transaction) => {
    const proofSnap = await transaction.get(proofRef);
    if (proofSnap.exists) {
      throw new functions.https.HttpsError("failed-precondition", "This phone verification proof has already been used. Request a new code.");
    }
    const timestamp = require("firebase-admin").firestore.FieldValue.serverTimestamp();
    const expiresAt = new Date((Number(decoded.exp) || (Date.now() / 1000 + 600)) * 1000);
    transaction.create(proofRef, {
      uid: decoded.uid,
      phone: expectedPhone,
      usedAt: timestamp,
      expiresAt,
    });
  });
  return decoded;
}

function isEmailPasswordAccount(userRecord) {
  return (userRecord.providerData || []).some((provider) => provider.providerId === "password");
}

async function enforceLookupRateLimit(context, phone) {
  const ip = String(context.rawRequest && context.rawRequest.ip || "");
  if (!ip) {
    throw new functions.https.HttpsError("failed-precondition", "Unable to validate this request. Please try again.");
  }
  const hour = Math.floor(Date.now() / 3600000);
  const collection = db().collection("phone_lookup_limits");
  const ipRef = collection.doc(crypto.createHmac("sha256", process.env.PHONE_REGISTRY_HMAC_KEY).update("ip:" + ip + ":" + hour).digest("hex"));
  const phoneRef = collection.doc(crypto.createHmac("sha256", process.env.PHONE_REGISTRY_HMAC_KEY).update("phone:" + phone + ":" + hour).digest("hex"));
  await db().runTransaction(async (transaction) => {
    const [ipSnap, phoneSnap] = await Promise.all([
      transaction.get(ipRef),
      transaction.get(phoneRef),
    ]);
    const ipCount = ipSnap.exists ? Number(ipSnap.data().count || 0) : 0;
    const phoneCount = phoneSnap.exists ? Number(phoneSnap.data().count || 0) : 0;
    if (ipCount >= 20 || phoneCount >= 4) {
      throw new functions.https.HttpsError("resource-exhausted", "Too many phone checks. Please try again later.");
    }
    const expiresAt = new Date((hour + 2) * 3600000);
    transaction.set(ipRef, {count: ipCount + 1, expiresAt});
    transaction.set(phoneRef, {count: phoneCount + 1, expiresAt});
  });
}

exports.lookupVerifiedPhone = functions
  .runWith({enforceAppCheck: true, secrets: ["PHONE_REGISTRY_HMAC_KEY"]})
  .https.onCall(async (data, context) => {
    requireAppCheck(context);
    const phone = normalizePhone(data && data.phoneNumber);
    await enforceLookupRateLimit(context, phone);
    const snap = await db().collection("phone_ownership").doc(phoneDocId(phone)).get();
    const record = snap.exists ? snap.data() : null;
    if (!record || record.active !== true || !record.userId) {
      return {registered: false};
    }
    // Do not send an SMS to an account that cannot yet sign in because its
    // email/password registration has not been verified.
    try {
      const userRecord = await auth().getUser(record.userId);
      if (isEmailPasswordAccount(userRecord) && !userRecord.emailVerified) {
        return {registered: false};
      }
    } catch (_) {
      return {registered: false};
    }
    return {registered: true};
  });

exports.registerVerifiedPhone = functions
  .runWith({enforceAppCheck: true, secrets: ["PHONE_REGISTRY_HMAC_KEY"]})
  .https.onCall(async (data, context) => {
    requireAppCheck(context);
    const uid = requireAuth(context);
    const phone = normalizePhone(data && data.phoneNumber);
    const userRef = db().collection("users").doc(uid);
    const ownershipRef = db().collection("phone_ownership").doc(phoneDocId(phone));
    const userRecord = await auth().getUser(uid);
    if (isEmailPasswordAccount(userRecord) && !userRecord.emailVerified) {
      throw new functions.https.HttpsError("failed-precondition", "Verify your email before managing phone numbers.");
    }

    const proof = await verifyPhoneProof(data && data.phoneAuthIdToken, phone);
    let deleteTemporaryIdentity = false;
    if (proof.uid !== uid) {
      const phoneIdentityProfile = await db().collection("users").doc(proof.uid).get();
      if (phoneIdentityProfile.exists) {
        throw new functions.https.HttpsError("already-exists", "This phone identity is already attached to another MYA SWITCH account.");
      }
      deleteTemporaryIdentity = true;
    }

    try {
    await db().runTransaction(async (transaction) => {
      const userSnap = await transaction.get(userRef);
      const ownershipSnap = await transaction.get(ownershipRef);
      if (!userSnap.exists) {
        throw new functions.https.HttpsError("not-found", "MYA SWITCH profile not found.");
      }
      const profile = userSnap.data() || {};
      const primaryPhone = profile.phone ? normalizePhone(profile.phone) : "";
      const currentOwner = ownershipSnap.exists ? ownershipSnap.data() : null;
      const ownedQuery = await transaction.get(
        db().collection("phone_ownership").where("userId", "==", uid)
      );
      const activeOwned = ownedQuery.docs.filter((doc) => doc.data().active === true);
      if (currentOwner && currentOwner.active === true && currentOwner.userId !== uid) {
        throw new functions.https.HttpsError("already-exists", "This phone number is already associated with another account.");
      }
      if (currentOwner && currentOwner.active === true && currentOwner.userId === uid) {
        return;
      }

      const role = getPhoneRegistrationRole(
        primaryPhone,
        phone,
        activeOwned.map((doc) => doc.data()),
      );

      const timestamp = require("firebase-admin").firestore.FieldValue.serverTimestamp();
      transaction.set(ownershipRef, {
        userId: uid,
        phone,
        role,
        active: true,
        verifiedAt: timestamp,
        updatedAt: timestamp,
        releasedAt: null,
        releasedBy: null,
      });
      transaction.set(ownershipRef.collection("history").doc(), {
        userId: uid,
        phone,
        role,
        action: "claimed",
        createdAt: timestamp,
      });
      transaction.set(userRef, {
        verifiedPhones: require("firebase-admin").firestore.FieldValue.arrayUnion(phone),
        primaryPhoneVerified: role === "primary" ? true : (profile.primaryPhoneVerified === true),
        phoneVerificationUpdatedAt: require("firebase-admin").firestore.FieldValue.serverTimestamp(),
      }, {merge: true});
    });
    return {success: true, phoneNumber: phone};
    } finally {
      if (deleteTemporaryIdentity) {
        await auth().deleteUser(proof.uid).catch((error) => {
          console.warn("Temporary phone-auth identity cleanup failed:", error.code || error.message);
        });
      }
    }
  });

exports.removeVerifiedPhone = functions
  .runWith({enforceAppCheck: true, secrets: ["PHONE_REGISTRY_HMAC_KEY"]})
  .https.onCall(async (data, context) => {
    requireAppCheck(context);
    const uid = requireAuth(context);
    const phone = normalizePhone(data && data.phoneNumber);
    const userRef = db().collection("users").doc(uid);
    const ownershipRef = db().collection("phone_ownership").doc(phoneDocId(phone));

    await db().runTransaction(async (transaction) => {
      const userSnap = await transaction.get(userRef);
      const ownershipSnap = await transaction.get(ownershipRef);
      if (!userSnap.exists || !ownershipSnap.exists) {
        throw new functions.https.HttpsError("not-found", "This phone number is not registered to your account.");
      }
      const profile = userSnap.data() || {};
      const ownership = ownershipSnap.data() || {};
      if (ownership.userId !== uid || ownership.active !== true) {
        throw new functions.https.HttpsError("permission-denied", "You do not own this phone number.");
      }
      if (ownership.role === "primary" || (profile.phone && normalizePhone(profile.phone) === phone)) {
        throw new functions.https.HttpsError("failed-precondition", "The primary phone cannot be removed. Replace it through account recovery first.");
      }
      const verifiedPhones = Array.isArray(profile.verifiedPhones) ? profile.verifiedPhones : [];
      const storedPhone = verifiedPhones.find((stored) => {
        try {
          return normalizePhone(stored) === phone;
        } catch (_) {
          return false;
        }
      });
      if (!storedPhone) {
        throw new functions.https.HttpsError("failed-precondition", "The phone ownership record is inconsistent.");
      }
      const timestamp = require("firebase-admin").firestore.FieldValue.serverTimestamp();
      transaction.set(ownershipRef, {
        active: false,
        releasedAt: timestamp,
        releasedBy: uid,
        updatedAt: timestamp,
      }, {merge: true});
      transaction.set(ownershipRef.collection("history").doc(), {
        userId: uid,
        phone,
        role: ownership.role,
        action: "released",
        createdAt: timestamp,
      });
      transaction.set(userRef, {
        verifiedPhones: require("firebase-admin").firestore.FieldValue.arrayRemove(storedPhone),
        phoneVerificationUpdatedAt: timestamp,
      }, {merge: true});
    });

    return {success: true};
  });

exports.loginWithVerifiedPhone = functions
  .runWith({enforceAppCheck: true, secrets: ["PHONE_REGISTRY_HMAC_KEY"]})
  .https.onCall(async (data, context) => {
    requireAppCheck(context);
    const phone = normalizePhone(data && data.phoneNumber);
    const proof = await verifyPhoneProof(data && data.phoneAuthIdToken, phone);
    const phoneIdentityProfile = await db().collection("users").doc(proof.uid).get();
    const deleteTemporaryIdentity = !phoneIdentityProfile.exists;

    try {
      const ownershipSnap = await db().collection("phone_ownership").doc(phoneDocId(phone)).get();
      const ownership = ownershipSnap.exists ? ownershipSnap.data() : null;
      if (!ownership || ownership.active !== true || !ownership.userId) {
        throw new functions.https.HttpsError("not-found", "No MYA SWITCH account is associated with this verified number.");
      }

      if (proof.uid !== ownership.userId && phoneIdentityProfile.exists) {
        throw new functions.https.HttpsError("failed-precondition", "This phone identity is attached to a different MYA SWITCH account. Contact support.");
      }
      const userRecord = await auth().getUser(ownership.userId);
      if (isEmailPasswordAccount(userRecord) && !userRecord.emailVerified) {
        throw new functions.https.HttpsError("failed-precondition", "Verify your account email before signing in.");
      }
      const profileSnap = await db().collection("users").doc(ownership.userId).get();
      if (!profileSnap.exists) {
        throw new functions.https.HttpsError("not-found", "The MYA SWITCH profile for this number is unavailable.");
      }
      const verifiedPhones = Array.isArray(profileSnap.data().verifiedPhones) ? profileSnap.data().verifiedPhones : [];
      const phoneIsVerified = verifiedPhones.some((stored) => {
        try {
          return normalizePhone(stored) === phone;
        } catch (_) {
          return false;
        }
      });
      if (!phoneIsVerified) {
        throw new functions.https.HttpsError("permission-denied", "This phone number is not marked as verified on the account.");
      }

      const customToken = await auth().createCustomToken(ownership.userId, {
        phoneLogin: true,
        phoneLoginAt: Date.now(),
      });
      return {customToken};
    } finally {
      if (deleteTemporaryIdentity) {
        await auth().deleteUser(proof.uid).catch((error) => {
          console.warn("Temporary phone-auth identity cleanup failed:", error.code || error.message);
        });
      }
    }
  });

exports.getVerifiedPhoneStatus = functions
  .runWith({enforceAppCheck: true})
  .https.onCall(async (_data, context) => {
    requireAppCheck(context);
    const uid = requireAuth(context);
    const profileSnap = await db().collection("users").doc(uid).get();
    if (!profileSnap.exists) {
      throw new functions.https.HttpsError("not-found", "MYA SWITCH profile not found.");
    }
    const owned = await db().collection("phone_ownership").where("userId", "==", uid).get();
    const records = owned.docs.map((doc) => doc.data()).filter((record) => record.active === true);
    const primaryPhone = String(profileSnap.data().phone || "");
    let normalizedPrimaryPhone = "";
    try {
      if (primaryPhone) normalizedPrimaryPhone = normalizePhone(primaryPhone);
    } catch (_) {
      // Invalid legacy profile values remain unverified until corrected.
    }
    const primaryVerified = records.some((record) => {
      if (record.role !== "primary") return false;
      try {
          return normalizePhone(record.phone) === normalizedPrimaryPhone;
        } catch (_) {
          return false;
        }
    });
    return {
      primaryPhone,
      primaryVerified,
      verifiedPhones: records.map((record) => record.phone),
      remainingSlots: Math.max(0, MAX_VERIFIED_PHONES - records.length),
    };
  });

Object.defineProperty(exports, "_phoneRegistryTestUtils", {
  value: {normalizePhone, phoneDocId, phoneProofDocId, getPhoneRegistrationRole, validatePhoneTokenClaims},
  enumerable: false,
});
