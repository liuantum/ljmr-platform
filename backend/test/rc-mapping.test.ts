import test from 'node:test';
import assert from 'node:assert/strict';
import { mapRcRecord, computeVerificationDiff } from '../src/perione.js';

// The RC record as PeriOne returns it (the sample from the live platform), wrapped the way providers usually wrap it.
const SAMPLE = {
  status: 'success',
  data: {
    rcInsurancePolicyNo: 'AVO/2315/20169575',
    rcFinancer: null,
    rcStatus: 'ACTIVE',
    rcUnldWt: '10210',
    rcManuMonthYr: '1/2010',
    rcSeatCap: '2',
    rcInsuranceUpto: '03-Jun-2027',
    rcInsuranceComp: 'Universal Sompo General Insurance  Co. Ltd.',
    rcSaleAmt: '1881746.0',
    rcPresentAddress: '****************',
    rcBodyTypeDesc: 'MXITRI MULTI AXLE (TRAI.)',
    rcTaxUpto: 'LTT',
    rcPurchaseDt: '22-Feb-2010',
    rcFuelDesc: 'DIESEL',
    rcRegisteredAt: 'KACHCHH, Gujarat',
    rcPermanentAddress: '****************',
    rcPuccUpto: '12-Oct-2026',
    rcMakerDesc: 'TATA MOTORS LTD',
    rcRegnDt: '22-Feb-2010',
    rcColor: 'NP',
    rcMakerModel: 'LPS 4018 TC',
    rcVhClassDesc: 'Goods Carrier',
    rcVhType: 'T',
    rcFitUpto: '23-Aug-2027',
    rcNoCyl: '6',
    rcRegnNo: 'GJ12BT6533',
    rcWheelbase: '0',
  },
};

test('mapRcRecord maps the 27 RC fields from a nested PeriOne response', () => {
  const v = mapRcRecord(SAMPLE);
  assert.equal(v.vehicle_number, 'GJ12BT6533');
  // Dates keep their calendar day (no time-zone shift).
  assert.equal(v.insurance_valid_until, '2027-06-03');
  assert.equal(v.fitness_valid_until, '2027-08-23');
  assert.equal(v.pucc_valid_until, '2026-10-12');
  assert.equal(v.registration_date, '2010-02-22');
  assert.equal(v.purchase_date, '2010-02-22');
  // "LTT" is lifetime tax, not a date.
  assert.equal(v.tax_valid_until, null);
  assert.equal(v.tax_valid_until_text, 'LTT');
  // Numbers.
  assert.equal(v.unladen_weight, 10210);
  assert.equal(v.seat_capacity, 2);
  assert.equal(v.sale_amount, 1881746);
  assert.equal(v.cylinder_count, 6);
  assert.equal(v.wheelbase, 0);
  // Text as given.
  assert.equal(v.insurance_policy_no, 'AVO/2315/20169575');
  assert.equal(v.vehicle_status, 'ACTIVE');
  assert.equal(v.manufacturer_month_year, '1/2010');
  assert.equal(v.registering_authority, 'KACHCHH, Gujarat');
  assert.equal(v.color, 'NP');
  assert.equal(v.vehicle_type, 'T');
  assert.equal(v.vehicle_class, 'Goods Carrier');
  // Masked addresses and the empty financer are left out rather than saved as "****" or "null".
  assert.equal('present_address' in v, false);
  assert.equal('permanent_address' in v, false);
  assert.equal('financer' in v, false);
});

test('mapRcRecord returns nothing for a response without an RC record', () => {
  assert.deepEqual(mapRcRecord({ status: 'error', message: 'Not found' }), {});
  assert.deepEqual(mapRcRecord(null), {});
});

test('verification diff treats 10210.00 and 10210 as the same number', () => {
  const diff = computeVerificationDiff({ unladen_weight: '10210.00', seat_capacity: 2 }, { unladen_weight: 10210, seat_capacity: '2' });
  assert.ok(diff.every(d => d.status === 'match'), JSON.stringify(diff));
});

test('an RC record is only used for the vehicle it belongs to', async () => {
  const { rcMatchesVehicle } = await import('../src/perione.js');
  const rc = mapRcRecord(SAMPLE);
  assert.equal(rcMatchesVehicle(rc, 'GJ 12 BT 6533'), true);
  assert.equal(rcMatchesVehicle(rc, 'gj12bt6533'), true);
  assert.equal(rcMatchesVehicle(rc, 'KA01AB1234'), false);
  assert.equal(rcMatchesVehicle({}, 'GJ12BT6533'), false);
});
