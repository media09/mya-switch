# Verified phone registry — deployment requirements

## User-visible behavior

- Email/password sign-up does not send an SMS. The phone entered in the profile is stored as an unverified primary number.
- The primary number must be verified before any additional number can be managed.
- The server permits at most three active verified numbers per account, primary included.
- Secondary numbers are verified independently and never replace the primary Firebase Auth phone credential.
- Phone login performs a server preflight before requesting an SMS. Only a number in the server-owned registry proceeds to OTP.
- After OTP proof, the server issues a Firebase custom token for the existing MYA SWITCH UID. Unknown numbers do not receive a MYA account session.
- Temporary phone-auth identities used to prove possession are deleted server-side after successful exchange when they are not the canonical account UID.

## Required secret

The registry document IDs use HMAC-SHA256 so phone numbers cannot be recovered by brute-forcing an ordinary SHA-256 document ID.

Before deploying the phone callables, create a random secret of at least 32 characters:

\`\`\`bash
firebase functions:secrets:set PHONE_REGISTRY_HMAC_KEY
\`\`\`

Store the value in Secret Manager only. Do not commit it, place it in Flutter, or paste it into chat. The secret is bound to the phone registry callables through \`runWith({ secrets: [...] })\`.

## Required Firebase configuration

1. Firebase App Check must be configured and enforced for the Android/iOS applications. The phone registry callables reject requests without a valid App Check token.
2. Enable Phone provider in Firebase Authentication.
3. Ensure the deployed Functions runtime is Node.js 22 and the Firebase Functions SDK version in \`functions/package.json\` is installed.
4. The app must use the same Firebase project for the named secondary Firebase Auth app and the default app.
5. Deploy only after reviewing the Firestore security rules described below.

## Critical Firestore rules gate

The repository has no tracked complete \`firestore.rules\` file and \`firebase.json\` currently does not configure Firestore rules. The existing security audit documents an owner-provided authenticated catch-all grant. Firestore allow rules are OR-combined; a narrow rule cannot override a broad catch-all allow.

The new collections are:

- \`phone_ownership\`: server-only ownership registry; clients must have no read, create, update, or delete access.
- \`phone_lookup_limits\`: server-only rate-limit counters; clients must have no read, create, update, or delete access.

**Do not deploy this feature while the live Firestore rules still allow authenticated clients to write arbitrary documents.** A client able to forge \`phone_ownership\` could impersonate a phone owner. The live rules must first be retrieved, audited, and safely amended without breaking existing MYA SWITCH data access. This repository-only change does not modify or deploy live rules.

## Legacy verified phone data

Older app versions stored verified numbers in \`users.verifiedPhones\` and could replace the Firebase Auth phone credential while adding numbers. Those profile arrays are not trusted as proof of ownership. A number must be verified again to enter the new server-owned registry. This prevents a client-writable profile field from being treated as an authentication authority. Existing legacy numbers remain in the profile for display/history until the user completes the new verification flow; they are not accepted for phone login before re-verification.

## Functions

- \`lookupVerifiedPhone\`: App Check protected, rate-limited preflight.
- \`registerVerifiedPhone\`: authenticated account + verified phone proof; transactionally reserves primary/secondary ownership and enforces the three-number cap.
- \`removeVerifiedPhone\`: authenticated owner only; primary number cannot be removed.
- \`loginWithVerifiedPhone\`: verified phone proof + registry ownership; returns a custom token for the canonical account UID.
- \`getVerifiedPhoneStatus\`: returns the server-owned number list and primary verification state.

## Validation still required before production

- Run \`npm ci && npm test && npm run lint\` in \`functions/\`.
- Run \`flutter pub get && flutter analyze && flutter test\`.
- Test Android and iOS SMS flows with Firebase test numbers and then controlled real-device tests.
- Test concurrency: two accounts attempting the same phone, retries, expired OTPs, wrong OTPs, and removal/re-claim.
- Verify App Check on both default and named Firebase Auth app usage.
- Verify live Firestore rules deny all client access to both server-only collections.
- Only then deploy the new callables and release the mobile app.
