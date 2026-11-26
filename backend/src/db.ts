import 'dotenv/config';
import pg from 'pg';

const { Pool, types } = pg;
// Return DATE columns as 'YYYY-MM-DD' strings instead of JS Dates shifted by the server's time zone.
types.setTypeParser(1082, (value: string) => value);
if (!process.env.DATABASE_URL) throw new Error('DATABASE_URL is not set. Copy .env.example to .env (npm run db:init does this).');
export const pool = new Pool({
  connectionString: process.env.DATABASE_URL,
  max: Number(process.env.DATABASE_POOL_SIZE || 10),
  ssl: process.env.DATABASE_SSL === 'true' ? { rejectUnauthorized: false } : undefined,
});
