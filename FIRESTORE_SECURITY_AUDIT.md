# MYA Switch — Firestore Security and Financial Integrity Audit

## Scope and verification boundary

This audit reflects the source on branch `feature/wallet-financial-integrity` after the Verto, prepaid-card, wallet top-up, and financial-integrity corrections.

This is a repository/source audit only. No Firebase project, live Firestore rules, production records, Secret Manager values, or provider dashboard were accessed. No rules or functions were deployed, and no production data was changed.

## Firestore rules: implementation blocked by missing original file

Repository inspection found:
- No `firestore.rules` file on `main` or on the feature branches in this PR chain.
- No commit history entry for a tracked `firestore.rules` path.
- No `storage.rules` file.
- The existing `firebase.json` does not configure Firestore or Storage rules.
- `functions/firestore-security-rules.addendum` is only a partial addendum; it is not a complete ruleset and must not be deployed by itself.

The original rules text supplied by the owner contains these grants:

- `/verifications/{email}`: public create, read, update, and delete.
- `/mail/{docId}`: public create.
- `/users/{docId}`: public read; restricted create; no direct update/delete.
- `/admin_devices/{deviceId}`: public read and write.
- `/{document=**}`: read and write for every authenticated user.

Firestore combines matching `allow` expressions with OR semantics. Therefore the authenticated recursive catch-all overrides the narrower restrictions: any signed-in user can read/write documents covered by the catch-all, including another user's profile and financial records. The supplied rules also explicitly expose `verifications` and `admin_devices` publicly, and permit unauthenticated mail creation.

This is the owner-provided rules snapshot; the current live Firebase rules were not independently retrieved during this source-only session. The snapshot is a confirmed critical risk in the supplied text, but it must still be compared with the live project before deployment.

**No replacement rules file was created.** The original rules are not tracked in this repository and the instruction is to create nothing, so there is no existing tracked rules file to edit in place. The partial addendum is not a complete ruleset and must not be deployed by itself.

## Financial flows now routed through server-side operations

### Wallet top-up (MTN)

- `startWalletTopUp` creates/uses the existing `fund_transactions` record.
- `checkWalletTopUp` verifies provider status and owner identity.
- A confirmed credit updates the existing `users.account_balance` inside a Firestore transaction.
- The existing `credited` guard prevents duplicate wallet credits.
- Failed requests are recorded in the existing `failed_transactions` collection.
- Request references are validated as UUIDs, and a failed transaction cannot later be credited by a stale confirmation path.

### Prepaid card recharge

- The active prepaid-card flow uses `createWalletFundDebit`; the old MTN provider payment path is not used for this recharge.
- The server verifies the PIN, validates the request reference and card data, reads the existing fee configuration, checks the wallet balance, and atomically debits the wallet while creating the existing `mtn_payments` request.
- Existing minimum remains 5,000 XAF. Approved KYC is required above 10,000 XAF, matching the current screen.
- The card input accepts up to 19 digits, matching the server's 12–19 digit validation.
- User transaction history and approval notification emails show only the last four card digits. The existing request record still retains the card number for the authorized fulfillment workflow; Firestore access to that record must therefore be restricted.

### Bank transfer funded from the wallet

- The wallet path uses `createWalletFundDebit`.
- Existing minimum remains 10,000 XAF. Approved KYC is required above 10,000 XAF, matching the current screen.
- Requests are stored in the existing `mtn_payments` collection with a pending status so the existing admin review workflow can process them.
- Rejection refunds the debited total atomically and only once.

### Western Union send

- The wallet-funded path uses `createWalletFundDebit`. Existing minimum remains 10,000 XAF and approved KYC remains mandatory. The existing `west_union` request is created with the wallet debit atomically; admin rejection refunds once through the existing `refunded` guard.
- The MTN-funded path uses `startMtnCollectionPayment`, `checkMtnCollectionPayment`, and `completeMtnWesternUnionSend` in the existing `wallet_topup.js` module. MTN credentials remain server-side; these callables do not credit a wallet.
- Before requesting payment, the server validates the existing 10,000 XAF minimum, approved KYC, and the configured Western Union fee. After provider success, the completion callable verifies the MTN reference, currency, and confirmed amount, then creates the existing `west_union` record server-side with an idempotent request ID.
- Admin approval/rejection distinguishes provider-funded requests from wallet-funded requests. A provider-funded rejection is marked for manual provider refund; it does not create an artificial wallet credit.

### Verto transfers

- The active route is `SendMoneyHomePage` → `TransferReviewPage` → `createVertoTransfer` → `TransferSuccessPage`.
- The server verifies the existing PIN hash, approved KYC, active destination, configured payout method, exchange rate, fee, and wallet balance.
- The debit and existing `transactions` document are written atomically.
- The request reference is idempotent; retrying the same request does not debit again.
- Admin status changes are restricted to valid transitions. Failure refunds the original debit once, using the existing `refunded` guard.
- The old `TransferConfirmationPage` remains in the repository but is not referenced by the current Verto navigation.

### Legacy MTN collection screens

- The existing MTN bank-transfer and local-transfer screens now call the existing server-side startMtnCollectionPayment and checkMtnCollectionPayment functions; MTN credentials are no longer embedded in those Flutter files.
- The server callable accepts only the existing Western Union, bank-transfer, MTN bank-transfer, and local-transfer service identifiers. It validates authenticated requests and preserves each existing screen's minimum/KYC behavior.
- The separate Orange transfer variant remains outside this MTN migration. Its old client-side Orange endpoint has no configured credentials in the current branch and fails safely instead of sending an unauthenticated provider request. It must not be treated as secured by the MTN callables.

## Administrative corrections

- The MTN admin page now calls `adminProcessWalletFundRequest` and refreshes the transaction after processing.
- Legacy provider-funded MTN requests can be reviewed without being mistaken for wallet-funded requests or triggering an invalid wallet refund.
- Wallet-funded rejection/refund remains atomic and protected against duplicate refunds.
- Admin callable authorization continues to rely on the Firebase Auth `admin` custom claim, not a user-editable profile field.

## Remaining access-control work

The following still require an exact field-level review before restrictive rules can be safely activated:
- KYC submission and document upload paths, including the existing `kyc`, `kyc_submissions`, and `users.kycstatus` writes.
- Remaining direct client writes to transaction collections such as `momo`, `momo_camtel`, `orange_camtel`, `buy_unit`, `west_union`, and legacy payment records.
- Admin bank management mutations in `lib/screens/banks_management_page.dart`.
- Owner/admin read requirements for transaction history, payout queues, and profile screens.
- The legacy transfer screens that are no longer linked from the current navigation but remain in the source.

Hardcoded MTN credentials have been removed from the active Western Union, bank-transfer, and MTN local-transfer screens. The separate Orange transfer variant is not covered by the MTN server callables and is fail-closed until its official server-side integration is configured. Because the old MTN credentials were exposed in Git history, they must still be revoked/rotated in the provider dashboard; removing them from the latest source does not invalidate historical copies. Active MTN operations use server-side Secret Manager parameters.

## Collections and compatibility

The reviewed flows continue to use existing collections, including:
- `users`
- `fees`
- `fund_transactions`
- `failed_transactions`
- `mtn_payments`
- `west_union`
- `transactions`
- `kyc`
- `kyc_submissions`
- `withdrawals`
- `countries`
- `exchange_rates`
- `payout_methods`

No new Firestore collection was introduced. No existing collection, document, UID, relation, or user data was deleted or migrated as part of these source changes.

## Validation and deployment status

- JavaScript syntax checks passed for `functions/index.js`, `functions/financial_security.js`, `functions/wallet_topup.js`, `functions/kyc_notifications.js`, and `functions/scripts/manage-admin.js`.
- English/French translation JSON and `firebase.json` parse successfully.
- The Verto review file was corrected to remove an orphaned duplicate block; one active `_processTransfer` method remains.
- Release builds now select Play Integrity on Android and App Attest on Apple platforms; debug builds retain debug providers. Firebase App Check must be configured for the production app registrations before release.
- JavaScript syntax parsing passed for the five existing Functions source files. English/French translation JSON, `firebase.json`, and `functions/package.json` parse successfully.
- The Functions lockfile contains the non-breaking dependency updates already applied on the upstream audit branch. No forced major Firebase SDK upgrade was applied.
- Flutter analysis passed in GitHub Actions with no Dart errors. The configured run permits non-fatal infos and warnings; 207 legacy analyzer notices remain.
- Firebase Functions lint passed in GitHub Actions.
- Emulator tests, Firestore Rules unit tests, and end-to-end financial tests have not yet been executed.
- No Firebase deploy or production data modification was performed.

## Safe next rule-correction sequence

1. Locate the actual existing `firestore.rules` used by the Firebase project.
2. Compare it with the complete client/server read-write inventory above.
3. Correct the existing rules in place; do not create a replacement schema or new collection.
4. Add rules tests for unauthenticated, owner, other-user, admin, and Admin SDK access.
5. Test all affected flows in staging before any production rules deployment.

**Deployment remains blocked until the actual existing rules file is available and verified.**