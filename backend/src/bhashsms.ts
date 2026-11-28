/**
 * BhashSMS WhatsApp helpers. Everything account-specific (user, password, sender IDs, template names)
 * is entered by the admin under Settings > Messaging > WhatsApp (BhashSMS); nothing is kept in code.
 */

export const BHASHSMS_ENDPOINT = 'https://bhashsms.com/api/sendmsg.php';

/** Approved WhatsApp template names and the default sender ID. */
export const BHASHSMS_DEFAULTS = {
  sender_id: 'BUZWAP',
  template_expired: 'veh_docs2109',
  template_critical: 'veh_docexp219',
  template_urgent: 'veh_doc7re219',
  template_warning: 'veh_doc15ren09',
  template_test: 'veh_notif2109',
  template_otp: '',
} as const;

export const BHASHSMS_TEMPLATE_KEYS = ['template_expired', 'template_critical', 'template_urgent', 'template_warning', 'template_test', 'template_otp'] as const;

/** BhashSMS wants the 10-digit Indian number: no +91, 91 or leading 0. */
export function bhashsmsPhone(value: string): string {
  const digits = String(value || '').replace(/\D/g, '');
  if (digits.length === 12 && digits.startsWith('91')) return digits.slice(2);
  if (digits.length === 11 && digits.startsWith('0')) return digits.slice(1);
  return digits;
}

/** Template values are sent comma separated, so a comma inside a value would split it. "Insurance, PUC" -> "Insurance & PUC". */
export function bhashsmsParam(value: unknown): string {
  return String(value ?? '').replace(/\s*[,\r\n]+\s*/g, ' & ').replace(/\s+/g, ' ').trim();
}

/** BhashSMS answers HTTP 200 even when it refuses a message; the reply text says why. */
export function bhashsmsRejected(reply: string): boolean {
  const text = String(reply || '').trim();
  return !text || /invalid|error|fail|insufficient|no\s+sufficient|credit|wrong|denied|blocked|expired|deactivated|not\s+(approved|allowed|exist|valid|registered|active)|<br>/i.test(text);
}

/** Request URL with the account, recipient and WhatsApp priority filled in. */
export function bhashsmsUrl(config: Record<string, any>, password: string, destination: string): URL {
  // Always the official address. BHASHSMS_ENDPOINT in the server's .env overrides it (tests, or http:// if https ever fails).
  const url = new URL(process.env.BHASHSMS_ENDPOINT || BHASHSMS_ENDPOINT);
  url.searchParams.set('user', String(config.username || ''));
  url.searchParams.set('pass', String(password || ''));
  url.searchParams.set('phone', bhashsmsPhone(destination));
  url.searchParams.set('priority', 'wa');
  return url;
}

export const TEMPLATE_NAME = /^[A-Za-z0-9_.-]{1,100}$/;
