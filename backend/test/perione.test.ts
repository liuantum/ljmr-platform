import test from 'node:test';
import assert from 'node:assert/strict';
import { computeVerificationDiff } from '../src/perione.js';

test('computeVerificationDiff detects matches, mismatches, and missing values', () => {
  const entered = {
    vehicle_number: 'KA01AB1234',
    owner_name: 'John Doe',
    fuel_type: 'DIESEL',
    insurance_valid_until: '2026-12-31',
  };

  const vahan = {
    vehicle_number: 'ka01ab1234', // case insensitive match
    owner_name: 'John Doe',
    fuel_type: 'PETROL', // mismatch
    // insurance_valid_until missing in vahan
    chassis_number: 'CHAS1234567890',
  };

  const diff = computeVerificationDiff(entered, vahan);

  const numDiff = diff.find(d => d.field === 'vehicle_number');
  assert.ok(numDiff);
  assert.equal(numDiff.status, 'match');

  const ownerDiff = diff.find(d => d.field === 'owner_name');
  assert.ok(ownerDiff);
  assert.equal(ownerDiff.status, 'match');

  const fuelDiff = diff.find(d => d.field === 'fuel_type');
  assert.ok(fuelDiff);
  assert.equal(fuelDiff.status, 'mismatch');

  const insDiff = diff.find(d => d.field === 'insurance_valid_until');
  assert.ok(insDiff);
  assert.equal(insDiff.status, 'missing_in_vahan');
});

