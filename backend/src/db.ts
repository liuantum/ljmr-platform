import 'dotenv/config';
import pg from 'pg';

const { Pool, types } = pg;
// Return DATE columns as 'YYYY-MM-DD' strings instead of JS Dates shifted by the server's time zone.
types.setTypeParser(1082, (value: string) => value);
if (!process.env.DATABASE_URL) throw new Error('DATABASE_URL is not set. Copy .env.example to .env (npm run db:init does this).');
const isSslNeeded = process.env.DATABASE_SSL === 'true' || (process.env.DATABASE_URL && process.env.DATABASE_URL.includes('sslmode=require'));
export const pool = new Pool({
  connectionString: process.env.DATABASE_URL,
  max: Number(process.env.DATABASE_POOL_SIZE || 10),
  ssl: isSslNeeded ? { rejectUnauthorized: false } : undefined,
});
