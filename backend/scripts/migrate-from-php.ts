/**
 * Data Migration from PHP MySQL dump into PostgreSQL
 *
 * Reads u709275561_jmr.sql, parses records, normalizes phones to +91XXXXXXXXXX,
 * detects duplicates, verifies password hashes, and prepares imports.
 *
 * DEFAULT IS DRY RUN: run without --apply to preview counts and duplicate reports.
 * Pass --apply only after review and confirmation.
 */

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { pool } from '../src/db.js';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const SQL_DUMP_PATH = '/Users/likhithbb/Downloads/public_html/u709275561_jmr.sql';

export interface MigrationSummary {
  publicUsersCount: number;
  staffCount: number;
  adminCount: number;
  vehiclesCount: number;
  transactionsCount: number;
  contactsCount: number;
  testimonialsCount: number;
  remindersCount: number;
  staffPerformanceCount: number;
  duplicatePhones: { phone: string; count: number; users: string[] }[];
  invalidPhones: { raw: string; context: string }[];
  bcryptCompatibleHashes: number;
  incompatibleHashes: number;
}

export function normalizePhone(raw: string | null | undefined): string | null {
  if (!raw) return null;
  const digits = String(raw).replace(/\D/g, '');
  if (digits.length === 10) return `+91${digits}`;
  if (digits.length === 12 && digits.startsWith('91')) return `+${digits}`;
  if (digits.length === 11 && digits.startsWith('0')) return `+91${digits.slice(1)}`;
  if (digits.length > 10 && digits.length <= 13) return `+${digits}`;
  return null;
}

export function normalizeBcryptHash(hash: string): string {
  if (hash.startsWith('$2y$')) {
    return '$2a$' + hash.slice(4);
  }
  return hash;
}

export function parseSqlInsertValues(sql: string, tableName: string): any[][] {
  const regex = new RegExp(`INSERT INTO \`${tableName}\` \\(([^)]+)\\) VALUES\\s*([\\s\\S]*?);`, 'gi');
  let match: RegExpExecArray | null;
  const allRows: any[][] = [];

  while ((match = regex.exec(sql)) !== null) {
    const rawValuesBlock = match[2];
    let inString = false;
    let escape = false;
    let currentTuple = '';
    let parenDepth = 0;

    for (let i = 0; i < rawValuesBlock.length; i++) {
      const char = rawValuesBlock[i];
      if (char === '\\' && inString) {
        escape = !escape;
        currentTuple += char;
        continue;
      }
      if (char === "'" && !escape) {
        inString = !inString;
      }
      escape = false;

      if (!inString) {
        if (char === '(') {
          parenDepth++;
          if (parenDepth === 1) {
            currentTuple = '';
            continue;
          }
        } else if (char === ')') {
          parenDepth--;
          if (parenDepth === 0) {
            const values = parseTupleValues(currentTuple);
            allRows.push(values);
            currentTuple = '';
            continue;
          }
        }
      }
      if (parenDepth > 0) {
        currentTuple += char;
      }
    }
  }
  return allRows;
}

function parseTupleValues(tupleStr: string): any[] {
  const values: any[] = [];
  let inString = false;
  let escape = false;
  let currentVal = '';

  for (let i = 0; i < tupleStr.length; i++) {
    const char = tupleStr[i];
    if (char === '\\' && inString) {
      escape = !escape;
      currentVal += char;
      continue;
    }
    if (char === "'" && !escape) {
      inString = !inString;
      continue;
    }
    escape = false;

    if (!inString && char === ',') {
      values.push(cleanVal(currentVal));
      currentVal = '';
    } else {
      currentVal += char;
    }
  }
  values.push(cleanVal(currentVal));
  return values;
}

function cleanVal(val: string): any {
  const trimmed = val.trim();
  if (trimmed === 'NULL' || trimmed === 'null') return null;
  return trimmed.replace(/\\'/g, "'").replace(/\\"/g, '"').replace(/\\\\/g, '\\');
}

export async function analyzeDump(): Promise<MigrationSummary> {
  if (!fs.existsSync(SQL_DUMP_PATH)) {
    throw new Error(`Dump file not found at ${SQL_DUMP_PATH}`);
  }
  const sql = fs.readFileSync(SQL_DUMP_PATH, 'utf8');

  const publicUsers = parseSqlInsertValues(sql, 'public_users');
  const staff = parseSqlInsertValues(sql, 'staff');
  const users = parseSqlInsertValues(sql, 'users');
  const vehicles = parseSqlInsertValues(sql, 'vehicles');
  const transactions = parseSqlInsertValues(sql, 'transactions');
  const contacts = parseSqlInsertValues(sql, 'contacts');
  const testimonials = parseSqlInsertValues(sql, 'testimonials');
  const reminders = parseSqlInsertValues(sql, 'whatsapp_reminders');
  const staffPerformance = parseSqlInsertValues(sql, 'staff_performance');

  const phoneMap = new Map<string, string[]>();
  const invalidPhones: { raw: string; context: string }[] = [];
  let bcryptCount = 0;
  let nonBcryptCount = 0;

  for (const u of publicUsers) {
    const name = u[1] || 'Unknown';
    const rawPhone = u[3];
    const password = u[4] || '';
    if (password.startsWith('$2y$') || password.startsWith('$2a$') || password.startsWith('$2b$')) {
      bcryptCount++;
    } else if (password) {
      nonBcryptCount++;
    }

    const norm = normalizePhone(rawPhone);
    if (!norm) {
      invalidPhones.push({ raw: String(rawPhone), context: `Public user: ${name}` });
    } else {
      const list = phoneMap.get(norm) || [];
      list.push(`User #${u[0]} (${name})`);
      phoneMap.set(norm, list);
    }
  }

  for (const s of staff) {
    const name = s[1] || 'Staff';
    const rawPhone = s[3];
    const password = s[4] || '';
    if (password.startsWith('$2y$') || password.startsWith('$2a$') || password.startsWith('$2b$')) {
      bcryptCount++;
    } else if (password) {
      nonBcryptCount++;
    }

    const norm = normalizePhone(rawPhone);
    if (!norm) {
      invalidPhones.push({ raw: String(rawPhone), context: `Staff: ${name}` });
    } else {
      const list = phoneMap.get(norm) || [];
      list.push(`Staff #${s[0]} (${name})`);
      phoneMap.set(norm, list);
    }
  }

  const duplicates: { phone: string; count: number; users: string[] }[] = [];
  for (const [phone, usersList] of phoneMap.entries()) {
    if (usersList.length > 1) {
      duplicates.push({ phone, count: usersList.length, users: usersList });
    }
  }

  return {
    publicUsersCount: publicUsers.length,
    staffCount: staff.length,
    adminCount: users.filter(u => u[5] === 'admin').length,
    vehiclesCount: vehicles.length,
    transactionsCount: transactions.length,
    contactsCount: contacts.length,
    testimonialsCount: testimonials.length,
    remindersCount: reminders.length,
    staffPerformanceCount: staffPerformance.length,
    duplicatePhones: duplicates,
    invalidPhones,
    bcryptCompatibleHashes: bcryptCount,
    incompatibleHashes: nonBcryptCount,
  };
}

export async function applyMigration(): Promise<void> {
  const sql = fs.readFileSync(SQL_DUMP_PATH, 'utf8');
  const client = await pool.connect();

  try {
    await client.query('BEGIN');
    console.log('Starting transactional data import...');

    // 1. Staff and Admin accounts
    const staffRows = parseSqlInsertValues(sql, 'staff');
    const staffIdMap = new Map<number, string>(); // mysql id -> postgres id

    for (const s of staffRows) {
      const mysqlId = Number(s[0]);
      const fullName = String(s[1] || '').trim();
      const email = String(s[2] || '').trim().toLowerCase();
      const phone = normalizePhone(s[3]) || `+91000000000${mysqlId}`;
      const hash = normalizeBcryptHash(String(s[4] || ''));
      const status = s[5] === 'inactive' ? 'suspended' : 'active';

      const res = await client.query(`
        INSERT INTO accounts (full_name, email, phone, password_hash, role, status)
        VALUES ($1, $2, $3, $4, 'staff', $5)
        ON CONFLICT (email) DO UPDATE SET full_name = EXCLUDED.full_name, phone = EXCLUDED.phone, password_hash = EXCLUDED.password_hash, role = 'staff', status = EXCLUDED.status
        RETURNING id
      `, [fullName, email, phone, hash, status]);
      staffIdMap.set(mysqlId, res.rows[0].id);
    }

    // Admin users
    const userRows = parseSqlInsertValues(sql, 'users');
    for (const u of userRows) {
      if (u[5] === 'admin') {
        const fullName = String(u[1] || 'Admin').trim();
        const email = String(u[2] || '').trim().toLowerCase();
        const phone = normalizePhone(u[3]) || '+919999999999';
        const hash = normalizeBcryptHash(String(u[4] || ''));

        await client.query(`
          INSERT INTO accounts (full_name, email, phone, password_hash, role, status)
          VALUES ($1, $2, $3, $4, 'admin', 'active')
          ON CONFLICT (email) DO UPDATE SET full_name = EXCLUDED.full_name, phone = EXCLUDED.phone, password_hash = EXCLUDED.password_hash, role = 'admin'
        `, [fullName, email, phone, hash]);
      }
    }

    // 2. Customers (public_users)
    const publicUsers = parseSqlInsertValues(sql, 'public_users');
    const customerIdMap = new Map<number, string>();

    for (const u of publicUsers) {
      const mysqlId = Number(u[0]);
      const fullName = String(u[1] || '').trim();
      const email = String(u[2] || '').trim().toLowerCase();
      const phone = normalizePhone(u[3]) || `+91111111111${mysqlId}`;
      const hash = normalizeBcryptHash(String(u[4] || ''));
      const status = u[10] === 'blocked' ? 'suspended' : 'active';

      const res = await client.query(`
        INSERT INTO accounts (full_name, email, phone, password_hash, role, status)
        VALUES ($1, $2, $3, $4, 'customer', $5)
        ON CONFLICT (email) DO UPDATE SET full_name = EXCLUDED.full_name, phone = EXCLUDED.phone, password_hash = EXCLUDED.password_hash, status = EXCLUDED.status
        RETURNING id
      `, [fullName, email, phone, hash, status]);
      customerIdMap.set(mysqlId, res.rows[0].id);
    }

    // 3. Vehicles
    const vehicleRows = parseSqlInsertValues(sql, 'vehicles');
    const vehicleIdMap = new Map<number, string>();

    for (const v of vehicleRows) {
      const mysqlId = Number(v[0]);
      const publicUserId = v[1] ? customerIdMap.get(Number(v[1])) || null : null;
      const vehicleNumber = String(v[4] || '').trim().toUpperCase();
      const ownerName = String(v[5] || 'Unknown').trim();
      const registeringAuthority = v[6] || '';
      const vehicleClass = v[7] || '';
      const fuelType = v[8] || '';
      const vehicleAge = v[9] || '';
      const hypothecated = v[10] || '';
      const vehicleStatus = v[11] || 'ACTIVE';
      const regDate = v[12] && v[12] !== '0000-00-00' ? v[12] : null;
      const fitDate = v[13] && v[13] !== '0000-00-00' ? v[13] : null;
      const insDate = v[14] && v[14] !== '0000-00-00' ? v[14] : null;
      const taxDate = v[15] && v[15] !== '0000-00-00' ? v[15] : null;
      const permitDate = v[16] && v[16] !== '0000-00-00' ? v[16] : null;
      const natPermitDate = v[17] && v[17] !== '0000-00-00' ? v[17] : null;
      const puccDate = (v[18] && v[18] !== '0000-00-00') ? v[18] : (v[25] && v[25] !== '0000-00-00' ? v[25] : null);
      const lmvDate = v[19] && v[19] !== '0000-00-00' ? v[19] : null;
      const transDate = v[20] && v[20] !== '0000-00-00' ? v[20] : null;
      const approvalStatus = ['approved', 'rejected', 'pending'].includes(v[22]) ? v[22] : 'approved';
      const assignedStaffId = v[23] ? staffIdMap.get(Number(v[23])) || null : null;
      const ownerPhone = normalizePhone(v[26]) || null;
      const dl = v[27] || null;
      const altPhone = normalizePhone(v[28]) || null;

      if (!vehicleNumber) continue;

      const res = await client.query(`
        INSERT INTO vehicles (
          vehicle_number, owner_name, owner_phone, alternate_phone, driving_license,
          registering_authority, vehicle_class, fuel_type, vehicle_age, hypothecated,
          vehicle_status, registration_date, fitness_valid_until, insurance_valid_until,
          tax_valid_until, permit_valid_until, national_permit_valid_until, pucc_valid_until,
          lmv_mcmg_valid_until, transport_valid_until, approval_status, assigned_staff_id, customer_id
        ) VALUES (
          $1, $2, $3, $4, $5,
          $6, $7, $8, $9, $10,
          $11, $12, $13, $14,
          $15, $16, $17, $18,
          $19, $20, $21, $22, $23
        )
        ON CONFLICT (vehicle_number) DO UPDATE SET
          owner_name = EXCLUDED.owner_name,
          owner_phone = COALESCE(EXCLUDED.owner_phone, vehicles.owner_phone),
          alternate_phone = COALESCE(EXCLUDED.alternate_phone, vehicles.alternate_phone),
          fitness_valid_until = COALESCE(EXCLUDED.fitness_valid_until, vehicles.fitness_valid_until),
          insurance_valid_until = COALESCE(EXCLUDED.insurance_valid_until, vehicles.insurance_valid_until),
          tax_valid_until = COALESCE(EXCLUDED.tax_valid_until, vehicles.tax_valid_until),
          permit_valid_until = COALESCE(EXCLUDED.permit_valid_until, vehicles.permit_valid_until),
          national_permit_valid_until = COALESCE(EXCLUDED.national_permit_valid_until, vehicles.national_permit_valid_until),
          pucc_valid_until = COALESCE(EXCLUDED.pucc_valid_until, vehicles.pucc_valid_until)
        RETURNING id
      `, [
        vehicleNumber, ownerName, ownerPhone, altPhone, dl,
        registeringAuthority, vehicleClass, fuelType, vehicleAge, hypothecated,
        vehicleStatus, regDate, fitDate, insDate,
        taxDate, permitDate, natPermitDate, puccDate,
        lmvDate, transDate, approvalStatus, assignedStaffId, publicUserId
      ]);
      vehicleIdMap.set(mysqlId, res.rows[0].id);
    }

    // 4. Testimonials
    const testRows = parseSqlInsertValues(sql, 'testimonials');
    for (const t of testRows) {
      const name = String(t[1] || 'Customer').trim();
      const content = String(t[2] || '').trim();
      const rating = Math.min(5, Math.max(1, Number(t[3]) || 5));
      const status = t[4] === 'rejected' ? 'rejected' : 'approved';
      if (content) {
        await client.query(`
          INSERT INTO testimonials (name, comment, rating, status)
          VALUES ($1, $2, $3, $4)
        `, [name, content, rating, status]);
      }
    }

    // 5. WhatsApp Reminders (deduplication)
    const reminderRows = parseSqlInsertValues(sql, 'whatsapp_reminders');
    const docKeyMap: Record<string, string> = {
      insurance: 'Insurance',
      fitness: 'Fitness certificate',
      tax: 'Road tax',
      permit: 'Permit',
      national_permit: 'National permit',
      pucc: 'PUC certificate',
      lmv_mcmg: 'LMV/MCWG licence',
      trans: 'TRANS validity',
    };

    for (const r of reminderRows) {
      const mysqlVehId = Number(r[1]);
      const pgVehId = vehicleIdMap.get(mysqlVehId);
      if (!pgVehId) continue;
      const rawKey = String(r[2] || '');
      const docKey = docKeyMap[rawKey] || rawKey;
      const expiry = r[3];
      const threshold = Number(r[4]) || 0;
      const sentAt = r[5] ? new Date(r[5]) : new Date();

      await client.query(`
        INSERT INTO reminders (vehicle_id, document_key, expires_on, threshold_days, channel, status, sent_at)
        VALUES ($1, $2, $3::date, $4, 'whatsapp', 'sent', $5)
        ON CONFLICT (vehicle_id, document_key, expires_on, threshold_days, channel) DO NOTHING
      `, [pgVehId, docKey, expiry, threshold, sentAt]);
    }

    // 6. Staff Monthly Performance
    const perfRows = parseSqlInsertValues(sql, 'staff_performance');
    for (const p of perfRows) {
      const mysqlStaffId = Number(p[1]);
      const pgStaffId = staffIdMap.get(mysqlStaffId);
      if (!pgStaffId) continue;
      const added = Number(p[2]) || 0;
      const waSent = Number(p[3]) || 0;
      const smsSent = Number(p[4]) || 0;
      const updated = Number(p[5]) || 0;
      const month = Number(p[6]) || 1;
      const year = Number(p[7]) || 2026;
      const period = `${year}-${String(month).padStart(2, '0')}-01`;

      await client.query(`
        INSERT INTO staff_monthly_performance (staff_id, period, vehicles_added, vehicles_updated, whatsapp_sent, sms_sent)
        VALUES ($1, $2::date, $3, $4, $5, $6)
        ON CONFLICT (staff_id, period) DO UPDATE SET
          vehicles_added = EXCLUDED.vehicles_added,
          vehicles_updated = EXCLUDED.vehicles_updated,
          whatsapp_sent = EXCLUDED.whatsapp_sent,
          sms_sent = EXCLUDED.sms_sent
      `, [pgStaffId, period, added, updated, waSent, smsSent]);
    }

    await client.query('COMMIT');
    console.log('Migration successfully applied and committed!');
  } catch (err) {
    await client.query('ROLLBACK');
    console.error('Migration failed and was rolled back:', err);
    throw err;
  } finally {
    client.release();
  }
}

// CLI runner
if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const isApply = process.argv.includes('--apply');
  console.log(`=== PHP MySQL Dump Migration Inspector ===`);
  console.log(`Source: ${SQL_DUMP_PATH}`);
  console.log(`Mode: ${isApply ? 'APPLY MIGRATION (Live)' : 'DRY RUN ONLY (Safe Analysis)'}`);
  console.log(`------------------------------------------`);

  analyzeDump().then(async summary => {
    console.log(`\nRECORD COUNTS:`);
    console.log(`- Customers (public_users):     ${summary.publicUsersCount}`);
    console.log(`- Staff members (staff):        ${summary.staffCount}`);
    console.log(`- Administrators (users):       ${summary.adminCount}`);
    console.log(`- Vehicles:                     ${summary.vehiclesCount}`);
    console.log(`- Transactions:                 ${summary.transactionsCount}`);
    console.log(`- Contacts (inbox):             ${summary.contactsCount}`);
    console.log(`- Testimonials:                 ${summary.testimonialsCount}`);
    console.log(`- WhatsApp Reminders (dedupe):  ${summary.remindersCount}`);
    console.log(`- Staff Monthly Performance:    ${summary.staffPerformanceCount}`);

    console.log(`\nSECURITY & HASHES:`);
    console.log(`- Bcrypt compatible hashes:     ${summary.bcryptCompatibleHashes}`);
    console.log(`- Incompatible hashes:          ${summary.incompatibleHashes} (will require password reset if any)`);

    console.log(`\nPHONE NORMALIZATION & DUPLICATES:`);
    console.log(`- Duplicate phone numbers:      ${summary.duplicatePhones.length}`);
    for (const dup of summary.duplicatePhones.slice(0, 10)) {
      console.log(`  * ${dup.phone} (${dup.count} accounts): ${dup.users.join(', ')}`);
    }

    if (isApply) {
      console.log(`\nApplying migration to database...`);
      await applyMigration();
    } else {
      console.log(`\nDry run analysis complete.`);
      console.log(`Database was NOT modified. Counts are reported above.`);
    }
  }).catch(err => {
    console.error('Error in migration script:', err);
    process.exit(1);
  });
}
