# MYA Switch financial server protections

These callable Cloud Functions replace the client-side withdrawal PIN check and provide server-authorized settlement for Western Union receive requests and wallet withdrawals.

## What is protected

- Withdrawal PINs are HMAC-SHA256 digests stored in Firebase Authentication custom claims. The HMAC key is a Firebase Secret Manager secret (PIN_PEPPER), so a copied digest cannot be used for an offline four-digit PIN search. Keep this secret stable; rotating it invalidates existing PIN hashes and requires a coordinated PIN reset.
- Legacy plaintext users/{uid}.pin values are migrated by migrateLegacyWithdrawalPin and deleted from the user profile before the withdrawal screen loads profile data. The app also migrates when opening the PIN settings screen.
- Failed PIN attempts are kept in an atomic private subcollection document under the existing user profile, not in local SharedPreferences. The rules addendum blocks direct client access.
- createWithdrawal verifies the PIN on the server, enforces a five-attempt/15-minute lock, reads the authoritative fees/FiUJtTbIkhH9GFbMdssD.fund_local rate, and atomically reserves the wallet balance and creates the existing withdrawals document. A client request ID makes retries idempotent.
- adminVerifyWesternUnionReceive only credits a wallet after an administrator explicitly confirms provider verification and supplies a verification reference. The status change and wallet credit happen in one Firestore transaction, with a credited guard and duplicate-MTCN check.
- adminProcessWithdrawal enforces status transitions. Rejection/failure refunds the reserved amount in the same transaction and only once. Marking paid requires a payout reference.
- Admin callables require the Firebase Authentication custom claim admin: true. A user-controlled Firestore profile field is never treated as admin authorization.

No collections are renamed or deleted. The functions use the existing users, fees, withdrawals, and west_union collections.

## Required one-time Firebase setup

The repository is linked to Firebase project myapay-32b04. These steps must be run by a project owner with Firebase CLI access; they cannot be completed by a GitHub source edit alone.

1. Install the Firebase CLI and authenticate to the correct project.
2. Generate a strong secret locally:
   ```bash
   node -e "console.log(require('crypto').randomBytes(48).toString('base64'))"
   ```
3. Set the secret. Paste the generated value when prompted; do not commit it:
   ```bash
   firebase use myapay-32b04
   firebase functions:secrets:set PIN_PEPPER
   ```
4. Before deploying, merge the rules in `functions/firestore-security-rules.addendum` into the existing deployed Firestore rules, inside the database documents match. Do not replace the current rules file. The addendum denies client writes to withdrawals and Western Union status fields, permits only owner-created pending Western Union requests, and protects the private PIN attempt document. Check that no recursive wildcard `allow` rule overrides these restrictions; Firestore allow rules are additive. Deploy the merged rules and verify ordinary users cannot write `withdrawals`, cannot update Western Union status/credited fields, and cannot read/write `users/{uid}/private_security/withdrawal_pin`.
5. Deploy the callable functions:
   ```bash
   cd functions
   npm ci
   cd ..
   firebase deploy --only functions
   ```
6. Grant the admin claim only to the verified administrator's Firebase Auth UID. From the repository root:
   ```bash
   cd functions
   npm run manage-admin -- grant FIREBASE_AUTH_UID
   ```
   Revoke it with npm run manage-admin -- revoke FIREBASE_AUTH_UID. This script uses Application Default Credentials. It preserves other custom claims. The administrator must sign out/in or refresh the ID token after a claim change. The protected financial screen appears in Profile only when the admin claim is present.
7. Confirm the project has the expected fees/FiUJtTbIkhH9GFbMdssD.fund_local numeric field. The server intentionally fails closed if it is missing or invalid.

## Existing PIN migration

On opening the withdrawal/PIN screens, the app calls the migration function. The server moves the legacy PIN to protected custom claims and removes only the legacy plaintext pin field from that user's existing profile document. All other profile fields and all wallet data remain untouched.

Do not manually copy or log PIN values. If the secret is not configured, the callable functions fail closed and PIN operations will not work until the secret is set and functions are deployed.

## Production verification checklist

- Deploy to a staging Firebase project first and test with test accounts.
- Verify a wrong PIN increments server-side attempts and locks after five failures.
- Verify correct PIN creates exactly one withdrawal and reserves amount + fee once, including retrying the same request ID.
- Verify rejection/failure refunds exactly once; paid requires a payout reference and cannot later be refunded through this endpoint.
- Verify Western Union MTCN against the official provider system before selecting Verify & credit. The function records the admin attestation; it does not query Western Union's private provider system itself.
- Verify ordinary users receive permission-denied from all admin callables and cannot access the admin queue.
- Do not deploy the admin claim to a shared/test account used by ordinary users.

## Important deployment boundary

I can commit and validate the source in GitHub, but I do not have access to the Firebase project credentials, deployed Firestore rules, Secret Manager, or the production provider dashboard in this session. Therefore the code is not live until the project owner completes the one-time setup above and the staging checks pass. The source does not claim that MTCN verification is automatic: a trusted admin must check the provider record before approving.
