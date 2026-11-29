import { initializeApp, getApps, cert } from 'firebase-admin/app';
import { getMessaging, type SendResponse } from 'firebase-admin/messaging';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { pool } from './db.js';
import { decryptIntegrationSecret } from './integration-secrets.js';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

let initialized = false;

export async function initFirebaseAdmin(): Promise<boolean> {
  if (initialized) return true;
  if (getApps().length > 0) {
    initialized = true;
    return true;
  }
  try {
    let serviceAccount: any = null;

    if (process.env.FIREBASE_SERVICE_ACCOUNT_B64) {
      const decoded = Buffer.from(process.env.FIREBASE_SERVICE_ACCOUNT_B64, 'base64').toString('utf-8');
      serviceAccount = JSON.parse(decoded);
    } else if (process.env.FIREBASE_SERVICE_ACCOUNT) {
      serviceAccount = JSON.parse(process.env.FIREBASE_SERVICE_ACCOUNT);
    } else {
      const candidates = [
        path.join(__dirname, '..', 'firebase-service-account.json'),
        path.join(__dirname, 'firebase-service-account.json'),
        path.join(process.cwd(), 'firebase-service-account.json'),
        path.join(process.cwd(), 'backend', 'firebase-service-account.json'),
      ];
      for (const p of candidates) {
        if (fs.existsSync(p)) {
          try { serviceAccount = JSON.parse(fs.readFileSync(p, 'utf-8')); break; } catch {}
        }
      }
      if (!serviceAccount) {
        // Fallback: check encrypted integration secrets stored in settings table
        try {
          const res = await pool.query("SELECT value FROM settings WHERE key='firebase_service_account_encrypted'");
          if (res.rows[0]?.value) {
            const raw = decryptIntegrationSecret(String(res.rows[0].value));
            serviceAccount = JSON.parse(raw);
          }
        } catch {}
      }
    }
    if (serviceAccount && serviceAccount.project_id && serviceAccount.private_key) {
      initializeApp({
        credential: cert(serviceAccount),
      });
      initialized = true;
      console.log('Firebase Admin SDK initialized successfully for project:', serviceAccount.project_id);
      return true;
    }
  } catch (error) {
    console.error('Failed to initialize Firebase Admin SDK:', error);
  }
  return false;
}

export async function sendPushNotification(
  accountId: string | number,
  title: string,
  body: string,
  data: Record<string, string> = {}
): Promise<number> {
  if (!await initFirebaseAdmin()) {
    return 0;
  }

  try {
    const { rows } = await pool.query(
      'SELECT id, device_token FROM device_push_tokens WHERE account_id = $1',
      [accountId]
    );

    if (!rows.length) return 0;

    const tokens = rows.map((r: any) => String(r.device_token));
    const response = await getMessaging().sendEachForMulticast({
      tokens,
      notification: {
        title,
        body,
      },
      data,
      android: {
        priority: 'high',
        notification: {
          sound: 'default',
          channelId: 'ljmr_push_notifications',
          clickAction: 'FLUTTER_NOTIFICATION_CLICK',
        },
      },
      apns: {
        payload: {
          aps: {
            sound: 'default',
            badge: 1,
          },
        },
      },
    });

    const failedTokens: string[] = [];
    response.responses.forEach((resp: SendResponse, idx: number) => {
      if (!resp.success && resp.error) {
        const code = resp.error.code;
        if (
          code === 'messaging/invalid-registration-token' ||
          code === 'messaging/registration-token-not-registered'
        ) {
          failedTokens.push(tokens[idx]);
        }
      }
    });

    if (failedTokens.length) {
      await pool.query(
        'DELETE FROM device_push_tokens WHERE device_token = ANY($1)',
        [failedTokens]
      );
    }

    return response.successCount;
  } catch (error) {
    console.error('Error sending push notification via Firebase:', error);
    return 0;
  }
}
