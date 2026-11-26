import test from 'node:test';
import assert from 'node:assert/strict';
import { normalizeMobile } from '../src/otp.js';

test('normalizeMobile formats 10-digit, 11-digit, and 12-digit numbers to +91 E.164', () => {
  assert.equal(normalizeMobile('9876543210'), '+919876543210');
  assert.equal(normalizeMobile('09876543210'), '+919876543210');
  assert.equal(normalizeMobile('919876543210'), '+919876543210');
  assert.equal(normalizeMobile('+91 98765 43210'), '+919876543210');
  assert.equal(normalizeMobile('invalid'), null);
  assert.equal(normalizeMobile(''), null);
});

