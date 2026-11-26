import test from 'node:test';
import assert from 'node:assert/strict';
import { getDocumentValidityBand, generateReportCsv, fetchReportData } from '../src/reports.js';
import { pool } from '../src/db.js';

test('getDocumentValidityBand returns correct bands based on date', () => {
  assert.equal(getDocumentValidityBand(null).tag, 'unset');
  assert.equal(getDocumentValidityBand('').tag, 'unset');
  assert.equal(getDocumentValidityBand('0000-00-00').tag, 'unset');

  // Past date
  const past = new Date(Date.now() - 5 * 24 * 60 * 60 * 1000).toISOString().slice(0, 10);
  assert.equal(getDocumentValidityBand(past).tag, 'expired');

  // 1 day in future
  const tomorrow = new Date(Date.now() + 1 * 24 * 60 * 60 * 1000).toISOString().slice(0, 10);
  assert.equal(getDocumentValidityBand(tomorrow).tag, 'critical');

  // 5 days in future
  const fiveDays = new Date(Date.now() + 5 * 24 * 60 * 60 * 1000).toISOString().slice(0, 10);
  assert.equal(getDocumentValidityBand(fiveDays).tag, 'urgent');

  // 20 days in future
  const twentyDays = new Date(Date.now() + 20 * 24 * 60 * 60 * 1000).toISOString().slice(0, 10);
  assert.equal(getDocumentValidityBand(twentyDays).tag, 'warning');

  // 60 days in future
  const sixtyDays = new Date(Date.now() + 60 * 24 * 60 * 60 * 1000).toISOString().slice(0, 10);
  assert.equal(getDocumentValidityBand(sixtyDays).tag, 'valid');
});

test('generateReportCsv correctly formats columns and rows with escaping', () => {
  const data = {
    title: 'Test Report',
    columns: ['Vehicle Number', 'Owner', 'Status'],
    rows: [
      { vehicle_number: 'KA01AB1234', owner_name: 'John "The Chief" Doe', status: 'Active' },
      { vehicle_number: 'KA02CD5678', owner_name: 'Jane, Smith', status: 'Pending' },
    ],
  };

  const csv = generateReportCsv('all', data);
  assert.ok(csv.includes('"Vehicle Number","Owner","Status"'));
  assert.ok(csv.includes('"KA01AB1234","John ""The Chief"" Doe"'));
  assert.ok(csv.includes('"KA02CD5678","Jane, Smith"'));
});

test('fetchReportData isolates staff to only their assigned vehicles', async () => {
  // Call as staff with dummy id 999999
  const data = await fetchReportData('all', {}, 'staff', '999999');
  assert.equal(data.rows.length, 0);
});

test.after(async () => {
  await pool.end();
});
