import 'dotenv/config';
import pg from 'pg';

const { Pool, types } = pg;
// Return DATE columns as 'YYYY-MM-DD' strings instead of JS Dates shifted by the server's time zone.
types.setTypeParser(1082, (value: string) => value);

const defaultDbUrl = process.env.DATABASE_URL || 'postgresql://neondb_owner:npg_xEV7ATUIBe1t@ep-bold-sky-bd9unrp4-pooler.c-8.us-east-2.aws.neon.tech/neondb?sslmode=require';
const isSslNeeded = process.env.DATABASE_SSL === 'true' || defaultDbUrl.includes('sslmode=require');

export const pool = new Pool({
  connectionString: defaultDbUrl,
  max: Number(process.env.DATABASE_POOL_SIZE || 10),
  ssl: isSslNeeded ? { rejectUnauthorized: false } : undefined,
});
