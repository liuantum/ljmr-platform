// Applies SQL files in ../migrations in name order, once each, and records them in schema_migrations.
// Works the same against the local database and the Coolify database (set DATABASE_URL).
import 'dotenv/config';
import { readdir, readFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import { pool } from './db.js';

const dir = fileURLToPath(new URL('../migrations/', import.meta.url));
try {
  await pool.query(`CREATE TABLE IF NOT EXISTS schema_migrations (name TEXT PRIMARY KEY, applied_at TIMESTAMPTZ NOT NULL DEFAULT NOW())`);
  const applied = new Set((await pool.query<{ name: string }>('SELECT name FROM schema_migrations')).rows.map(row => row.name));
  const files = (await readdir(dir)).filter(name => name.endsWith('.sql')).sort();
  let count = 0;
  for (const name of files) {
    if (applied.has(name)) continue;
    const sql = await readFile(dir + name, 'utf8');
    process.stdout.write(`Applying ${name} ... `);
    await pool.query(sql);
    await pool.query('INSERT INTO schema_migrations(name) VALUES($1)', [name]);
    process.stdout.write('done\n');
    count++;
  }
  process.stdout.write(count ? `${count} migration(s) applied.\n` : 'Database is up to date.\n');
} catch (error) {
  process.stderr.write(`Migration failed: ${error instanceof Error ? error.message : String(error)}\n`);
  process.exitCode = 1;
} finally {
  await pool.end();
}
