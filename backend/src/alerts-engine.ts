/**
 * Automated Expiry Alerts Engine
 *
 * Implements:
 * - Configurable thresholds (default: 15, 10, 5, 4, 3, 2, 1 days before expiry; the app's phone reminders use the same list)
 * - Strict deduplication (never send same vehicle + document + threshold twice)
 * - Primary owner phone with automatic alternate phone fallback
 * - Grouped Road-tax alerts for fleet owners (> 2 vehicles)
 * - Band-based WhatsApp template mapping: expired (the day after expiry) veh_docs2109, 1-3 days veh_docexp219,
 *   4-7 days veh_doc7re219, 8+ days veh_doc15ren09. Names come from Settings > Messaging > WhatsApp (BhashSMS).
 * - One message per vehicle, channel and day: documents due the same day are listed together
 * - Monthly staff performance attribution (increments whatsapp_sent / sms_sent)
 * - Dry-run preview and live dispatch
 * - Automatic log pruning (older than configurable days, default 90)
 */

import { pool } from './db.js';
import { sendNotification } from './index.js';

export interface AlertPreviewItem {
  vehicleId: string | number;
  vehicleNumber: string;
  ownerName: string;
  primaryPhone: string;
  alternatePhone?: string;
  email?: string;
  document: string;
  expiresOn: string;
  daysLeft: number;
  channel: string;
  templateName: string;
  templateParams: string[];
  isFleetGrouped?: boolean;
  /** Every document covered by this one message (for de-duplication records). */
  documents?: string[];
}

/** Days value used for the "has EXPIRED" message: sent once, the day after the expiry date. */
export const EXPIRED_NOTICE_DAY = -1;

/** 2026-12-16 -> 16-12-2026, the way dates are written in the customer messages. */
export function displayDate(iso: string): string {
  const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(iso));
  return m ? `${m[3]}-${m[2]}-${m[1]}` : String(iso);
}

export interface AlertEngineStats {
  scannedVehicles: number;
  pendingReminders: number;
  sentReminders: number;
  failedReminders: number;
  fleetGroupedAlerts: number;
  staffAttributions: number;
}

/** Counts one WhatsApp or SMS alert towards a staff member's figures for the current month (India time). */
export async function creditStaffAlert(staffId: string | number, channel: string): Promise<boolean> {
  const field = channel === 'whatsapp' ? 'whatsapp_sent' : channel === 'sms' ? 'sms_sent' : null;
  if (!field) return false;
  await pool.query(
    `INSERT INTO staff_monthly_performance (staff_id, month, year, ${field})
     VALUES ($1, EXTRACT(MONTH FROM NOW() AT TIME ZONE 'Asia/Kolkata')::smallint, EXTRACT(YEAR FROM NOW() AT TIME ZONE 'Asia/Kolkata')::smallint, 1)
     ON CONFLICT (staff_id, month, year) DO UPDATE SET ${field} = staff_monthly_performance.${field} + 1`,
    [staffId]);
  return true;
}

export const MONITORED_DOCUMENTS: [string, string][] = [
  ['Insurance', 'insurance_valid_until'],
  ['Fitness certificate', 'fitness_valid_until'],
  ['Road tax', 'tax_valid_until'],
  ['Permit', 'permit_valid_until'],
  ['National permit', 'national_permit_valid_until'],
  ['PUC certificate', 'pucc_valid_until'],
  ['LMV/MCWG licence', 'lmv_mcmg_valid_until'],
  ['TRANS validity', 'transport_valid_until'],
];

export async function getAlertSettings(): Promise<{
  thresholds: number[];
  channels: string[];
  templateMap: Record<string, string>;
  sendTime: string;
  retentionDays: number;
}> {
  const { rows } = await pool.query(
    "SELECT key, value FROM settings WHERE key IN ('alert_thresholds', 'alert_channels', 'alert_templates', 'alert_send_time', 'logs_retention_days')"
  );
  const dict = Object.fromEntries(rows.map(r => [r.key, r.value]));

  const thresholds = Array.isArray(dict.alert_thresholds)
    ? dict.alert_thresholds.map(Number).filter((n: number) => !isNaN(n))
    : [15, 10, 5, 4, 3, 2, 1];

  const channels = Array.isArray(dict.alert_channels)
    ? dict.alert_channels.filter((c: string) => ['whatsapp', 'sms', 'email'].includes(c))
    : ['whatsapp', 'sms'];

  const templateMap: Record<string, string> = {
    expired: 'veh_docs2109',
    critical: 'veh_docexp219',
    urgent: 'veh_doc7re219',
    warning: 'veh_doc15ren09',
    test: 'veh_notif2109',
    ...(dict.alert_templates || {}),
  };
  // Template names the admin saved under Settings > Messaging (WhatsApp channel) take priority.
  const wa = (await pool.query("SELECT public_config FROM notification_channels WHERE channel = 'whatsapp'")).rows[0]?.public_config || {};
  for (const band of ['expired', 'critical', 'urgent', 'warning', 'test'] as const) {
    const saved = typeof wa[`template_${band}`] === 'string' ? wa[`template_${band}`].trim() : '';
    if (saved) templateMap[band] = saved;
  }

  const sendTime = typeof dict.alert_send_time === 'string' ? dict.alert_send_time : '09:00';
  const retentionDays = Number(dict.logs_retention_days) || 90;

  return { thresholds, channels, templateMap, sendTime, retentionDays };
}

/** Urgency band for a number of days left: expired (< 0), critical (0-3), urgent (4-7) or warning (8+). */
export function alertBand(daysLeft: number): 'expired' | 'critical' | 'urgent' | 'warning' {
  if (daysLeft < 0) return 'expired';
  if (daysLeft <= 3) return 'critical';
  if (daysLeft <= 7) return 'urgent';
  return 'warning';
}

const TEMPLATE_DEFAULTS = { expired: 'veh_docs2109', critical: 'veh_docexp219', urgent: 'veh_doc7re219', warning: 'veh_doc15ren09' } as const;

export function pickTemplateForThreshold(threshold: number, map: Record<string, string>): string {
  const band = alertBand(threshold);
  return map[band] || TEMPLATE_DEFAULTS[band];
}

/**
 * Finds all vehicles and expiring documents that match the thresholds,
 * identifies fleet owners (>2 vehicles) for road tax grouping,
 * filters out already sent reminders, and prepares alert items.
 */
export async function collectPendingAlerts(): Promise<{
  individualAlerts: AlertPreviewItem[];
  fleetTaxAlerts: AlertPreviewItem[];
  thresholds: number[];
  channels: string[];
}> {
  const { thresholds, channels, templateMap } = await getAlertSettings();

  // Find enabled channels from notification_channels table
  const enabledRes = await pool.query("SELECT channel FROM notification_channels WHERE enabled = true");
  const activeChannels = channels.filter((c: string) => enabledRes.rows.some((r: any) => r.channel === c));

  // Find fleet owners (> 2 approved vehicles)
  const fleetRes = await pool.query(`
    SELECT owner_phone, COUNT(*)::int AS count
    FROM vehicles
    WHERE approval_status = 'approved' AND deleted_at IS NULL
      AND owner_phone IS NOT NULL AND owner_phone <> ''
    GROUP BY owner_phone HAVING COUNT(*) > 2
  `);
  const fleetPhones = new Set<string>(fleetRes.rows.map((r: any) => String(r.owner_phone).trim()));

  // Query vehicles with expiring documents
  // Each document with its renewal-request name, so documents the customer already paid to renew are skipped.
  const renewalKey: Record<string, string> = {
    insurance_valid_until: 'Insurance', fitness_valid_until: 'Fitness certificate', tax_valid_until: 'Road tax',
    permit_valid_until: 'Permit', national_permit_valid_until: 'National permit', pucc_valid_until: 'PUC certificate',
    lmv_mcmg_valid_until: 'LMV / MC / MG', transport_valid_until: 'Transport certificate',
  };
  const docUnion = MONITORED_DOCUMENTS.map(([name, col]) => `('${name}', v.${col}, '${renewalKey[col] || name}')`).join(',');
  const query = `
    SELECT v.id, v.vehicle_number, v.owner_name, v.owner_phone, v.alternate_phone,
           v.assigned_staff_id, a.email, a.whatsapp_opt_in,
           d.name AS document, d.expires_on, (d.expires_on - CURRENT_DATE)::int AS days_left
    FROM vehicles v
    LEFT JOIN accounts a ON a.id = v.customer_id
    CROSS JOIN LATERAL(SELECT x.name, x.expires_on FROM (VALUES ${docUnion}) x(name, expires_on, renewal_key)
      WHERE x.expires_on IS NOT NULL AND (x.expires_on - CURRENT_DATE) = ANY($1::int[])
        AND NOT EXISTS (SELECT 1 FROM renewal_requests rr
          WHERE rr.vehicle_id = v.id AND rr.document_key = x.renewal_key
            AND (rr.status IN ('assigned', 'in_progress') OR (rr.status = 'new' AND rr.transaction_id IS NOT NULL)))) d
    WHERE v.approval_status = 'approved' AND v.deleted_at IS NULL
    ORDER BY d.expires_on ASC, v.vehicle_number ASC
  `;

  const { rows } = await pool.query(query, [[...new Set([...thresholds, EXPIRED_NOTICE_DAY])]]);

  // Check deduplication: load all existing reminders for these vehicles, documents, and thresholds
  const dedupeRes = await pool.query(`
    SELECT vehicle_id, document_key, expires_on::text, threshold_days, channel
    FROM reminders
    WHERE status IN ('sent', 'queued')
  `);
  const sentReminders = new Set<string>(
    dedupeRes.rows.map((r: any) => `${r.vehicle_id}:${r.document_key}:${r.expires_on}:${r.threshold_days}:${r.channel}`)
  );

  const rawTaxFleetMap = new Map<string, Map<number, any[]>>();
  const individualAlerts: AlertPreviewItem[] = [];
  // Documents of one vehicle due on the same day go out as one message per channel ("Insurance & PUC certificate").
  const perVehicle = new Map<string, { row: any; channel: string; days: number; docs: any[] }>();

  for (const row of rows) {
    const days = row.days_left;
    const phone = row.owner_phone ? String(row.owner_phone).trim() : '';
    const isFleet = phone && fleetPhones.has(phone);

    for (const channel of activeChannels) {
      if (channel === 'whatsapp' && row.whatsapp_opt_in === false) continue;
      const dedupeKey = `${row.id}:${row.document}:${String(row.expires_on).slice(0, 10)}:${days}:${channel}`;
      if (sentReminders.has(dedupeKey)) continue;

      if (row.document === 'Road tax' && isFleet && (channel === 'whatsapp' || channel === 'sms')) {
        // Collect for fleet tax grouping
        const key = `${phone}:${channel}`;
        if (!rawTaxFleetMap.has(key)) rawTaxFleetMap.set(key, new Map());
        const byThreshold = rawTaxFleetMap.get(key)!;
        if (!byThreshold.has(days)) byThreshold.set(days, []);
        byThreshold.get(days)!.push(row);
      } else {
        const key = `${row.id}:${channel}:${days}`;
        const group = perVehicle.get(key) ?? { row, channel, days, docs: [] as any[] };
        group.docs.push(row);
        perVehicle.set(key, group);
      }
    }
  }

  for (const { row, channel, days, docs } of perVehicle.values()) {
    const names = docs.map((d: any) => String(d.document));
    const expiresOn = String(docs[0].expires_on).slice(0, 10);
    individualAlerts.push({
      vehicleId: row.id,
      vehicleNumber: row.vehicle_number,
      ownerName: row.owner_name || 'Vehicle Owner',
      primaryPhone: row.owner_phone,
      alternatePhone: row.alternate_phone,
      email: row.email,
      document: names.join(' & '),
      documents: names,
      expiresOn,
      daysLeft: days,
      channel,
      templateName: pickTemplateForThreshold(days, templateMap),
      templateParams: [row.vehicle_number, `${names.join(' & ')} (${days < 0 ? 'expired' : 'expires'} ${displayDate(expiresOn)})`],
    });
  }

  // Build grouped fleet tax alerts
  const fleetTaxAlerts: AlertPreviewItem[] = [];
  for (const [key, thresholdMap] of rawTaxFleetMap.entries()) {
    const [phone, channel] = key.split(':');
    for (const [days, items] of thresholdMap.entries()) {
      if (items.length <= 1) {
        // If only 1 tax alert for this fleet owner at this threshold, treat as individual
        for (const item of items) {
          const tpl = pickTemplateForThreshold(days, templateMap);
          individualAlerts.push({
            vehicleId: item.id,
            vehicleNumber: item.vehicle_number,
            ownerName: item.owner_name || 'Vehicle Owner',
            primaryPhone: item.owner_phone,
            alternatePhone: item.alternate_phone,
            email: item.email,
            document: item.document,
            expiresOn: String(item.expires_on).slice(0, 10),
            daysLeft: days,
            channel,
            templateName: tpl,
            documents: ['Road tax'],
            templateParams: [item.vehicle_number, `Road tax (${days < 0 ? 'expired' : 'expires'} ${displayDate(String(item.expires_on).slice(0, 10))})`],
          });
        }
      } else {
        // Group multiple tax alerts into ONE message
        const taxList = items
          .map((it: any) => `${it.vehicle_number} (${displayDate(String(it.expires_on).slice(0, 10))})`)
          .join(' & ');
        const tpl = pickTemplateForThreshold(days, templateMap);
        fleetTaxAlerts.push({
          vehicleId: items.map((it: any) => it.id).join(','),
          vehicleNumber: `${items.length} Vehicles (Fleet)`,
          ownerName: items[0].owner_name || 'Fleet Owner',
          primaryPhone: phone,
          alternatePhone: items[0].alternate_phone,
          email: items[0].email,
          document: 'Road tax (Grouped)',
          expiresOn: String(items[0].expires_on).slice(0, 10),
          daysLeft: days,
          channel,
          templateName: tpl,
          templateParams: ['your fleet', `Road tax for ${taxList}`],
          isFleetGrouped: true,
          documents: ['Road tax'],
        });
      }
    }
  }

  return { individualAlerts, fleetTaxAlerts, thresholds, channels: activeChannels };
}

/**
 * Executes alert dispatch with alternate phone fallback, deduplication tracking,
 * and monthly staff performance counting.
 */
export async function dispatchAlerts(): Promise<AlertEngineStats> {
  const { individualAlerts, fleetTaxAlerts } = await collectPendingAlerts();
  const allAlerts = [...individualAlerts, ...fleetTaxAlerts];

  let sentReminders = 0;
  let failedReminders = 0;
  let fleetGroupedAlerts = 0;
  let staffAttributions = 0;

  // Message text per channel from Settings > Messaging > Expiry message templates.
  const templateRows = (await pool.query("SELECT channel, title, body FROM message_templates WHERE enabled = true AND template_key LIKE '%expiry%'")).rows;
  const bodies = new Map<string, string>(templateRows.map((r: any) => [String(r.channel), String(r.body)]));
  const emailSubject = String(templateRows.find((r: any) => r.channel === 'email')?.title || 'Vehicle document expiry reminder');
  const render = (item: AlertPreviewItem) => {
    if (item.isFleetGrouped) return `Dear ${item.ownerName}, Road tax renewals are due for ${String(item.templateParams[1] || '').replace(/^Road tax for /, '')}. Please renew promptly.`;
    const body = bodies.get(item.channel) || 'Dear {{owner_name}}, {{document}} for {{vehicle_number}} expires on {{expires_on}}. Please renew promptly.';
    return body.replaceAll('{{owner_name}}', item.ownerName).replaceAll('{{vehicle_number}}', item.vehicleNumber)
      .replaceAll('{{document}}', item.document).replaceAll('{{expires_on}}', displayDate(item.expiresOn));
  };

  // Process alerts
  for (const item of allAlerts) {
    const isGrouped = item.isFleetGrouped;
    const destination = item.channel === 'email' ? item.email : item.primaryPhone;
    if (!destination) continue;

    const messageText = render(item);

    let deliverySuccess = false;
    let providerRef = '';
    let responseText = '';

    try {
      const res = await sendNotification(
        item.channel,
        destination,
        messageText,
        item.templateName,
        item.templateParams,
        item.channel === 'email' ? emailSubject : undefined
      );
      deliverySuccess = true;
      providerRef = res.providerReference;
      responseText = res.responseText;
    } catch (primaryError) {
      console.warn(`Primary alert dispatch failed for ${destination} (${item.channel}):`, primaryError);

      // Retry on alternate phone if channel is SMS or WhatsApp
      if ((item.channel === 'whatsapp' || item.channel === 'sms') && item.alternatePhone && item.alternatePhone !== destination) {
        try {
          const res = await sendNotification(
            item.channel,
            item.alternatePhone,
            messageText,
            item.templateName,
            item.templateParams
          );
          deliverySuccess = true;
          providerRef = res.providerReference;
          responseText = `Sent to alternate phone (${item.alternatePhone}): ${res.responseText}`;
        } catch (altError) {
          console.warn(`Alternate phone alert dispatch also failed for ${item.alternatePhone}:`, altError);
        }
      }
    }

    const vehicleIds = String(item.vehicleId).split(',').map(Number).filter(n => !isNaN(n));

    if (deliverySuccess) {
      sentReminders++;
      if (isGrouped) fleetGroupedAlerts++;

      // Record in message_logs
      const logRes = await pool.query(
        "INSERT INTO message_logs (channel, destination, message, status, provider_reference, provider_response, sent_at) VALUES ($1, $2, $3, 'sent', $4, $5, NOW()) RETURNING id",
        [item.channel, destination, messageText, providerRef, responseText]
      );
      const logId = logRes.rows[0]?.id;

      // Record in reminders table for deduplication and update vehicle last_alert_at
      for (const vId of vehicleIds) {
        for (const documentKey of item.documents?.length ? item.documents : [item.document]) {
          await pool.query(
            `INSERT INTO reminders (vehicle_id, document_key, expires_on, threshold_days, channel, status, recipient, message_log_id, sent_at)
             VALUES ($1, $2, $3::date, $4, $5, 'sent', $6, $7, NOW())
             ON CONFLICT (vehicle_id, document_key, expires_on, threshold_days, channel)
             DO UPDATE SET status = 'sent', sent_at = NOW(), message_log_id = EXCLUDED.message_log_id`,
            [vId, documentKey, item.expiresOn, item.daysLeft, item.channel, destination, logId]
          );
        }
        await pool.query("UPDATE vehicles SET last_alert_at = NOW() WHERE id = $1", [vId]);

        // Attribute performance to assigned staff member
        const staffRes = await pool.query("SELECT assigned_staff_id FROM vehicles WHERE id = $1", [vId]);
        const staffId = staffRes.rows[0]?.assigned_staff_id;
        if (staffId && await creditStaffAlert(staffId, item.channel)) staffAttributions++;
      }
    } else {
      failedReminders++;
      await pool.query(
        "INSERT INTO message_logs (channel, destination, message, status, provider_response) VALUES ($1, $2, $3, 'failed', $4)",
        [item.channel, destination, messageText, 'Delivery failed after primary and alternate attempts.']
      );
    }
  }

  return {
    scannedVehicles: allAlerts.length,
    pendingReminders: allAlerts.length,
    sentReminders,
    failedReminders,
    fleetGroupedAlerts,
    staffAttributions,
  };
}

/**
 * Prune WhatsApp, SMS, and email logs older than retention period (default 90 days).
 */
export async function pruneOldMessageLogs(): Promise<{ prunedCount: number }> {
  const { retentionDays } = await getAlertSettings();
  const { rowCount } = await pool.query(
    "DELETE FROM message_logs WHERE COALESCE(sent_at, created_at) < NOW() - make_interval(days => $1)",
    [retentionDays]
  );
  return { prunedCount: rowCount || 0 };
}

