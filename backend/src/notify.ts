// Customer notifications: saved to the customer's in-app inbox (Notifications screen) and, when the admin turns it on
// (Settings → Alerts & security → Instant alerts), also sent at once by SMS and/or email.
// There is no server push. Expiry reminders are scheduled on the phone by the app (app/lib/src/core/reminders.dart)
// and sent by SMS/WhatsApp/email from alerts-engine.ts.
import { pool } from './db.js';
import { sendNotification } from './index.js';
import { sendPushNotification } from './fcm.js';

const inboxKinds = new Set(['reminder', 'payment', 'renewal', 'vehicle', 'promotion', 'update']);
/** Kinds worth an instant message. Expiry reminders and promotions are not: they have their own schedule. */
const instantKinds = new Set(['payment', 'renewal', 'vehicle', 'update']);
export const EVENT_ALERT_CHANNELS = ['sms', 'email'] as const;

export async function eventAlertChannels(): Promise<string[]> {
  const { rows } = await pool.query("SELECT value FROM settings WHERE key='event_alert_channels'");
  const value = rows[0]?.value;
  return Array.isArray(value) ? value.filter((c: unknown) => (EVENT_ALERT_CHANNELS as readonly string[]).includes(String(c))).map(String) : [];
}

async function sendInstant(accountId: string | number, title: string, body: string) {
  const channels = await eventAlertChannels();
  if (!channels.length) return;
  const { rows } = await pool.query("SELECT phone, email FROM accounts WHERE id=$1 AND role='customer'", [accountId]);
  const customer = rows[0];
  if (!customer) return;
  for (const channel of channels) {
    const destination = channel === 'sms' ? String(customer.phone || '').trim() : String(customer.email || '').trim();
    if (!destination) continue;
    const message = `JMR Transport: ${title}. ${body}`;
    try {
      const sent = await sendNotification(channel, destination, message, undefined, [], `JMR Transport: ${title}`);
      await pool.query("INSERT INTO message_logs (channel, destination, message, status, provider_response) VALUES ($1, $2, $3, 'sent', $4)",
        [channel, destination, message, String(sent.responseText || '').slice(0, 1000)]);
    } catch (error) {
      await pool.query("INSERT INTO message_logs (channel, destination, message, status, provider_response) VALUES ($1, $2, $3, 'failed', $4)",
        [channel, destination, message, (error instanceof Error ? error.message : String(error)).slice(0, 1000)]).catch(() => undefined);
    }
  }
}

/** Adds a message to the customer's in-app inbox and, if switched on, sends it by SMS/email. Never throws. */
export async function notifyCustomer(accountId: string | number, title: string, body: string, data: Record<string, string> = {}): Promise<void> {
  const kind = inboxKinds.has(data.type) ? data.type : 'update';
  try {
    await pool.query(
      `INSERT INTO customer_notifications(account_id,kind,title,body,data)
       SELECT id,$2,$3,$4,$5::jsonb FROM accounts WHERE id=$1 AND role='customer'`,
      [accountId, kind, title.slice(0, 120), body.slice(0, 500), JSON.stringify(data)]);
  } catch (error) {
    console.error('Saving notification failed:', error instanceof Error ? error.message : error);
  }
  // Sending can take a few seconds; do not hold up the request that caused it.
  void sendPushNotification(accountId, title.slice(0, 120), body.slice(0, 500), data).catch(error =>
    console.error('Push notification failed:', error instanceof Error ? error.message : error));

  if (instantKinds.has(kind)) {
    void sendInstant(accountId, title.slice(0, 120), body.slice(0, 300)).catch(error =>
      console.error('Instant alert failed:', error instanceof Error ? error.message : error));
  }
}
