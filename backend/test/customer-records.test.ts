import { test } from 'node:test';
import assert from 'node:assert/strict';
import { parseIsoDate, validDateOfBirth, recoveryMatches, checkImage, missingUploads, normalizeId } from '../src/customer-records.js';
import { mapRcRecord } from '../src/perione.js';

const jpeg = Buffer.concat([Buffer.from([0xff, 0xd8, 0xff, 0xe0]), Buffer.alloc(100)]).toString('base64');

test('dates: strict ISO or DD-MM-YYYY, real calendar days only', () => {
  assert.equal(parseIsoDate('1993-02-26'), '1993-02-26');
  assert.equal(parseIsoDate('26-02-1993'), '1993-02-26');
  assert.equal(parseIsoDate('1993-02-30'), null);
  assert.equal(parseIsoDate('yesterday'), null);
  const now = new Date(2026, 10, 28);
  assert.equal(validDateOfBirth('2010-11-28', now), '2010-11-28'); // 16 today
  assert.equal(validDateOfBirth('2010-11-29', now), null); // 15
  assert.equal(validDateOfBirth('1900-01-01', now), null);
});

test('password recovery needs the date of birth, plus licence / vehicle number when on file', () => {
  const onFile = { dobs: ['1990-05-01', null], proofs: ['AP0920110012345', 'AP05TA6605'] };
  assert.equal(recoveryMatches(onFile, { dob: '1990-05-01', proof: 'ap05 ta 6605' }), true);
  assert.equal(recoveryMatches(onFile, { dob: '1990-05-01', proof: 'AP09-2011-0012345' }), true);
  assert.equal(recoveryMatches(onFile, { dob: '1990-05-01', proof: '' }), false);
  assert.equal(recoveryMatches(onFile, { dob: '1990-05-02', proof: 'AP05TA6605' }), false);
  // Nothing else on file: the date of birth alone.
  assert.equal(recoveryMatches({ dobs: ['1990-05-01'], proofs: [] }, { dob: '1990-05-01', proof: '' }), true);
  // No date of birth on file: never.
  assert.equal(recoveryMatches({ dobs: [null], proofs: [] }, { dob: '1990-05-01', proof: '' }), false);
  // The licence date of birth counts too.
  assert.equal(recoveryMatches({ dobs: [null, '1990-05-01'], proofs: [] }, { dob: '1990-05-01', proof: '' }), true);
  assert.equal(normalizeId(' ap-09 2011 '), 'AP092011');
});

test('images: JPG / PNG only, within the size limit', () => {
  assert.equal(checkImage(jpeg, 'licence_photo').ok, true);
  assert.equal(checkImage(`data:image/jpeg;base64,${jpeg}`, 'rc_book').ok, true);
  assert.equal(checkImage(Buffer.from('GIF89a....').toString('base64'), 'rc_book').ok, false);
  assert.equal(checkImage('', 'rc_book').ok, false);
  const big = Buffer.concat([Buffer.from([0xff, 0xd8, 0xff]), Buffer.alloc(500 * 1024)]).toString('base64');
  const r = checkImage(big, 'licence_photo');
  assert.equal(r.ok, false);
  assert.match((r as any).error, /too large/);
});

test('renewal uploads: PUC needs C-book and front photo, road tax the C-book', () => {
  assert.deepEqual(missingUploads(['PUC certificate'], []).sort(), ['rc_book', 'vehicle_front']);
  assert.deepEqual(missingUploads(['Road tax'], [{ kind: 'rc_book', status: 'pending' }]), []);
  assert.deepEqual(missingUploads(['Road tax'], [{ kind: 'rc_book', status: 'rejected' }]), ['rc_book']);
  assert.deepEqual(missingUploads(['Insurance'], []), []);
});

test('permit dates come from the RC reply when PeriOne sends them', () => {
  const m = mapRcRecord({ data: { rcRegnNo: 'AP05TA6605', rcPermitValidUpto: '15-Mar-2027', rcNpUpto: '2026-12-31' } });
  assert.equal(m.permit_valid_until, '2027-03-15');
  assert.equal(m.national_permit_valid_until, '2026-12-31');
  assert.equal(mapRcRecord({ rcRegnNo: 'X1' }).permit_valid_until, undefined);
});
