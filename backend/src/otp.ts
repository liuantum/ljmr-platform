/**
 * WhatsApp & SMS OTP Authentication Service
 *
 * Implements 6-digit OTP delivery via WhatsApp authentication template
 * (with automatic SMS fallback), rate limits (per IP & per phone),
 * 5-minute expiry, 5 attempt limit, and resend cooldown.
 */

import crypto from 'node:crypto';
import { pool } from './db.js';
import { sendNotification } from './index.js';

export interface OtpRequestResult {
  ok: boolean;
  channel: 'whatsapp' | 'sms' | 'dev log';
  phone: string;
  cooldownSeconds: number;
  message?: string;
}

export interface OtpVerifyResult {
  valid: boolean;
  error?: string;
  account?: any;
}

// In-memory rate limiting tracker (per IP and per phone)
const ipRequestHistory = new Map<string, number[]>();
const phoneRequestHistory = new Map<string, number[]>();

export function normalizeMobile(input: string): string | null {
  const digits = String(input || '').replace(/\D/g, '');
  if (digits.length === 10) return `+91${digits}`;
  if (digits.length === 12 && digits.startsWith('91')) return `+${digits}`;
  if (digits.length === 11 && digits.startsWith('0')) return `+91${digits.slice(1)}`;
  if (digits.length > 10 && digits.length <= 13) return `+${digits}`;
  return null;
}

function checkRateLimits(ip: string, phone: string): { allowed: boolean; reason?: string } {
  const now = Date.now();
  const windowMs = 15 * 60 * 1000; // 15 mins

  // Clean old entries
  const ipHits = (ipRequestHistory.get(ip) || []).filter(t => now - t < windowMs);
  const phoneHits = (phoneRequestHistory.get(phone) || []).filter(t => now - t < windowMs);

  if (ipHits.length >= 8) {
    return { allowed: false, reason: 'Too many OTP requests from your network. Please wait a few minutes.' };
  }
  if (phoneHits.length >= 4) {
    return { allowed: false, reason: 'Too many OTP requests for this phone number. Please wait 15 minutes.' };
  }

  // 60-second cooldown check
  const lastPhoneHit = phoneHits[phoneHits.length - 1];
  if (lastPhoneHit && now - lastPhoneHit < 60_000) {
    const waitSec = Math.ceil((60_000 - (now - lastPhoneHit)) / 1000);
    return { allowed: false, reason: `Please wait ${waitSec}s before requesting a new code.` };
  }

  ipHits.push(now);
  phoneHits.push(now);
  ipRequestHistory.set(ip, ipHits);
  phoneRequestHistory.set(phone, phoneHits);

  return { allowed: true };
}

/** OTP template name: the WhatsApp settings form first, then the older stand-alone setting. */
async function otpWhatsappTemplate(): Promise<string> {
  const saved = (await pool.query("SELECT public_config->>'template_otp' AS name FROM notification_channels WHERE channel='whatsapp'")).rows[0]?.name;
  if (typeof saved === 'string' && saved.trim()) return saved.trim();
  const legacy = (await pool.query("SELECT value FROM settings WHERE key='otp_whatsapp_template'")).rows[0]?.value;
  return typeof legacy === 'string' ? legacy.trim() : '';
}

export async function requestOtp(
  phoneInput: string,
  purpose: 'login' | 'register' | '2fa' | 'reset',
  ip: string
): Promise<OtpRequestResult> {
  const phone = normalizeMobile(phoneInput);
  if (!phone) {
    throw new Error('Enter a valid 10-digit mobile number.');
  }

  const rateCheck = checkRateLimits(ip, phone);
  if (!rateCheck.allowed) {
    throw new Error(rateCheck.reason);
  }

  // Generate secure 6-digit code
  const code = crypto.randomInt(100000, 999999).toString();
  const codeHash = crypto.createHash('sha256').update(`${phone}:${code}:${purpose}`).digest('hex');
  const expiresAt = new Date(Date.now() + 5 * 60 * 1000); // 5 minutes

  // Invalidate any prior active OTPs for this phone + purpose
  await pool.query(
    "UPDATE otp_codes SET verified_at = NOW() WHERE phone = $1 AND purpose = $2 AND verified_at IS NULL",
    [phone, purpose]
  );

  let sentChannel: OtpRequestResult['channel'] = 'whatsapp';
  const messageText = `Your Lalitha JMR verification code is ${code}. It expires in 5 minutes. Do not share this OTP with anyone.`;
  // WhatsApp only allows codes through an approved AUTHENTICATION template, sent with stype=auth
  // (Settings > Messaging > WhatsApp > OTP template). Without one, codes go by SMS.
  const waTemplate = await otpWhatsappTemplate();

  try {
    if (!waTemplate) throw new Error('No WhatsApp authentication template is configured.');
    await sendNotification('whatsapp', phone, messageText, waTemplate, [code], undefined, { auth: true });
    sentChannel = 'whatsapp';
  } catch (waError) {
    if (waTemplate) console.warn(`WhatsApp OTP failed for ${phone}, falling back to SMS:`, waError);
    try {
      // SMS Fallback
      await sendNotification('sms', phone, messageText);
      sentChannel = 'sms';
    } catch (smsError) {
      console.warn(`SMS fallback OTP also failed for ${phone}:`, smsError);
      // In local dev/staging if no SMS gateway credentials configured, allow code in log for testing
      if (process.env.NODE_ENV !== 'production') {
        console.log(`[DEV OTP] Phone: ${phone}, Code: ${code}, Purpose: ${purpose}`);
        sentChannel = 'dev log';
      } else {
        throw new Error('Could not deliver verification code via WhatsApp or SMS. Please try again or contact support.');
      }
    }
  }

  // Record OTP in database
  await pool.query(
    `INSERT INTO otp_codes (phone, code_hash, purpose, attempts, expires_at, channel)
     VALUES ($1, $2, $3, 0, $4, $5)`,
    [phone, codeHash, purpose, expiresAt, sentChannel]
  );

  return {
    ok: true,
    channel: sentChannel,
    phone,
    cooldownSeconds: 60,
    message: sentChannel === 'dev log'
      ? 'Development mode: no WhatsApp/SMS is set up, so the code was written to the server log.'
      : `Verification code sent via ${sentChannel === 'whatsapp' ? 'WhatsApp' : 'SMS'}.`,
  };
}

export async function verifyOtp(
  phoneInput: string,
  code: string,
  purpose: 'login' | 'register' | '2fa' | 'reset'
): Promise<OtpVerifyResult> {
  const phone = normalizeMobile(phoneInput);
  if (!phone || !/^\d{6}$/.test(code.trim())) {
    return { valid: false, error: 'Enter a valid 6-digit code.' };
  }

  const { rows } = await pool.query(
    `SELECT id, code_hash, attempts, expires_at, verified_at
     FROM otp_codes
     WHERE phone = $1 AND purpose = $2 AND verified_at IS NULL
     ORDER BY created_at DESC LIMIT 1`,
    [phone, purpose]
  );

  const otp = rows[0];
  if (!otp) {
    return { valid: false, error: 'No active verification code found. Request a new code.' };
  }

  if (new Date(otp.expires_at) < new Date()) {
    await pool.query("UPDATE otp_codes SET verified_at = NOW() WHERE id = $1", [otp.id]);
    return { valid: false, error: 'Verification code has expired. Request a new one.' };
  }

  if (otp.attempts >= 5) {
    await pool.query("UPDATE otp_codes SET verified_at = NOW() WHERE id = $1", [otp.id]);
    return { valid: false, error: 'Too many incorrect attempts. Request a new verification code.' };
  }

  const expectedHash = crypto.createHash('sha256').update(`${phone}:${code.trim()}:${purpose}`).digest('hex');
  if (crypto.timingSafeEqual(Buffer.from(expectedHash), Buffer.from(otp.code_hash))) {
    // Valid OTP
    await pool.query("UPDATE otp_codes SET verified_at = NOW() WHERE id = $1", [otp.id]);
    return { valid: true };
  }

  // Incorrect code -> increment attempts
  await pool.query("UPDATE otp_codes SET attempts = attempts + 1 WHERE id = $1", [otp.id]);
  const remaining = 4 - otp.attempts;
  return {
    valid: false,
    error: `Incorrect verification code. ${remaining > 0 ? `${remaining} attempts remaining.` : 'Code invalidated.'}`,
  };
}

