# MYA Switch financial server protections

These callable Cloud Functions replace the client-side withdrawal PIN check and provide server-authorized settlement for Western Union receive requests and wallet withdrawals.

## What is protected

- Withdrawal PINs are stored as salted scrypt hashes in the existing server-only `users/{uid}/private_security/withdrawal_pin` document. No Secret Manager secret is required for PIN operations. Server-side verification retains the five-attempt/15-minute lock.
- Legacy plaintext `users/{uid}.pin` values are migrated by `migrateLegacyWithdrawalPin` into the salted hash fields in the existing private security document, then the legacy plaintext field is deleted.
- Failed PIN attempts are kept in an atomic private subcollection document under the existing user profile, not in local SharedPreferences. The rules addendum blocks direct client access.
- createWithdrawal verifies the PIN on the server, enforces a five-attempt/15-minute lock, reads the authoritative fees/FiUJtTbIkhH9GFbMdssD.fund_local rate, and atomically reserves the wallet balance and creates the existing withdrawals document. A client request ID makes retries idempotent.
- adminVerifyWesternUnionReceive only credits a wallet after an administrator explicitly confirms provider verification and supplies a verification reference. The status change and wallet credit happen in one Firestore transaction, with a credited guard and duplicate-MTCN check.
- adminProcessWithdrawal enforces status transitions. Rejection/failure refunds the reserved amount in the same transaction and only once. Marking paid requires a payout reference.
- Admin callables require the Firebase Authentication custom claim admin: true. A user-controlled Firestore profile field is never treated as admin authorization.

No collections are renamed or deleted. The functions use the existing users, fees, withdrawals, and west_union collections.

## Required one-time Firebase setup

The PIN no longer depends on Secret Manager or a `PIN_PEPPER` secret. There is no PIN secret to create, grant, or rotate.

1. Authenticate to Firebase project `myapay-32b04`.
2. Integrate `functions/firestore-security-rules.addendum` into the existing deployed Firestore rules. Do not replace the current rules file. Check that no recursive wildcard `allow` rule overrides these restrictions. Deploy the merged rules and verify ordinary users cannot write `withdrawals`, cannot update Western Union status/credited fields, and cannot read/write `users/{uid}/private_security/withdrawal_pin`.
3. Deploy the callable functions from the repository root:
   ```bash
   firebase deploy --only functions
   ```
4. Grant the admin claim only to the verified administrator's Firebase Auth UID:
   ```bash
   cd functions
   npm run manage-admin -- grant FIREBASE_AUTH_UID
   ```
   Revoke it with `npm run manage-admin -- revoke FIREBASE_AUTH_UID`. This script uses Application Default Credentials and preserves other custom claims. The administrator must refresh the ID token after a claim change.
5. Confirm the numeric field `fees/FiUJtTbIkhH9GFbMdssD.fund_local` exists. The server fails closed if it is missing or invalid.

## Existing PIN migration

On opening the withdrawal/PIN screens, the app calls the migration function. The server moves the legacy PIN into a salted scrypt hash in the existing private security document and removes only the legacy plaintext pin field from that user's existing profile document. All other profile fields and all wallet data remain untouched.

Do not manually copy or log PIN values. The PIN callables do not require a Secret Manager secret.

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

## Verto in-app transfers and manual payout

- `createVertoTransfer` is the only app path for a Verto wallet debit. It verifies the existing withdrawal PIN hash on the server, enforces approved KYC, validates the active destination and configured payout method, reads the authoritative `money_transfer_fee` and destination exchange rate, then atomically debits `users/{uid}.account_balance` and creates the request in the existing `transactions` collection.
- The transfer request keeps the existing history fields (`transactionId`, `user_id`, `country`, `payout_method`, `send_amount`, `full_conversion`, `receive_amount`, `fee`, `total`, `exchange_rate`, currencies, recipient details, `status`, and `timestamp`). Additional Verto metadata identifies the manual-payout workflow and supports idempotency/refund reconciliation.
- The Super Admin performs the actual recipient payout outside MYA Switch. In the existing Financial Operations screen, the admin marks a request as processing, marks it paid after the recipient has received the funds, or rejects it. A rejection refunds the original wallet debit atomically and only once.
- The user history distinguishes pending, processing, completed, and failed requests. A successful submission means the request was recorded and the wallet debited; it does not claim the recipient has already been paid.
- `migrateLegacyPin` now uses the same scrypt implementation as PIN creation; this fixes the previous undefined `pinDigest` reference that prevented legacy PIN migration.

Before production deployment, merge the Verto transaction restrictions from `firestore-security-rules.addendum` into the actual deployed rules. The complete deployed rules file is not present in this repository snapshot, so overlapping wildcard permissions and direct client writes to `account_balance` still need review. Do not deploy the addendum as a replacement rules file.
