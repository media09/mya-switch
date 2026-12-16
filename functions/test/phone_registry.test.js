"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");
process.env.PHONE_REGISTRY_HMAC_KEY = "test-only-phone-registry-key-32-characters-minimum";
const { _phoneRegistryTestUtils } = require("../phone_registry");

test("normalizes Cameroon local numbers to E.164", () => {
  assert.equal(_phoneRegistryTestUtils.normalizePhone("677123456"), "+237677123456");
  assert.equal(_phoneRegistryTestUtils.normalizePhone("237677123456"), "+237677123456");
  assert.equal(_phoneRegistryTestUtils.normalizePhone("+237 677 123 456"), "+237677123456");
});

test("normalizes international E.164 numbers", () => {
  assert.equal(_phoneRegistryTestUtils.normalizePhone("+33612345678"), "+33612345678");
});

test("rejects malformed phone numbers", () => {
  assert.throws(() => _phoneRegistryTestUtils.normalizePhone("12345"), {
    code: "functions/invalid-argument",
  });
});

test("uses a deterministic HMAC registry document id", () => {
  const first = _phoneRegistryTestUtils.phoneDocId("+237677123456");
  const second = _phoneRegistryTestUtils.phoneDocId("677123456");
  assert.equal(first, second);
  assert.match(first, /^[a-f0-9]{64}$/);
});
