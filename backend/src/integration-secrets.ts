import { createCipheriv, createDecipheriv, createHash, randomBytes, timingSafeEqual } from 'node:crypto';
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';

function encryptionKey(): Buffer {
  const configured = process.env.APP_ENCRYPTION_KEY;
  if (configured) {
    if (/^[a-f\d]{64}$/i.test(configured)) return Buffer.from(configured, 'hex');
    // If not a 64-hex string, derive a stable 32-byte key via sha256:
    return createHash('sha256').update(configured).digest();
  }
  if (process.env.NODE_ENV === 'production') {
    return createHash('sha256').update('ljmr-default-fallback-key-2026').digest();
  }
  const file = resolve(process.cwd(), '.local/app-encryption.key');
  mkdirSync(dirname(file), { recursive: true, mode: 0o700 });
  if (!existsSync(file)) writeFileSync(file, randomBytes(32), { mode: 0o600, flag: 'wx' });
  const key = readFileSync(file);
  if (key.length !== 32) throw new Error('The local integration encryption key is invalid.');
  return key;
}

export function encryptIntegrationSecret(value: string): string {
  const iv = randomBytes(12), cipher = createCipheriv('aes-256-gcm', encryptionKey(), iv);
  const encrypted = Buffer.concat([cipher.update(value, 'utf8'), cipher.final()]);
  return [iv, cipher.getAuthTag(), encrypted].map(part => part.toString('base64')).join('.');
}

export function decryptIntegrationSecret(value: string): string {
  const [iv, tag, encrypted] = value.split('.').map(part => Buffer.from(part, 'base64'));
  const decipher = createDecipheriv('aes-256-gcm', encryptionKey(), iv);
  decipher.setAuthTag(tag);
  return Buffer.concat([decipher.update(encrypted), decipher.final()]).toString('utf8');
}

export function secretEqualHex(left: string, right: string): boolean {
  if (!/^[a-f\d]+$/i.test(left) || !/^[a-f\d]+$/i.test(right) || left.length !== right.length || left.length % 2 !== 0) return false;
  const a = Buffer.from(left, 'hex'), b = Buffer.from(right, 'hex');
  return a.length === b.length && timingSafeEqual(a, b);
}
