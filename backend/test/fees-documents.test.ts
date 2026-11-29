// Registration fee and vehicle documents, end to end through the API against the local database.
// Rows use the @feedocs.test domain, 90000002xx phones and FDTEST vehicle numbers, and are removed afterwards.
import test, { after, before } from 'node:test';
import assert from 'node:assert/strict';
import type { AddressInfo } from 'node:net';
import type { Server } from 'node:http';
import bcrypt from 'bcryptjs';
import { app } from '../src/index.js';
import { pool } from '../src/db.js';

let server: Server;
let base = '';
const PASSWORD = 'Feedocs-test-pass-1';
// The smallest valid JPEG (1x1 px), as the app would send after shrinking a photo.
const JPEG_1PX = '/9j/4AAQSkZJRgABAQEASABIAAD/2wBDAP//////////////////////////////////////////////////////////////////////////////////////wgALCAABAAEBAREA/8QAFBABAAAAAAAAAAAAAAAAAAAAAP/aAAgBAQABPxA=';
const PDF = `data:application/pdf;base64,${Buffer.from('%PDF-1.4\n%test\n').toString('base64')}`;

async function api(path: string, method: string, body?: unknown, cookie?: string) {
  const res = await fetch(`${base}${path}`, {
    method,
    headers: { 'Content-Type': 'application/json', ...(cookie ? { Cookie: cookie } : {}) },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const data: any = await res.json().catch(() => ({}));
  return { status: res.status, data, cookie: res.headers.get('set-cookie')?.split(';')[0] };
}

async function signIn(role: 'customer' | 'admin', n: number) {
  await pool.query(`INSERT INTO accounts(full_name,email,phone,password_hash,role,status) VALUES($1,$2,$3,$4,$5,'active')`,
    [`Feedocs ${role} ${n}`, `${role}${n}@feedocs.test`, `+9190000002${String(n).padStart(2, '0')}`, await bcrypt.hash(PASSWORD, 4), role]);
  const r = await api('/api/auth/login', 'POST', { identifier: `${role}${n}@feedocs.test`, password: PASSWORD });
  assert.equal(r.status, 200);
  return r.cookie!;
}

async function cleanup() {
  await pool.query("DELETE FROM transactions WHERE reference LIKE 'FDTEST%'");
  await pool.query("DELETE FROM vehicles WHERE vehicle_number LIKE 'FDTEST%'");
  await pool.query("DELETE FROM activity_logs WHERE account_id IN (SELECT id FROM accounts WHERE email LIKE '%@feedocs.test')");
  await pool.query("DELETE FROM customer_notifications WHERE account_id IN (SELECT id FROM accounts WHERE email LIKE '%@feedocs.test')");
  await pool.query("DELETE FROM auth_sessions WHERE account_id IN (SELECT id FROM accounts WHERE email LIKE '%@feedocs.test')");
  await pool.query("DELETE FROM customer_licences WHERE account_id IN (SELECT id FROM accounts WHERE email LIKE '%@feedocs.test')");
  await pool.query("DELETE FROM accounts WHERE email LIKE '%@feedocs.test'");
}

let customer = '', otherCustomer = '', admin = '';
before(async () => {
  await cleanup();
  server = app.listen(0);
  base = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
  customer = await signIn('customer', 1);
  otherCustomer = await signIn('customer', 2);
  admin = await signIn('admin', 3);
});
after(async () => {
  await cleanup();
  server.close();
  await pool.end();
});

/** Records a Vahan licence check for a test customer, as a successful "Fill from my licence" would. */
async function verifiedLicence(email: string, licence: string) {
  const id = (await pool.query('SELECT id FROM accounts WHERE email=$1', [email])).rows[0].id;
  await pool.query("INSERT INTO licence_checks(account_id, driving_license, lmv_mcmg_valid_until) VALUES($1,$2,'2039-12-19')", [id, licence]);
}

test('the driving licence is the customer\'s own record, copied onto vehicles they add', async () => {
  const noLicence = await api('/api/customer/vehicles', 'POST', { vehicle_number: 'FDTEST09', owner_name: 'No Licence', owner_phone: '9811112222' }, customer);
  assert.equal(noLicence.status, 201, 'a licence is no longer needed to add a vehicle');
  // Lookup is off in tests, so the number and dates are taken as typed.
  const bad = await api('/api/customer/licence', 'POST', { driving_license: 'TS2082019', date_of_birth: '2015-01-01' }, customer);
  assert.equal(bad.status, 400);
  const saved = await api('/api/customer/licence', 'POST', { driving_license: 'ts20 8201 9001 4925', date_of_birth: '1990-04-05', holder_name: 'Fee Owner', lmv_mcmg_valid_until: '2039-12-19' }, customer);
  assert.equal(saved.status, 200);
  assert.equal(saved.data.licence.driving_license, 'TS20820190014925');
  const v = (await pool.query("SELECT driving_license, lmv_mcmg_valid_until::text AS lmv FROM vehicles WHERE vehicle_number='FDTEST09'")).rows[0];
  assert.deepEqual([v.driving_license, v.lmv], ['TS20820190014925', '2039-12-19']);
  const dob = (await pool.query("SELECT date_of_birth::text AS d FROM accounts WHERE email='customer1@feedocs.test'")).rows[0].d;
  assert.equal(dob, '1990-04-05', 'the licence date of birth is used for password recovery');
  // Photo and signature go on the JMR Licence Card.
  assert.equal((await api('/api/customer/licence/photo', 'POST', { image: JPEG_1PX }, customer)).status, 200);
  assert.equal((await api('/api/customer/licence/signature', 'POST', { image: JPEG_1PX }, customer)).status, 200);
  assert.equal((await api('/api/customer/licence/photo', 'POST', { image: Buffer.from('not an image').toString('base64') }, customer)).status, 400);
  const card = await fetch(`${base}/api/customer/licence/card.pdf`, { headers: { Cookie: customer } });
  assert.equal(card.status, 200);
  assert.equal((await card.arrayBuffer()).byteLength > 1000, true);
  // Other customers never see it; admins do.
  const ownerId = (await pool.query("SELECT id FROM accounts WHERE email='customer1@feedocs.test'")).rows[0].id;
  assert.equal((await api(`/api/customers/${ownerId}/licence`, 'GET', undefined, otherCustomer)).status, 403);
  const asAdmin = await api(`/api/customers/${ownerId}/licence`, 'GET', undefined, admin);
  assert.equal(asAdmin.status, 200);
  assert.equal(asAdmin.data.licence.has_photo, true);
  assert.equal((await api('/api/download-links', 'POST', { kind: 'my_licence' }, customer)).status, 201);
});

test('PUC and road tax renewals need the C-book; staff verify them', async () => {
  const id = (await pool.query("SELECT id FROM vehicles WHERE vehicle_number='FDTEST09'")).rows[0].id;
  // Pay by UPI reference: needs JMR's UPI details on file (restored afterwards).
  const saved = (await pool.query("SELECT value FROM settings WHERE key='payment_instructions'")).rows[0]?.value;
  await pool.query(`INSERT INTO settings(key,value) VALUES('payment_instructions','{"upi_id":"jmr@upi"}'::jsonb) ON CONFLICT(key) DO UPDATE SET value=EXCLUDED.value`);
  const pay = (documents: string[]) => api('/api/customer/payments/manual', 'POST', { vehicle_id: id, documents, utr: 'UTR12345', paid_on: '2026-11-27' }, customer);
  const blocked = await pay(['PUC certificate']);
  assert.equal(blocked.status, 409);
  assert.deepEqual(blocked.data.missing_uploads.sort(), ['rc_book']);
  assert.equal((await api(`/api/customer/vehicles/${id}/uploads`, 'POST', { kind: 'rc_book', image: JPEG_1PX }, otherCustomer)).status, 404);
  const up = await api(`/api/customer/vehicles/${id}/uploads`, 'POST', { kind: 'rc_book', image: JPEG_1PX }, customer);
  assert.equal(up.status, 201);
  const taxNow = await pay(['Road tax']);
  assert.equal(taxNow.data.missing_uploads, undefined, 'road tax only needs the C-book');
  const stillPuc = await pay(['PUC certificate']);
  assert.equal(stillPuc.data.missing_uploads, undefined, 'PUC only needs the C-book');
  // The admin sees it in the queue and rejects it with a reason; a rejected photo counts as missing again.
  const queue = await api('/api/vehicle-uploads?status=pending', 'GET', undefined, admin);
  const item = queue.data.items.find((x: any) => x.vehicle_number === 'FDTEST09');
  assert.ok(item);
  assert.equal((await api(`/api/vehicle-uploads/${item.id}`, 'PATCH', { status: 'rejected' }, admin)).status, 400, 'a reason is required');
  assert.equal((await api(`/api/vehicle-uploads/${item.id}`, 'PATCH', { status: 'rejected', note: 'Blurred' }, admin)).status, 200);
  await pool.query("DELETE FROM renewal_requests WHERE vehicle_id=$1", [id]);
  await pool.query("DELETE FROM transactions WHERE vehicle_id=$1", [id]);
  const again = await pay(['Road tax']);
  assert.deepEqual(again.data.missing_uploads, ['rc_book']);
  const image = await fetch(`${base}/api/vehicle-uploads/${item.id}/image`, { headers: { Cookie: otherCustomer } });
  assert.equal(image.status, 404);
  assert.equal((await api(`/api/vehicle-uploads/${item.id}`, 'PATCH', { status: 'verified' }, customer)).status, 403);
  await pool.query("DELETE FROM renewal_requests WHERE vehicle_id=$1", [id]);
  await pool.query("DELETE FROM transactions WHERE vehicle_id=$1", [id]);
  if (saved === undefined) await pool.query("DELETE FROM settings WHERE key='payment_instructions'");
  else await pool.query("UPDATE settings SET value=$1::jsonb WHERE key='payment_instructions'", [JSON.stringify(saved)]);
});

test('a customer-added vehicle owes the registration fee until the payment is confirmed', async () => {
  await verifiedLicence('customer1@feedocs.test', 'TS20820190014925');
  const add = await api('/api/customer/vehicles', 'POST', { vehicle_number: 'FDTEST01', owner_name: 'Fee Owner', owner_phone: '9811112222', driving_license: 'TS20820190014925' }, customer);
  assert.equal(add.status, 201);
  assert.equal(add.data.vehicle.registration_fee_status, 'unpaid');
  assert.ok(add.data.registration_fee > 0);
  const vehicleId = add.data.vehicle.id;
  const owner = (await pool.query("SELECT id FROM accounts WHERE email='customer1@feedocs.test'")).rows[0].id;
  const tx = (await pool.query(
    `INSERT INTO transactions(customer_id,vehicle_id,reference,payment_type,amount,status,method,manual_utr,manual_paid_on,metadata)
     VALUES($1,$2,'FDTEST-REF1','manual',50,'pending','bank_transfer','UTR99999','2026-11-13','{"purpose":"registration"}') RETURNING id`,
    [owner, vehicleId])).rows[0].id;
  const review = await api(`/api/payments/${tx}/review`, 'PATCH', { action: 'approve' }, admin);
  assert.equal(review.status, 200);
  const v = (await pool.query('SELECT registration_fee_status, registration_transaction_id FROM vehicles WHERE id=$1', [vehicleId])).rows[0];
  assert.equal(v.registration_fee_status, 'paid');
  assert.equal(String(v.registration_transaction_id), String(tx));
  const again = await api('/api/customer/payments/link', 'POST', { vehicle_id: vehicleId, purpose: 'registration' }, customer);
  assert.equal(again.status, 409);
});

test('vehicles added by admin are never charged', async () => {
  const add = await api('/api/vehicles', 'POST', { vehicle_number: 'FDTEST02', owner_name: 'Office Owner', owner_phone: '9822223333' }, admin);
  assert.equal(add.status, 201);
  const v = (await pool.query("SELECT registration_fee_status FROM vehicles WHERE vehicle_number='FDTEST02'")).rows[0];
  assert.equal(v.registration_fee_status, 'not_required');
});

test('documents: owners upload and open their own, never someone else\'s', async () => {
  const mine = (await pool.query("SELECT id FROM vehicles WHERE vehicle_number='FDTEST01'")).rows[0].id;
  const office = (await pool.query("SELECT id FROM vehicles WHERE vehicle_number='FDTEST02'")).rows[0].id;
  const up = await api(`/api/vehicles/${mine}/documents`, 'POST', { document_type: 'Insurance policy', data_url: PDF }, customer);
  assert.equal(up.status, 201);
  const fake = await api(`/api/vehicles/${mine}/documents`, 'POST', { document_type: 'Insurance policy', data_url: 'data:application/pdf;base64,aGVsbG8=' }, customer);
  assert.equal(fake.status, 400);
  // Another customer cannot see, open or delete it.
  assert.equal((await api(`/api/vehicles/${mine}/documents`, 'GET', undefined, otherCustomer)).status, 404);
  assert.equal((await api('/api/download-links', 'POST', { kind: 'file', document_id: up.data.item.id }, otherCustomer)).status, 404);
  assert.equal((await api(`/api/vehicle-documents/${up.data.item.id}`, 'DELETE', undefined, otherCustomer)).status, 404);
  // Nor upload to a vehicle that is not theirs.
  assert.equal((await api(`/api/vehicles/${office}/documents`, 'POST', { document_type: 'Other', data_url: PDF }, customer)).status, 404);
  // The owner gets a working 2-minute link.
  const link = await api('/api/download-links', 'POST', { kind: 'file', document_id: up.data.item.id }, customer);
  assert.equal(link.status, 201);
  const file = await fetch(`${base}${link.data.path}`);
  assert.equal((await file.text()).slice(0, 5), '%PDF-');
  assert.equal((await api(`/api/vehicle-documents/${up.data.item.id}`, 'DELETE', undefined, customer)).status, 200);
});
