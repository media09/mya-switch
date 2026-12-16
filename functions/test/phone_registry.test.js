"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");
process.env.PHONE_REGISTRY_HMAC_KEY = "test-only-phone-registry-key-32-characters-minimum";
const {_phoneRegistryTestUtils} = require("../phone_registry");
const {getPhoneRegistrationRole} = _phoneRegistryTestUtils;

test("normalizes Cameroon local numbers to E.164", () => {
  assert.equal(_phoneRegistryTestUtils.normalizePhone("677123456"), "+237677123456");
  assert.equal(_phoneRegistryTestUtils.normalizePhone("237677123456"), "+237677123456");
  assert.equal(_phoneRegistryTestUtils.normalizePhone("+237 677 123 456"), "+237677123456");
});

test("normalizes international E.164 numbers", () => {
  assert.equal(_phoneRegistryTestUtils.normalizePhone("+33612345678"), "+33612345678");
});

test("rejects malformed phone numbers", () => {
  assert.throws(() => _phoneRegistryTestUtils.normalizePhone("12345"), {code: "invalid-argument",});
});

test("uses a deterministic HMAC registry document id", () => {
  const first = _phoneRegistryTestUtils.phoneDocId("+237677123456");
  const second = _phoneRegistryTestUtils.phoneDocId("677123456");
  assert.equal(first, second);
  assert.match(first, /^[a-f0-9]{64}$/);
});

test("stores only a keyed digest for one-time phone proof identifiers", () => {
  const first = _phoneRegistryTestUtils.phoneProofDocId("test-phone-id-token");
  const second = _phoneRegistryTestUtils.phoneProofDocId("test-phone-id-token");
  assert.equal(first, second);
  assert.match(first, /^[a-f0-9]{64}$/);
  assert.notEqual(first, _phoneRegistryTestUtils.phoneDocId("+237677123456"));
});

test("requires the sign-up primary number to be verified first", () => {
  assert.equal(getPhoneRegistrationRole("+237677123456", "+237677123456", []), "primary");
  assert.throws(
    () => getPhoneRegistrationRole("+237677123456", "+237699999999", []),
    /Verify the primary phone number saved during registration first/,
  );
});

test("allows secondary numbers only after the primary is registered", () => {
  const owned = [{role: "primary", phone: "+237677123456"}];
  assert.equal(getPhoneRegistrationRole("+237677123456", "+237699999999", owned), "secondary");
});

test("enforces three verified numbers including the primary", () => {
  const owned = [{role: "primary", phone: "+237677123456"}, {role: "secondary"}, {role: "secondary"}];
  assert.throws(
    () => getPhoneRegistrationRole("+237677123456", "+237688888888", owned),
    /maximum of three verified phone numbers/,
  );
});

test("does not allow re-registering the primary as a secondary", () => {
  const owned = [{role: "primary", phone: "+237677123456"}];
  assert.throws(
    () => getPhoneRegistrationRole("+237677123456", "+237677123456", owned),
    /primary phone number is already verified/,
  );
});

test("accepts a fresh phone-provider token for the requested number", () => {
  const decoded = {
    phone_number: "+237677123456",
    auth_time: 1000,
    firebase: {sign_in_provider: "phone"},
  };
  assert.equal(
    _phoneRegistryTestUtils.validatePhoneTokenClaims(decoded, "+237677123456", 1100),
    decoded,
  );
});

test("rejects tokens authenticated with a provider other than phone", () => {
  assert.throws(
    () => _phoneRegistryTestUtils.validatePhoneTokenClaims({
      phone_number: "+237677123456",
      auth_time: 1000,
      firebase: {sign_in_provider: "password"},
    }, "+237677123456", 1100),
    /fresh phone authentication is required/,
  );
});

test("rejects stale phone proof", () => {
  assert.throws(
    () => _phoneRegistryTestUtils.validatePhoneTokenClaims({
      phone_number: "+237677123456",
      auth_time: 1000,
      firebase: {sign_in_provider: "phone"},
    }, "+237677123456", 1401),
    /proof is too old/,
  );
});

test("rejects phone token claims that do not match the requested number", () => {
  assert.throws(
    () => _phoneRegistryTestUtils.validatePhoneTokenClaims({
      phone_number: "+237677123456",
      auth_time: 1000,
      firebase: {sign_in_provider: "phone"},
    }, "+237699999999", 1100),
    /does not match the requested number/,
  );
});

test("rejects a primary registry record that differs from the profile phone", () => {
  assert.throws(
    () => _phoneRegistryTestUtils.getPhoneRegistrationRole(
      "+237677123456",
      "+237699999999",
      [{role: "primary", phone: "+237688888888"}],
    ),
    /primary phone ownership record does not match your profile/,
  );
});
