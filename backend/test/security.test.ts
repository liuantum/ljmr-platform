// Regression tests for sign-in and access-control fixes. Runs against the local database (npm run db:start);
// every row it creates uses the @security.test email domain or 90000001xx phones and is removed afterwards.
import test, { after, before } from 'node:test';
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import type { AddressInfo } from 'node:net';
import type { Server } from 'node:http';
import bcrypt from 'bcryptjs';
import { app } from '../src/index.js';
import { pool } from '../src/db.js';

let server: Server;
let base = '';
const PASSWORD = 'Security-test-pass-1';

const phone = (n: number) => `90000001${String(n).padStart(2, '0')}`;
const sha = (v: string) => createHash('sha256').update(v).digest('hex');

async function api(path: string, body?: unknown, cookie?: string) {
  const res = await fetch(`${base}${path}`, {
    method: body === undefined ? 'GET' : 'POST',
    headers: { 'Content-Type': 'application/json', ...(cookie ? { Cookie: cookie } : {}) },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const data: any = await res.json().catch(() => ({}));
  return { status: res.status, data, cookie: res.headers.get('set-cookie')?.split(';')[0] };
}

async function account(role: 'customer' | 'staff' | 'admin', n: number) {
  const { rows } = await pool.query(
    `INSERT INTO accounts(full_name,email,phone,password_hash,role,status) VALUES($1,$2,$3,$4,$5,'active') RETURNING id`,
    [`Security ${role} ${n}`, `${role}${n}@security.test`, `+91${phone(n)}`, await bcrypt.hash(PASSWORD, 4), role]);
  return rows[0].id as string;
}

/** Plants a known OTP so tests do not depend on WhatsApp/SMS delivery. */
async function plantOtp(n: number, purpose: string, code = '123456') {
  await pool.query(`INSERT INTO otp_codes(phone,code_hash,purpose,expires_at) VALUES($1,$2,$3,NOW()+interval '5 minutes')`,
    [`+91${phone(n)}`, sha(`+91${phone(n)}:${code}:${purpose}`), purpose]);
}

async function cleanup() {
  await pool.query("DELETE FROM vehicles WHERE vehicle_number LIKE 'SECTEST%'");
  await pool.query("DELETE FROM otp_codes WHERE phone LIKE '+9190000001%'");
  await pool.query("DELETE FROM activity_logs WHERE account_id IN (SELECT id FROM accounts WHERE email LIKE '%@security.test')");
  await pool.query("DELETE FROM accounts WHERE email LIKE '%@security.test'");
  await pool.query("UPDATE settings SET value='false'::jsonb WHERE key='two_factor_admin_staff'");
}

before(async () => {
  await cleanup();
  server = app.listen(0);
  base = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
});
after(async () => {
  await cleanup();
  server.close();
  await pool.end();
});

test('OTP registration never signs into an existing staff account', async () => {
  await account('staff', 1);
  const request = await api('/api/auth/otp/request', { phone: phone(1), purpose: 'register' });
  assert.equal(request.status, 409);
  await plantOtp(1, 'register');
  const verify = await api('/api/auth/otp/verify', { phone: phone(1), code: '123456', purpose: 'register', full_name: 'Intruder', accept_terms: true });
  assert.notEqual(verify.status, 200);
  assert.notEqual(verify.status, 201);
  assert.equal(verify.data.account, undefined);
});

test('two-step verification cannot be skipped when staff have no phone', async () => {
  const id = await account('staff', 2);
  await pool.query('UPDATE accounts SET phone=NULL, two_factor_enabled=true WHERE id=$1', [id]);
  const login = await api('/api/auth/login', { identifier: 'staff2@security.test', password: PASSWORD });
  assert.equal(login.status, 403);
  assert.equal(login.data.account, undefined);
});

test('two-step verification is required for staff when switched on', async () => {
  await account('staff', 3);
  await pool.query("INSERT INTO settings(key,value) VALUES('two_factor_admin_staff','true'::jsonb) ON CONFLICT(key) DO UPDATE SET value='true'::jsonb");
  const login = await api('/api/auth/login', { identifier: 'staff3@security.test', password: PASSWORD });
  assert.equal(login.status, 200);
  assert.equal(login.data.requires_2fa, true);
  assert.equal(login.data.account, undefined);
  await pool.query("UPDATE settings SET value='false'::jsonb WHERE key='two_factor_admin_staff'");
});

test('phone password reset only changes the customer account', async () => {
  await account('staff', 4);
  await plantOtp(4, 'reset');
  const reset = await api('/api/auth/reset-password-otp', { phone: phone(4), code: '123456', new_password: 'Another-pass-123' });
  assert.equal(reset.status, 404);
  const login = await api('/api/auth/login', { identifier: 'staff4@security.test', password: PASSWORD });
  assert.equal(login.status, 200, 'staff password must be unchanged');
});

test('OTP cooldown returns 429 with a readable message, not a 500', async () => {
  await account('customer', 5);
  const first = await api('/api/auth/otp/request', { phone: phone(5), purpose: 'login' });
  assert.equal(first.status, 200);
  const second = await api('/api/auth/otp/request', { phone: phone(5), purpose: 'login' });
  assert.equal(second.status, 429);
  assert.match(second.data.error, /wait/i);
});

test('staff cannot run or accept Vahan checks on vehicles not assigned to them', async () => {
  await account('staff', 6);
  const { rows } = await pool.query(
    "INSERT INTO vehicles(vehicle_number,owner_name,approval_status,vahan_data) VALUES('SECTEST0001','Owner','approved','{\"rcOwnerName\":\"X\"}'::jsonb) RETURNING id");
  const login = await api('/api/auth/login', { identifier: 'staff6@security.test', password: PASSWORD });
  assert.equal(login.status, 200);
  const verify = await api(`/api/vehicles/${rows[0].id}/verify-vahan`, {}, login.cookie);
  assert.equal(verify.status, 404);
  const accept = await api(`/api/vehicles/${rows[0].id}/accept-vahan`, {}, login.cookie);
  assert.equal(accept.status, 404);
});

test('deleted vehicles disappear from the public status lookup', async () => {
  await pool.query("INSERT INTO vehicles(vehicle_number,owner_name,approval_status) VALUES('SECTEST0002','Owner','approved')");
  assert.equal((await api('/api/public/vehicles/SECTEST0002')).status, 200);
  await pool.query("UPDATE vehicles SET deleted_at=NOW() WHERE vehicle_number='SECTEST0002'");
  assert.equal((await api('/api/public/vehicles/SECTEST0002')).status, 404);
});
