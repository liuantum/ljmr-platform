import test from 'node:test';
import assert from 'node:assert/strict';
import { bhashsmsParam, bhashsmsPhone, bhashsmsRejected, bhashsmsUrl } from '../src/bhashsms.js';
import { displayDate } from '../src/alerts-engine.js';

test('phone numbers are sent as 10 digits without 91', () => {
  assert.equal(bhashsmsPhone('+91 99491 46688'), '9949146688');
  assert.equal(bhashsmsPhone('919949146688'), '9949146688');
  assert.equal(bhashsmsPhone('09949146688'), '9949146688');
  assert.equal(bhashsmsPhone('9949146688'), '9949146688');
});

test('commas inside a template value do not split it', () => {
  assert.equal(bhashsmsParam('Insurance, PUC certificate'), 'Insurance & PUC certificate');
  assert.equal(bhashsmsParam('  TS09AB1234 '), 'TS09AB1234');
});

test('BhashSMS refusals are failures even with HTTP 200', () => {
  assert.equal(bhashsmsRejected('Invalid Username or Password'), true);
  assert.equal(bhashsmsRejected('Template not approved'), true);
  assert.equal(bhashsmsRejected(''), true);
  assert.equal(bhashsmsRejected('S.1234567'), false);
});

test('request URL encodes the account name with spaces', () => {
  const url = bhashsmsUrl({ username: 'LJMR Transport Services _10' }, 'p@ss&1', '+919177446688');
  assert.equal(url.searchParams.get('user'), 'LJMR Transport Services _10');
  assert.equal(url.searchParams.get('pass'), 'p@ss&1');
  assert.equal(url.searchParams.get('phone'), '9177446688');
  assert.equal(url.searchParams.get('priority'), 'wa');
  assert.match(url.toString(), /user=LJMR\+Transport\+Services\+_10/);
});

test('dates in messages are day-month-year', () => {
  assert.equal(displayDate('2026-12-16'), '16-12-2026');
});
