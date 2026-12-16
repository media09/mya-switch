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

function phoneDocId(phone) {
  return crypto.createHash("sha256").update(normalizePhone(phone)).digest("hex");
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
  const tokenPhone = normalizePhone(decoded.phone_number);
  if (tokenPhone !== expectedPhone) {
    throw new functions.https.HttpsError("permission-denied", "The verified phone does not match the requested number.");
  }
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
  const ipRef = collection.doc(crypto.createHash("sha256").update("ip:" + ip + ":" + hour).digest("hex"));
  const phoneRef = collection.doc(crypto.createHash("sha256").update("phone:" + phone + ":" + hour).digest("hex"));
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
    transaction.set(ipRef, { count: ipCount + 1, expiresAt });
    transaction.set(phoneRef, { count: phoneCount + 1, expiresAt });
  });
}

async function resolvePhoneOwner(phone) {
  const ownershipRef = db().collection("phone_ownership").doc(phoneDocId(phone));
  const existing = await ownershipRef.get();
  if (existing.exists && existing.data().active === true) return existing.data();

  const localCameroon = phone.startsWith("+237") ? phone.substring(4) : phone;
  const [e164Matches, localMatches] = await Promise.all([
    db().collection("users").where("verifiedPhones", "array-contains", phone).get(),
    db().collection("users").where("verifiedPhones", "array-contains", localCameroon).get(),
  ]);
  const candidates = new Map();
  [...e164Matches.docs, ...localMatches.docs].forEach((doc) => candidates.set(doc.id, doc));
  if (candidates.size > 1) {
    throw new functions.https.HttpsError("failed-precondition", "This phone number has conflicting legacy ownership records. Contact support.");
  }
  if (candidates.size === 0) return null;

  const [uid, profileDoc] = [...candidates.entries()][0];
  const profile = profileDoc.data() || {};
  const storedNumbers = Array.isArray(profile.verifiedPhones) ? profile.verifiedPhones : [];
  const isVerified = storedNumbers.some((stored) => {
    try { return normalizePhone(stored) === phone; } catch (_) { return false; }
  });
  if (!isVerified) return null;
  let role = "secondary";
  if (profile.phone) {
    try { if (normalizePhone(profile.phone) === phone) role = "primary"; } catch (_) {}
  }

  return db().runTransaction(async (transaction) => {
    const userRef = db().collection("users").doc(uid);
    const [current, freshProfile] = await Promise.all([
      transaction.get(ownershipRef),
      transaction.get(userRef),
    ]);
    if (current.exists && current.data().active === true) return current.data();
    if (!freshProfile.exists) return null;
    const freshNumbers = Array.isArray(freshProfile.data().verifiedPhones) ?
      freshProfile.data().verifiedPhones : [];
    const stillVerified = freshNumbers.some((stored) => {
      try { return normalizePhone(stored) === phone; } catch (_) { return false; }
    });
    if (!stillVerified) return null;
    transaction.set(ownershipRef, {
      userId: uid,
      phone,
      role,
      active: true,
      verifiedAt: require("firebase-admin").firestore.FieldValue.serverTimestamp(),
      updatedAt: require("firebase-admin").firestore.FieldValue.serverTimestamp(),
      migratedFromLegacyProfile: true,
    });
    return { userId: uid, phone, role, active: true };
  });
}

exports.lookupVerifiedPhone = functions
  .runWith({ enforceAppCheck: true })
  .https.onCall(async (data, context) => {
    requireAppCheck(context);
    const phone = normalizePhone(data && data.phoneNumber);
    await enforceLookupRateLimit(context, phone);
    const record = await resolvePhoneOwner(phone);
    return { registered: !!(record && record.active === true) };
  });

exports.registerVerifiedPhone = functions
  .runWith({ enforceAppCheck: true })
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

    await db().runTransaction(async (transaction) => {
      const userSnap = await transaction.get(userRef);
      const ownershipSnap = await transaction.get(ownershipRef);
      if (!userSnap.exists) {
        throw new functions.https.HttpsError("not-found", "MYA SWITCH profile not found.");
      }
      const profile = userSnap.data() || {};
      const existing = Array.isArray(profile.verifiedPhones) ? profile.verifiedPhones.map(normalizePhone) : [];
      const primaryPhone = profile.phone ? normalizePhone(profile.phone) : "";
      const currentOwner = ownershipSnap.exists ? ownershipSnap.data() : null;

      // Reject legacy profile ownership as well as claims already present in
      // the central registry. The registry transaction serializes new claims.
      const legacyVerified = await transaction.get(
        db().collection("users").where("verifiedPhones", "array-contains", phone)
      );
      const legacyPrimary = await transaction.get(
        db().collection("users").where("phone", "==", phone)
      );
      const localCameroon = phone.startsWith("+237") ? phone.substring(4) : phone;
      const legacyLocalPrimary = await transaction.get(
        db().collection("users").where("phone", "==", localCameroon)
      );
      const legacyLocalVerified = await transaction.get(
        db().collection("users").where("verifiedPhones", "array-contains", localCameroon)
      );
      if ([...legacyVerified.docs, ...legacyPrimary.docs, ...legacyLocalPrimary.docs,
        ...legacyLocalVerified.docs].some((doc) => doc.id !== uid)) {
        throw new functions.https.HttpsError("already-exists", "This phone number is already associated with another account.");
      }

      if (currentOwner && currentOwner.active === true && currentOwner.userId !== uid) {
        throw new functions.https.HttpsError("already-exists", "This phone number is already associated with another account.");
      }
      if (existing.includes(phone) && currentOwner && currentOwner.userId === uid) {
        return;
      }
      if (existing.length >= MAX_VERIFIED_PHONES) {
        throw new functions.https.HttpsError("resource-exhausted", "A maximum of three verified phone numbers is allowed.");
      }

      const primaryAlreadyRegistered = existing.some((number) => number === primaryPhone) ||
        (currentOwner && currentOwner.userId === uid && currentOwner.role === "primary");
      const role = primaryAlreadyRegistered ? "secondary" : "primary";

      if (!primaryAlreadyRegistered && phone !== primaryPhone) {
        throw new functions.https.HttpsError("failed-precondition", "Verify the primary phone number saved during registration first.");
      }
      if (primaryAlreadyRegistered && phone === primaryPhone && !existing.includes(primaryPhone)) {
        throw new functions.https.HttpsError("failed-precondition", "The primary phone ownership record is inconsistent. Contact support.");
      }

      transaction.set(ownershipRef, {
        userId: uid,
        phone,
        role,
        active: true,
        verifiedAt: require("firebase-admin").firestore.FieldValue.serverTimestamp(),
        updatedAt: require("firebase-admin").firestore.FieldValue.serverTimestamp(),
      });
      transaction.set(userRef, {
        verifiedPhones: require("firebase-admin").firestore.FieldValue.arrayUnion(phone),
        primaryPhoneVerified: role === "primary" ? true : (profile.primaryPhoneVerified === true),
        phoneVerificationUpdatedAt: require("firebase-admin").firestore.FieldValue.serverTimestamp(),
      }, { merge: true });
    });

    if (proof.uid !== uid) {
      await auth().deleteUser(proof.uid).catch((error) => {
        console.warn("Temporary phone-auth identity cleanup failed:", error.code || error.message);
      });
    }
    return { success: true, phoneNumber: phone };
  });

exports.removeVerifiedPhone = functions
  .runWith({ enforceAppCheck: true })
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
        try { return normalizePhone(stored) === phone; } catch (_) { return false; }
      });
      if (!storedPhone) {
        throw new functions.https.HttpsError("failed-precondition", "The phone ownership record is inconsistent.");
      }
      transaction.delete(ownershipRef);
      transaction.set(userRef, {
        verifiedPhones: require("firebase-admin").firestore.FieldValue.arrayRemove(storedPhone),
        phoneVerificationUpdatedAt: require("firebase-admin").firestore.FieldValue.serverTimestamp(),
      }, { merge: true });
    });

    return { success: true };
  });

exports.loginWithVerifiedPhone = functions
  .runWith({ enforceAppCheck: true })
  .https.onCall(async (data, context) => {
    requireAppCheck(context);
    const phone = normalizePhone(data && data.phoneNumber);
    const proof = await verifyPhoneProof(data && data.phoneAuthIdToken, phone);

    const ownership = await resolvePhoneOwner(phone);
    if (!ownership || ownership.active !== true || !ownership.userId) {
      throw new functions.https.HttpsError("not-found", "No MYA SWITCH account is associated with this verified number.");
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
      try { return normalizePhone(stored) === phone; } catch (_) { return false; }
    });
    if (!phoneIsVerified) {
      throw new functions.https.HttpsError("permission-denied", "This phone number is not marked as verified on the account.");
    }

    const customToken = await auth().createCustomToken(ownership.userId, {
      phoneLogin: true,
      phoneLoginAt: Date.now(),
    });
    if (proof.uid !== ownership.userId) {
      await auth().deleteUser(proof.uid).catch((error) => {
        console.warn("Temporary phone-auth identity cleanup failed:", error.code || error.message);
      });
    }
    return { customToken };
  });

exports.getVerifiedPhoneStatus = functions
  .runWith({ enforceAppCheck: true })
  .https.onCall(async (_data, context) => {
    requireAppCheck(context);
    const uid = requireAuth(context);
    const profileSnap = await db().collection("users").doc(uid).get();
    if (!profileSnap.exists) {
      throw new functions.https.HttpsError("not-found", "MYA SWITCH profile not found.");
    }
    const profile = profileSnap.data() || {};
    const phones = Array.isArray(profile.verifiedPhones) ? profile.verifiedPhones : [];
    const primaryPhone = String(profile.phone || "");
    const primaryVerified = !!primaryPhone && (phones.includes(primaryPhone) ||
      phones.some((phone) => normalizePhone(phone) === normalizePhone(primaryPhone)));
    return {
      primaryPhone,
      primaryVerified: !!primaryVerified,
      verifiedPhones: phones,
      remainingSlots: Math.max(0, MAX_VERIFIED_PHONES - phones.length),
    };
  });

exports._phoneRegistryTestUtils = { normalizePhone, phoneDocId };
