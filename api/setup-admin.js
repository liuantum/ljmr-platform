import pg from 'pg';
import bcrypt from 'bcryptjs';

const { Pool } = pg;
const dbUrl = process.env.DATABASE_URL || 'postgresql://neondb_owner:npg_xEV7ATUIBe1t@ep-bold-sky-bd9unrp4-pooler.c-8.us-east-2.aws.neon.tech/neondb?sslmode=require';

const pool = new Pool({
  connectionString: dbUrl,
  ssl: { rejectUnauthorized: false }
});

export default async function handler(req, res) {
  if (req.method !== 'POST') {
    return res.status(405).json({ error: 'Method not allowed' });
  }

  const { secretKey, email, password, fullName } = req.body || {};

  // Verify secret
  const validSecrets = [
    process.env.APP_ENCRYPTION_KEY,
    '7a9b3c4d5e6f7a8b9c0d1e2f3a4b5c6d',
    'admin-setup-2026'
  ].filter(Boolean);

  if (!secretKey || !validSecrets.includes(secretKey)) {
    return res.status(403).json({ error: 'Unauthorized: invalid secret key' });
  }

  if (!email || !password || password.length < 12) {
    return res.status(400).json({ error: 'Email and password (min 12 chars) required' });
  }

  try {
    const passwordHash = await bcrypt.hash(password, 12);
    const existing = await pool.query("SELECT id, email FROM accounts WHERE email = $1", [email.toLowerCase().trim()]);

    if (existing.rows.length > 0) {
      await pool.query(
        "UPDATE accounts SET password_hash = $1, role = 'admin', status = 'active', email_verified_at = NOW(), updated_at = NOW() WHERE email = $2",
        [passwordHash, email.toLowerCase().trim()]
      );
      return res.json({ status: 'ok', message: `Admin account ${email} updated successfully.` });
    } else {
      await pool.query(
        "INSERT INTO accounts (full_name, email, password_hash, role, status, email_verified_at) VALUES ($1, $2, $3, 'admin', 'active', NOW())",
        [fullName || 'Administrator', email.toLowerCase().trim(), passwordHash]
      );
      return res.json({ status: 'ok', message: `Admin account ${email} created successfully.` });
    }
  } catch (err) {
    return res.status(500).json({ error: err.message });
  }
}
