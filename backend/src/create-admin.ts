import 'dotenv/config';
import readline from 'node:readline';
import bcrypt from 'bcryptjs';
import { pool } from './db.js';

const rl = readline.createInterface({ input: process.stdin, output: process.stdout });
const ask = (label: string) => new Promise<string>(resolve => rl.question(label, resolve));
async function askHidden(label: string) {
  if (!process.stdin.isTTY || !process.stdin.setRawMode) return ask(label);
  process.stdout.write(label);
  rl.close();
  process.stdin.setRawMode(true);
  process.stdin.resume();
  let value = '';
  return new Promise<string>((resolve, reject) => {
    const onData = (buffer: Buffer) => {
      const char = buffer.toString();
      if (char === '\u0003') { process.stdout.write('\n'); process.exit(130); }
      if (char === '\r' || char === '\n') {
        process.stdin.setRawMode(false);
        process.stdin.pause();
        process.stdin.off('data', onData);
        process.stdout.write('\n');
        resolve(value);
      } else if (char === '\u007f' || char === '\b') value = value.slice(0, -1);
      else if (char >= ' ') value += char;
    };
    process.stdin.on('data', onData);
  });
}
try {
  const existing = await pool.query("SELECT COUNT(*)::int AS count FROM accounts WHERE role='admin'");
  if (existing.rows[0].count) throw new Error('An administrator account already exists. Use the Team screen to manage access.');
  // ADMIN_NAME / ADMIN_EMAIL / ADMIN_PASSWORD let a server (for example a Coolify one-off command) create the first admin without prompts.
  const fromEnv = Boolean(process.env.ADMIN_EMAIL && process.env.ADMIN_PASSWORD);
  const fullName = (fromEnv ? process.env.ADMIN_NAME || 'Administrator' : await ask('Administrator name: ')).trim();
  const email = (fromEnv ? String(process.env.ADMIN_EMAIL) : await ask('Administrator email: ')).trim().toLowerCase();
  const password = fromEnv ? String(process.env.ADMIN_PASSWORD) : await askHidden('Password (12+ characters): ');
  if (fullName.length < 2 || !/^\S+@\S+\.\S+$/.test(email) || password.length < 12) throw new Error('Enter a name, valid email, and a password of at least 12 characters.');
  const passwordHash = await bcrypt.hash(password, 12);
  await pool.query("INSERT INTO accounts (full_name,email,password_hash,role,status,email_verified_at) VALUES ($1,$2,$3,'admin','active',NOW())", [fullName,email,passwordHash]);
  process.stdout.write(`Administrator ${email} created. You can now sign in to the app.\n`);
} catch (error) {
  process.stderr.write(`${error instanceof Error ? error.message : 'Could not create administrator.'}\n`);
  process.exitCode = 1;
} finally {
  rl.close();
  await pool.end();
}
