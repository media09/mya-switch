# MYA Switch — Firestore Security Audit and Migration Plan

## Scope and status

This audit is based on:
- The Firestore rules text previously supplied by the project owner on 2026-12-10 (a snapshot not tracked in this repository).
- The repository source on branch `feature/wallet-topup-security`.
- The Flutter and Cloud Functions files listed below.

This is a source-code audit, not a live database inspection. It does not certify every collection, document shape, production index, Firebase extension, or every admin screen. No rules have been deployed and no production data has been changed.

## Critical finding in the previously supplied rules snapshot: overlapping catch-all grant

That supplied snapshot contains:

```javascript
match /{document=**} {
  allow read, write: if request.auth != null;
}
```

Firestore grants access if any matching `allow` expression evaluates to true. Therefore, narrower denials in individual matches do not override this authenticated catch-all.

Other explicit grants in that supplied snapshot:
- `/verifications/{email}`: public read, create, update, and delete.
- `/mail/{docId}`: public create.
- `/users/{docId}`: public read, restricted create, and no direct update/delete in its narrow match.
- `/admin_devices/{deviceId}`: public read and write.

Consequences present in that supplied snapshot:
- Any signed-in user can read and write documents in collections not otherwise protected.
- The `users` rule's narrow update/delete denial does not prevent the catch-all from allowing those operations.
- Public verification reads/writes and public mail creation expose identity-verification data and the mail extension to abuse.
- `fund_transactions`, `mtn_payments`, wallet records, and other financial collections inherit authenticated read/write access unless an overlapping rule is even more permissive.

## Source locations reviewed

- `lib/screens/main_board_screen.dart`
- `functions/wallet_topup.js`
- `functions/index.js`
- `functions/financial_security.js`
- `lib/screens/mtn_to_prepaid.dart`
- `lib/screens/bank_transfer_screen.dart`
- `lib/screens/westernunionsendpage.dart`
- `lib/screens/local_transfer_screen.dart`
- `lib/screens/local_transfer_screen1.dart`
- `lib/screens/local_transfer_screen2.dart`
- `lib/screens/local_transfer_screen3.dart`
- `lib/screens/mtn_bank_transfer_screen.dart`
- `lib/screens/withdrawpage.dart`
- `lib/screens/withdrawalhistorypage.dart`
- `lib/screens/profile_screen.dart`
- `lib/user_data/transactionhistorypage.dart`
- `lib/user_data/kyc_documents_page.dart`
- `lib/kyc/home_screen.dart`
- `lib/verto_transfer/transfer_review_page.dart`
- `lib/verto_transfer/transaction_history_page.dart`
- `lib/screens/banks_management_page.dart`
- `lib/admin/admindashboardpage.dart`
- `lib/admin/admin_financial_operations_page.dart`

## Findings by access area

### User profiles and security data

- The current rules allow public reads of `users`.
- The catch-all permits signed-in users to update or delete any user's profile.
- Flutter contains direct profile reads and profile writes.
- `functions/financial_security.js` stores withdrawal PIN verification material under `users/{uid}/private_security/withdrawal_pin`.
- The catch-all also applies to nested subcollections. The PIN security subcollection must be explicitly denied to clients; Admin SDK functions continue to access it.

Required migration:
- Restrict profile reads to the owner and explicitly authorized admin workflows.
- Restrict profile create/update to the authenticated owner and a documented field allowlist.
- Protect privileged fields such as balances, roles/admin flags, PIN material, and server-maintained financial metadata from client writes.
- Preserve the existing user document IDs, fields, and data.

### Wallet top-up

The new wallet top-up flow in PR #10 uses callable functions:
- `startWalletTopUp`
- `checkWalletTopUp`

The server uses the existing `fund_transactions`, `failed_transactions`, `users.account_balance`, and `fees` documents. The confirmed credit is applied server-side in a Firestore transaction with a `credited` guard.

Required rules:
- Owner/admin read access to the existing top-up records, subject to the existing UI queries.
- No client create/update/delete on server-managed `fund_transactions` and `failed_transactions`.
- No client write to `users.account_balance`.

The supplied snapshot fails these requirements because of the catch-all. The current live rules have not been independently retrieved in this pass; confirm that the deployed version still matches this snapshot before applying changes.

### Existing client-side financial writes that block a safe global balance lock

The repository still contains client-side writes to `users.account_balance`:
- `lib/screens/mtn_to_prepaid.dart`
- `lib/screens/bank_transfer_screen.dart`
- `lib/screens/westernunionsendpage.dart`

These paths must be migrated to authenticated server-side operations before a rule denying client balance changes can safely be enabled. This migration must preserve current fee calculations, KYC gates, transaction formats, status transitions, and approval behavior. It must not be replaced with a generic balance endpoint.

Other Flutter files still create/update transaction records directly, including `mtn_payments`, `momo`, `momo_camtel`, `orange_camtel`, `buy_unit`, and `west_union`. Each path needs a field-level ownership and status-transition review before write permissions are restricted.

### Administrator access

- `functions/financial_security.js` checks the `admin` custom claim for callable admin operations.
- `lib/admin/admindashboardpage.dart` reads and updates `mtn_payments` directly.
- `lib/screens/banks_management_page.dart` creates, updates, deletes, and restores documents in `banks` directly.

Required migration:
- Enforce admin custom claims in Firestore rules for admin-only data.
- Move sensitive admin mutations to callable functions or carefully constrained admin-only rules.
- Verify how admin claims are provisioned and refreshed before relying on them.
- Do not treat hiding an admin screen in Flutter as authorization.

### KYC and profile

Observed collections include `kyc` and `kyc_submissions`. The KYC flow writes the user's `kyc/{uid}` document and updates `users/{uid}.kycstatus`. Other screens query `kyc_submissions` by `user_id`.

Rules must preserve owner access and any legitimate admin review workflow while preventing one user from reading or changing another user's KYC records. Exact field-level permissions still require review of all KYC upload/submission paths and the deployed document schema.

### Other collections observed in source

The following names were found in the reviewed source files:
- `bank_transfers`
- `banks`
- `buy_unit`
- `countries`
- `exchange_rates`
- `failed_transactions`
- `fees`
- `fund_transactions`
- `kyc`
- `kyc_submissions`
- `mail`
- `momo`
- `momo_camtel`
- `mtn_payments`
- `orange_camtel`
- `payout_methods`
- `recipients`
- `transactions`
- `users`
- `verifications`
- `west_union`
- `withdrawals`
- `admin_devices`

This is an observed inventory, not proof that no other collections exist. Collection groups, dynamically constructed collection names, legacy screens, scheduled functions, Firebase extensions, and server-only paths still need to be checked.

## Safe implementation sequence

1. Complete the source inventory and map every read/write/query to owner, admin, or server identity.
2. Migrate existing client-side balance mutations to server-side transactions without changing business rules or data schema.
3. Migrate or constrain direct transaction status writes and admin mutations.
4. Write explicit Firestore rules with default deny, owner-scoped reads, admin custom-claim checks, and server-only financial writes.
5. Add Firestore Rules unit tests for unauthenticated, owner, other-user, admin, and server/Admin SDK cases.
6. Configure `firebase.json` to point to the reviewed rules file only after compatibility tests pass.
7. Deploy to staging, test all affected flows, then plan production rollout.

## Non-negotiable compatibility constraints

- Do not create new Firestore collections or replace existing schemas.
- Do not delete or migrate existing user, KYC, transaction, or wallet documents.
- Do not change fees, credited amounts, wallet accounting, KYC requirements, or admin approval logic without explicit approval.
- Do not deploy rules or functions as part of this repository change.
- Keep `main` untouched. Use a feature branch and a draft pull request for review.

## Current status

- PR #10 contains the server-side MTN wallet top-up implementation and the server-held MTN collection helpers used by the downstream Western Union flow.
- The repository has no tracked `firestore.rules` or `storage.rules` file on the reviewed branches or in the tracked path history. The existing `firebase.json` does not configure either rules file.
- The exact live rules were not retrieved from Firebase during this audit. The previously supplied snapshot reported a broad authenticated recursive grant. Treat it as a serious risk that requires live revalidation because the original file is not tracked in this repository and the current Firebase rules were not independently retrieved.
- This PR is an audit and migration plan only. No replacement rules file was created, and no rules were deployed. Restrictive rules must not be activated until the original rules and all required access paths are verified.
