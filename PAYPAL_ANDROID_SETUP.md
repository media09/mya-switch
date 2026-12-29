# MYA SWITCH — PayPal Android wallet top-up setup

This guide applies only to the Android integration on branch `feature/paypal-wallet-topup`. The existing MTN Mobile Money flow is kept separate and unchanged.

## 1. PayPal credentials

Use a matching set of credentials from the same PayPal environment:

- REST Client ID
- REST Client Secret
- Merchant ID for the native Android SDK configuration (`CoreConfig`)

The Merchant ID is retained for the native Android SDK configuration and post-capture merchant verification. For Orders API order creation, MYA SWITCH explicitly identifies the receiving account with `purchase_units[].payee.email_address`, using `PAYPAL_PAYEE_EMAIL`; it does not send `payee.merchant_id`. Set this to the email address of the receiving PayPal Business account in the selected environment. Start with a PayPal Sandbox REST app, its matching Sandbox business receiving account, and a Sandbox buyer account. Do not mix Sandbox credentials or payee email with Live endpoints. The Android SDK and server default to Sandbox unless `PAYPAL_ENVIRONMENT=live` is explicitly configured.

## 2. Store secrets and the SDK Merchant ID

From the project root, select the production Firebase project:

```powershell
firebase use myapay-32b04
firebase functions:secrets:set PAYPAL_CLIENT_ID
firebase functions:secrets:set PAYPAL_CLIENT_SECRET
firebase functions:secrets:set PAYPAL_TOPUP_SIGNING_KEY
```

`PAYPAL_MERCHANT_ID` and `PAYPAL_PAYEE_EMAIL` are non-secret Firebase parameters, not Functions secrets. Set both in `functions/.env.myapay-32b04` alongside `PAYPAL_ENVIRONMENT`.

Enter the Client ID, Client Secret, and signing key only in the secure prompts. Set `PAYPAL_MERCHANT_ID` to the receiving account Merchant ID and `PAYPAL_PAYEE_EMAIL` to that same account's email address in `functions/.env.myapay-32b04`. The Merchant ID is used by the Android SDK and to verify the returned payee after capture; the email address identifies the payee when creating the Orders API order. Never paste the Client Secret or signing key into source code, GitHub, or a chat.

Generate a dedicated signing key locally before setting the last secret. For Windows PowerShell:

```powershell
$rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
$bytes = New-Object byte[] 32
$rng.GetBytes($bytes)
[Convert]::ToBase64String($bytes)
$rng.Dispose()
```

Copy the generated value directly into the Firebase prompt for `PAYPAL_TOPUP_SIGNING_KEY`. Keep a secure backup; changing it invalidates integrity signatures on pending PayPal top-ups.

## 3. Set the PayPal environment

Create `functions/.env.myapay-32b04` locally with:

```dotenv
PAYPAL_ENVIRONMENT=sandbox
PAYPAL_MERCHANT_ID=YOUR_SANDBOX_MERCHANT_ID
PAYPAL_PAYEE_EMAIL=your-sandbox-business@example.com
```

This file is ignored by Git. Use Sandbox credentials while this value is `sandbox`. Only switch to `live` after Sandbox end-to-end tests pass, and replace all three PayPal credentials with the matching Live values.

## 4. Deploy only the PayPal callables

```powershell
firebase deploy --only functions:paypalGetMobileConfig,functions:paypalCreateTopUpOrder,functions:paypalCaptureTopUpOrder,functions:paypalListPendingTopUps
```

The PayPal functions use the dedicated `paypal_wallet_topups` collection. The server computes the same wallet fee percentage as MTN, applies the fixed rate 1 USD = 656 XAF, rounds the USD charge up to the next cent, captures through PayPal, and credits XAF once in a Firestore transaction. A signed integrity field protects the financial fields and credit state from client-side modification.

## 5. Protect PayPal top-up records in deployed Firestore rules

Merge the PayPal block from `functions/firestore-security-rules.addendum` into the deployed Firestore rules, inside `match /databases/{database}/documents`:

```javascript
match /paypal_wallet_topups/{topUpId} {
  allow read, create, update, delete: if false;
}
```

Before deployment, inspect the existing rules for broad recursive `allow read, write` grants. Firestore combines overlapping allows with OR, so a broad grant can override this deny block. Keep the collection server-only. Successful history is exposed through the existing owner-readable `fund_transactions` collection.

## 6. Publish Android App Links

Publish the repository file `.well-known/assetlinks.json` on the web host serving:

`https://mya-switch.transfluo.com/.well-known/assetlinks.json`

It must be served as JSON over HTTPS without authentication or redirects that break Android verification. It contains the Play App Signing SHA-256 fingerprint and Android package `com.myafrique.mya_switch`.

The Android manifest handles both:
- `https://mya-switch.transfluo.com/paypal/return`
- `https://mya-switch.transfluo.com/paypal/cancel`

It also registers the fallback scheme `myaswitch://paypal/return`. Keep the domain, paths, and scheme aligned with the SDK configuration.

## 7. Build and test Android

From the app root:

```powershell
flutter pub get
flutter build apk --debug
```

Test on a physical Android device with a Sandbox buyer and verify:
1. Top Up shows MTN and PayPal.
2. Choosing MTN still opens the original MTN form and process.
3. PayPal displays the XAF credit, same wallet fee, fixed conversion rate, and exact USD charge before approval.
4. Approving a Sandbox payment returns to MYA SWITCH and credits the wallet exactly once.
5. Canceling does not credit the wallet.
6. Reopening the dashboard recovers an approved-but-not-yet-credited PayPal top-up without double credit.
7. The transaction appears in Recent Transactions.

PayPal documents that App Switch eligibility is limited to US merchant/buyer combinations; with a France-registered merchant and a Cameroon buyer, the SDK may use its secure Chrome Custom Tab fallback instead of switching to the PayPal app. This is still the native Android SDK checkout flow.

After the Sandbox test passes, configure matching Live credentials and `PAYPAL_ENVIRONMENT=live`, deploy the PayPal functions again, and build the signed release bundle:

```powershell
flutter build appbundle --release
```
