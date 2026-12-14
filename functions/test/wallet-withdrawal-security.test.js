const {test, before, after} = require("node:test");
const assert = require("node:assert/strict");
const admin = require("firebase-admin");

const projectId = process.env.GCLOUD_PROJECT || "demo-mya-switch";
const region = "us-central1";
const base = `http://127.0.0.1:5001/${projectId}/${region}`;
const authBase = "http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1";
let userToken;
let adminToken;
let db;
let auth;
let counter = 0;

async function signIn(uid) {
  const response = await fetch(`${authBase}/accounts:signInWithPassword?key=fake-api-key`, {
    method: "POST",
    headers: {"content-type": "application/json"},
    body: JSON.stringify({email: `${uid}@example.test`, password: "TestPassword123!", returnSecureToken: true}),
  });
  const body = await response.json();
  assert.equal(response.ok, true, JSON.stringify(body));
  return body.idToken;
}

async function call(name, data, token = userToken) {
  const response = await fetch(`${base}/${name}`, {
    method: "POST",
    headers: {"content-type": "application/json", "authorization": `Bearer ${token}`},
    body: JSON.stringify({data}),
  });
  const body = await response.json();
  if (!response.ok || body.error) {
    const error = new Error(body.error?.message || `HTTP ${response.status}`);
    error.code = body.error?.status;
    throw error;
  }
  return body.result;
}

function id(prefix) {
  counter += 1;
  return `${prefix}_${String(counter).padStart(16, "0")}`;
}

before(async () => {
  process.env.GCLOUD_PROJECT = projectId;
  process.env.FIRESTORE_EMULATOR_HOST = "127.0.0.1:8080";
  process.env.FIREBASE_AUTH_EMULATOR_HOST = "127.0.0.1:9099";
  if (!admin.apps.length) admin.initializeApp({projectId});
  db = admin.firestore();
  auth = admin.auth();
  await db.collection("fees").doc("FiUJtTbIkhH9GFbMdssD").set({fund_local: 0, momo_om: 0, fixed: 0, access_uba: 0});
  await db.collection("users").doc("wallet-test-user").set({
    fullName: "Wallet Test User",
    email: "wallet-test-user@example.test",
    account_balance: 100000,
  });
  await db.collection("users").doc("wallet-test-admin").set({
    fullName: "Wallet Test Admin",
    account_balance: 0,
  });
  for (const [uid, claims] of [
    ["wallet-test-user", {}],
    ["wallet-test-admin", {admin: true}],
  ]) {
    await auth.deleteUser(uid).catch(() => null);
    await auth.createUser({uid, email: `${uid}@example.test`, password: "TestPassword123!"});
    await auth.setCustomUserClaims(uid, claims);
  }
  userToken = await signIn("wallet-test-user");
  adminToken = await signIn("wallet-test-admin");
  await call("setWithdrawalPin", {pin: "2468"});
});

after(async () => {
  if (admin.apps.length) await admin.app().delete();
});

test("same withdrawal request cannot debit the wallet twice", async () => {
  const requestId = id("withdraw");
  const payload = {requestId, amount: 10000, phone: "237670000000",
    fullName: "Test Recipient", method: "MoMo", pin: "2468"};
  const [first, retry] = await Promise.all([
    call("createWithdrawal", payload),
    call("createWithdrawal", payload),
  ]);
  assert.equal(first.withdrawalId, requestId);
  assert.equal(retry.withdrawalId, requestId);
  assert.equal((await db.collection("users").doc("wallet-test-user").get()).get("account_balance"), 90000);
  assert.equal((await db.collection("withdrawals").doc(requestId).get()).exists, true);
});

test("concurrent distinct withdrawals cannot overspend the wallet", async () => {
  await db.collection("users").doc("wallet-test-user").update({account_balance: 15000});
  const requests = [id("withdraw"), id("withdraw")].map((requestId) =>
    call("createWithdrawal", {requestId, amount: 10000, phone: "237670000000",
      fullName: "Test Recipient", method: "MoMo", pin: "2468"})
      .then(() => "accepted", () => "rejected"));
  const results = await Promise.all(requests);
  assert.equal(results.filter((x) => x === "accepted").length, 1);
  assert.equal((await db.collection("users").doc("wallet-test-user").get()).get("account_balance"), 5000);
});

test("invalid PIN cannot create a withdrawal", async () => {
  await db.collection("users").doc("wallet-test-user").update({account_balance: 50000});
  await assert.rejects(() => call("createWithdrawal", {
    requestId: id("withdraw"), amount: 10000, phone: "237670000000",
    fullName: "Test Recipient", method: "MoMo", pin: "9999",
  }));
  assert.equal((await db.collection("users").doc("wallet-test-user").get()).get("account_balance"), 50000);
});

test("rejected withdrawal refund is applied once even when admin retries", async () => {
  await db.collection("users").doc("wallet-test-user").update({account_balance: 50000});
  const requestId = id("withdraw");
  await call("createWithdrawal", {requestId, amount: 10000, phone: "237670000000",
    fullName: "Test Recipient", method: "MoMo", pin: "2468"});
  await Promise.all([
    call("adminProcessWithdrawal", {withdrawalId: requestId, status: "rejected",
      rejectionReason: "Test rejection"}, adminToken),
    call("adminProcessWithdrawal", {withdrawalId: requestId, status: "rejected",
      rejectionReason: "Test rejection"}, adminToken),
  ]);
  const balance = (await db.collection("users").doc("wallet-test-user").get()).get("account_balance");
  const withdrawal = await db.collection("withdrawals").doc(requestId).get();
  assert.equal(balance, 50000);
  assert.equal(withdrawal.get("refunded"), true);
});

test("non-admin cannot approve or pay a withdrawal", async () => {
  const requestId = id("withdraw");
  await db.collection("withdrawals").doc(requestId).set({
    user_id: "wallet-test-user", status: "pending", amount: 10000, total: 10000,
    refunded: false,
  });
  await assert.rejects(() => call("adminProcessWithdrawal", {
    withdrawalId: requestId, status: "paid", paymentReference: "TEST-PAYOUT-1",
  }, userToken));
  assert.equal((await db.collection("withdrawals").doc(requestId).get()).get("status"), "pending");
});

test("fractional XAF withdrawal amounts are rejected", async () => {
  await db.collection("users").doc("wallet-test-user").update({account_balance: 50000});
  await assert.rejects(() => call("createWithdrawal", {
    requestId: id("withdraw"), amount: 1000.5, phone: "237670000000",
    fullName: "Test Recipient", method: "MoMo", pin: "2468",
  }));
  assert.equal((await db.collection("users").doc("wallet-test-user").get()).get("account_balance"), 50000);
});

test("one payout reference cannot settle two different withdrawals", async () => {
  const firstId = id("withdraw");
  const secondId = id("withdraw");
  for (const withdrawalId of [firstId, secondId]) {
    await db.collection("withdrawals").doc(withdrawalId).set({
      user_id: "wallet-test-user",
      status: "processing",
      amount: 1000,
      total: 1000,
      refunded: false,
    });
  }
  const paymentReference = "TEST-UNIQUE-PAYOUT-REF";
  await call("adminProcessWithdrawal", {withdrawalId: firstId, status: "paid",
    paymentReference}, adminToken);
  await assert.rejects(() => call("adminProcessWithdrawal", {
    withdrawalId: secondId, status: "paid", paymentReference,
  }, adminToken));
  assert.equal((await db.collection("withdrawals").doc(firstId).get()).get("status"), "paid");
  assert.equal((await db.collection("withdrawals").doc(secondId).get()).get("status"), "processing");
});

test("concurrent Western Union approvals credit a wallet only once", async () => {
  await db.collection("users").doc("wallet-test-user").update({account_balance: 1000});
  const transactionId = id("wu");
  await db.collection("west_union").doc(transactionId).set({
    type: "receive",
    user_id: "wallet-test-user",
    status: "pending",
    credited: false,
    mtcn_code: String(counter).padStart(15, "0"),
    payout_amount: 10000,
    amount: 10000,
  });
  const approval = {
    transactionId,
    decision: "approve",
    providerVerified: true,
    verificationReference: "EMULATOR-VERIFICATION",
    adminNote: "Automated emulator test",
  };
  await Promise.all([
    call("adminVerifyWesternUnionReceive", approval, adminToken),
    call("adminVerifyWesternUnionReceive", approval, adminToken),
  ]);
  assert.equal((await db.collection("users").doc("wallet-test-user").get()).get("account_balance"), 11000);
  assert.equal((await db.collection("west_union").doc(transactionId).get()).get("credited"), true);
});

test("the same Western Union MTCN cannot credit two different requests concurrently", async () => {
  await db.collection("users").doc("wallet-test-user").update({account_balance: 2000});
  await db.collection("users").doc("wallet-test-user-2").set({
    fullName: "Second Wallet Test User",
    account_balance: 2000,
  });
  const firstId = id("wu");
  const secondId = id("wu");
  const sharedMtcn = "987654321012345";
  const owners = ["wallet-test-user", "wallet-test-user-2"];
  for (const [index, transactionId] of [firstId, secondId].entries()) {
    await db.collection("west_union").doc(transactionId).set({
      type: "receive",
      user_id: owners[index],
      status: "pending",
      credited: false,
      mtcn_code: sharedMtcn,
      payout_amount: 10000,
      amount: 10000,
    });
  }

  const approve = (transactionId) => call("adminVerifyWesternUnionReceive", {
    transactionId,
    decision: "approve",
    providerVerified: true,
    verificationReference: "EMULATOR-MTCN-LOCK",
    adminNote: "Concurrent duplicate MTCN test",
  }, adminToken);

  const outcomes = await Promise.allSettled([approve(firstId), approve(secondId)]);
  assert.equal(outcomes.filter((item) => item.status === "fulfilled").length, 1);
  assert.equal(outcomes.filter((item) => item.status === "rejected").length, 1);
  const [firstBalance, secondBalance] = await Promise.all([
    db.collection("users").doc("wallet-test-user").get(),
    db.collection("users").doc("wallet-test-user-2").get(),
  ]).then((snapshots) => snapshots.map((snapshot) => snapshot.get("account_balance")));
  assert.equal(firstBalance + secondBalance, 14000);

  const [first, second] = await Promise.all([
    db.collection("west_union").doc(firstId).get(),
    db.collection("west_union").doc(secondId).get(),
  ]);
  assert.equal([first, second].filter((item) => item.get("credited") === true).length, 1);
});

test("concurrent successful top-up confirmations credit the wallet only once", async () => {
  await db.collection("users").doc("wallet-test-user").update({account_balance: 1000});
  const requestId = "12345678-1234-4234-8234-123456789abc";
  await db.collection("fund_transactions").doc(requestId).set({
    user_id: "wallet-test-user",
    amount: 2500,
    fee: 0,
    total: 2500,
    status: "PENDING",
    payment_status: "PENDING",
    provider: "MTN_MOMO",
    provider_reference: requestId,
    credited: false,
  });
  const results = await Promise.all([
    call("checkWalletTopUp", {requestId}),
    call("checkWalletTopUp", {requestId}),
  ]);
  assert.equal(results.every((result) => result.credited === true), true);
  assert.equal((await db.collection("users").doc("wallet-test-user").get()).get("account_balance"), 3500);
  assert.equal((await db.collection("fund_transactions").doc(requestId).get()).get("credited"), true);
});


test("wallet-funded local transfer is idempotent and rejection refunds once", async () => {
  await db.collection("users").doc("wallet-test-user").update({account_balance: 5000});
  const requestId = id("local_transfer");
  const payload = {
    operation: "local_transfer",
    requestId,
    pin: "2468",
    amount: 1000,
    details: {receiverPhone: "237670000000", receiverName: "Test Receiver", carrier: "MTN"},
  };
  await Promise.all([
    call("createWalletFundDebit", payload),
    call("createWalletFundDebit", payload),
  ]);
  assert.equal((await db.collection("users").doc("wallet-test-user").get()).get("account_balance"), 4000);
  const request = await db.collection("mtn_payments").doc(requestId).get();
  assert.equal(request.get("wallet_debited"), true);
  assert.equal(request.get("service_type"), "local_transfer");
  await Promise.all([
    call("adminProcessWalletFundRequest", {collection: "mtn_payments", transactionId: requestId, status: "rejected", reason: "Test rejection"}, adminToken),
    call("adminProcessWalletFundRequest", {collection: "mtn_payments", transactionId: requestId, status: "rejected", reason: "Test rejection"}, adminToken),
  ]);
  assert.equal((await db.collection("users").doc("wallet-test-user").get()).get("account_balance"), 5000);
  assert.equal((await db.collection("mtn_payments").doc(requestId).get()).get("refunded"), true);
});

test("wallet-funded airtime request rejects carrier spoofing and duplicate debits", async () => {
  await db.collection("users").doc("wallet-test-user").update({account_balance: 6000});
  const requestId = id("airtime");
  const badCarrier = {
    operation: "airtime", requestId, pin: "2468", amount: 500,
    details: {phone: "237670000000", carrier: "ORANGE"},
  };
  await assert.rejects(() => call("createWalletFundDebit", badCarrier));
  assert.equal((await db.collection("users").doc("wallet-test-user").get()).get("account_balance"), 6000);
  const payload = {...badCarrier, details: {...badCarrier.details, carrier: "MTN"}};
  await Promise.all([
    call("createWalletFundDebit", payload),
    call("createWalletFundDebit", payload),
  ]);
  assert.equal((await db.collection("users").doc("wallet-test-user").get()).get("account_balance"), 5500);
  const request = await db.collection("mtn_payments").doc(requestId).get();
  assert.equal(request.get("wallet_debited"), true);
  assert.equal(request.get("service_type"), "airtime");
});
