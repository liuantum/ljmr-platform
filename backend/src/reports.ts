/**
 * Reports & Analytics Engine
 *
 * Implements:
 * - 4 report types: Expiring in 30 days, Expired, All vehicles, Staff performance
 * - Date-range and staff filters (staff role restricted to assigned vehicles)
 * - CSV and styled PDF downloads with colour-coded cells (red=expired, amber=30 days, green=valid)
 */

import PDFDocument from 'pdfkit';
import { pool } from './db.js';

export interface ReportFilter {
  staffId?: string | number;
  fromDate?: string;
  toDate?: string;
  /** Compliance report only: all | expired | expiring | valid. */
  status?: string;
  /** Compliance report only: matches vehicle number, owner name or phone. */
  search?: string;
}

export type ReportType = 'compliance' | 'expiring' | 'expired' | 'all' | 'staff';

/** Documents in the colour-coded compliance report, in column order: [header, row field]. */
export const COMPLIANCE_DOCUMENTS: [string, string][] = [
  ['PUC', 'pucc'],
  ['Insurance(IC)', 'insurance'],
  ['Fitness(FC)', 'fitness'],
  ['Permit', 'permit'],
];
export const COMPLIANCE_COLUMNS = ['Vehicle Number', 'Owner Name', 'Phone', ...COMPLIANCE_DOCUMENTS.map(d => d[0]), 'Last Alert'];

/** Cell colours shared by the PDF and Excel reports (and mirrored in the web table). */
export const COMPLIANCE_COLOURS = {
  expired: { fill: '#FF5A5A', text: '#000000', label: 'Expired' },
  expiring: { fill: '#FFEB3B', text: '#000000', label: 'Expiring within 30 days' },
  valid: { fill: '#81C784', text: '#000000', label: 'Valid' },
  missing: { fill: '#EEF2F7', text: '#64748B', label: 'Not on file (N/A)' },
} as const;
export type ComplianceBand = keyof typeof COMPLIANCE_COLOURS;

/** Band for a document from its days left: expired (< 0), expiring (0-30), valid (> 30) or missing. */
export function complianceBand(daysLeft: number | null | undefined): ComplianceBand {
  if (daysLeft == null || Number.isNaN(Number(daysLeft))) return 'missing';
  const d = Number(daysLeft);
  return d < 0 ? 'expired' : d <= 30 ? 'expiring' : 'valid';
}

/** 'YYYY-MM-DD' -> 'DD-MM-YYYY'; anything else -> 'N/A'. */
export function ddmmyyyy(value: unknown): string {
  const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(value ?? ''));
  return m ? `${m[3]}-${m[2]}-${m[1]}` : 'N/A';
}

/** "Never", "Today", "Yesterday" or "N days ago" for the last alert. */
export function lastAlertLabel(value: unknown): string {
  if (!value) return 'Never';
  const t = new Date(value as string).getTime();
  if (Number.isNaN(t)) return 'Never';
  const days = Math.floor((Date.now() - t) / 86_400_000);
  return days <= 0 ? 'Today' : days === 1 ? 'Yesterday' : `${days} days ago`;
}

/** Vehicles with their PUC, insurance, fitness and permit dates, days left and last alert, for the colour-coded report. */
async function fetchComplianceRows(filter: ReportFilter, userRole: 'admin' | 'staff', userId: string | number) {
  const params: unknown[] = [];
  let where = `v.deleted_at IS NULL AND v.approval_status = 'approved'`;
  if (userRole === 'staff') { params.push(userId); where += ` AND v.assigned_staff_id = $${params.length}`; }
  else if (filter.staffId) { params.push(filter.staffId); where += ` AND v.assigned_staff_id = $${params.length}`; }
  const search = String(filter.search || '').trim().slice(0, 80);
  if (search) {
    params.push(`%${search}%`);
    where += ` AND (v.vehicle_number ILIKE $${params.length} OR v.owner_name ILIKE $${params.length} OR v.owner_phone ILIKE $${params.length} OR REPLACE(v.vehicle_number,' ','') ILIKE REPLACE($${params.length},' ',''))`;
  }
  const { rows } = await pool.query(
    `WITH base AS (
       SELECT v.id, v.vehicle_number, v.owner_name, v.owner_phone, v.alternate_phone, sa.full_name AS assigned_staff,
              v.pucc_valid_until AS pucc, v.insurance_valid_until AS insurance, v.fitness_valid_until AS fitness,
              COALESCE(v.permit_valid_until, v.national_permit_valid_until) AS permit,
              NULLIF(GREATEST(COALESCE(v.last_alert_at, 'epoch'::timestamptz),
                              COALESCE((SELECT MAX(r.sent_at) FROM reminders r WHERE r.vehicle_id = v.id), 'epoch'::timestamptz)), 'epoch'::timestamptz) AS last_alert_at
       FROM vehicles v LEFT JOIN accounts sa ON sa.id = v.assigned_staff_id
       WHERE ${where}
     ), today AS (SELECT (NOW() AT TIME ZONE 'Asia/Kolkata')::date AS d)
     SELECT base.*,
            (pucc - today.d) AS pucc_days, (insurance - today.d) AS insurance_days,
            (fitness - today.d) AS fitness_days, (permit - today.d) AS permit_days
     FROM base, today
     ORDER BY base.vehicle_number`,
    params);
  const status = String(filter.status || 'all');
  return rows.filter((r: any) => {
    const bands = COMPLIANCE_DOCUMENTS.map(([, f]) => complianceBand(r[`${f}_days`]));
    if (status === 'expired') return bands.includes('expired');
    if (status === 'expiring') return bands.includes('expiring');
    if (status === 'valid') return bands.every(b => b === 'valid' || b === 'missing') && bands.includes('valid');
    return true;
  });
}

export function getDocumentValidityBand(dateStr: string | null | undefined): {
  color: string;
  textColor: string;
  label: string;
  tag: 'expired' | 'critical' | 'urgent' | 'warning' | 'valid' | 'unset';
} {
  if (!dateStr || dateStr === 'N/A' || dateStr === '0000-00-00') {
    return { color: '#E0E0E0', textColor: '#757575', label: 'Not set', tag: 'unset' };
  }
  const exp = new Date(dateStr);
  const now = new Date();
  now.setHours(0, 0, 0, 0);
  exp.setHours(0, 0, 0, 0);
  const diffDays = Math.round((exp.getTime() - now.getTime()) / (1000 * 60 * 60 * 24));

  if (diffDays < 0) {
    return { color: '#FFCDD2', textColor: '#B71C1C', label: 'Expired', tag: 'expired' };
  }
  if (diffDays <= 1) {
    return { color: '#FFCDD2', textColor: '#B71C1C', label: diffDays === 0 ? 'Today' : 'Tomorrow', tag: 'critical' };
  }
  if (diffDays <= 7) {
    return { color: '#FFE0B2', textColor: '#E65100', label: `${diffDays} days`, tag: 'urgent' };
  }
  if (diffDays <= 30) {
    return { color: '#FFF9C4', textColor: '#F57F17', label: `${diffDays} days`, tag: 'warning' };
  }
  return { color: '#C8E6C9', textColor: '#1B5E20', label: 'Valid', tag: 'valid' };
}

export async function fetchReportData(
  type: ReportType,
  filter: ReportFilter,
  userRole: 'admin' | 'staff',
  userId: string | number
): Promise<{ title: string; columns: string[]; rows: any[] }> {
  const params: any[] = [];
  let staffFilter = '';

  if (userRole === 'staff') {
    params.push(userId);
    staffFilter = ` AND v.assigned_staff_id = $${params.length}`;
  } else if (filter.staffId) {
    params.push(filter.staffId);
    staffFilter = ` AND v.assigned_staff_id = $${params.length}`;
  }

  let dateFilter = '';
  if (filter.fromDate && filter.toDate) {
    params.push(filter.fromDate, filter.toDate);
    dateFilter = ` AND v.created_at::date BETWEEN $${params.length - 1} AND $${params.length}`;
  }

  if (type === 'compliance') {
    const rows = await fetchComplianceRows(filter, userRole, userId);
    const titles: Record<string, string> = {
      expired: 'Vehicles with Expired Documents', expiring: 'Vehicles with Documents Expiring within 30 Days',
      valid: 'Vehicles with All Documents Valid', all: 'Vehicle Document Compliance Report',
    };
    return { title: titles[String(filter.status || 'all')] || titles.all, columns: COMPLIANCE_COLUMNS, rows };
  }

  if (type === 'expiring') {
    const query = `
      SELECT v.id, v.vehicle_number, v.owner_name, v.owner_phone,
             v.insurance_valid_until, v.fitness_valid_until, v.tax_valid_until,
             v.permit_valid_until, v.national_permit_valid_until, v.pucc_valid_until,
             v.lmv_mcmg_valid_until, v.transport_valid_until,
             v.last_alert_at, sa.full_name AS assigned_staff
      FROM vehicles v
      LEFT JOIN accounts sa ON sa.id = v.assigned_staff_id
      WHERE v.approval_status = 'approved' AND v.deleted_at IS NULL ${staffFilter} ${dateFilter}
        AND (
          (v.insurance_valid_until BETWEEN CURRENT_DATE AND CURRENT_DATE + 30) OR
          (v.fitness_valid_until BETWEEN CURRENT_DATE AND CURRENT_DATE + 30) OR
          (v.tax_valid_until BETWEEN CURRENT_DATE AND CURRENT_DATE + 30) OR
          (v.permit_valid_until BETWEEN CURRENT_DATE AND CURRENT_DATE + 30) OR
          (v.national_permit_valid_until BETWEEN CURRENT_DATE AND CURRENT_DATE + 30) OR
          (v.pucc_valid_until BETWEEN CURRENT_DATE AND CURRENT_DATE + 30) OR
          (v.lmv_mcmg_valid_until BETWEEN CURRENT_DATE AND CURRENT_DATE + 30) OR
          (v.transport_valid_until BETWEEN CURRENT_DATE AND CURRENT_DATE + 30)
        )
      ORDER BY v.vehicle_number ASC
    `;
    const { rows } = await pool.query(query, params);
    return {
      title: 'Documents Expiring in the Next 30 Days',
      columns: ['Vehicle', 'Owner', 'Phone', 'Insurance', 'Fitness', 'Tax', 'PUC', 'Permit', 'Staff', 'Last Alert'],
      rows,
    };
  }

  if (type === 'expired') {
    const query = `
      SELECT v.id, v.vehicle_number, v.owner_name, v.owner_phone,
             v.insurance_valid_until, v.fitness_valid_until, v.tax_valid_until,
             v.permit_valid_until, v.national_permit_valid_until, v.pucc_valid_until,
             v.lmv_mcmg_valid_until, v.transport_valid_until,
             v.last_alert_at, sa.full_name AS assigned_staff
      FROM vehicles v
      LEFT JOIN accounts sa ON sa.id = v.assigned_staff_id
      WHERE v.approval_status = 'approved' AND v.deleted_at IS NULL ${staffFilter} ${dateFilter}
        AND (
          v.insurance_valid_until < CURRENT_DATE OR
          v.fitness_valid_until < CURRENT_DATE OR
          v.tax_valid_until < CURRENT_DATE OR
          v.permit_valid_until < CURRENT_DATE OR
          v.national_permit_valid_until < CURRENT_DATE OR
          v.pucc_valid_until < CURRENT_DATE OR
          v.lmv_mcmg_valid_until < CURRENT_DATE OR
          v.transport_valid_until < CURRENT_DATE
        )
      ORDER BY v.vehicle_number ASC
    `;
    const { rows } = await pool.query(query, params);
    return {
      title: 'Expired Documents Report',
      columns: ['Vehicle', 'Owner', 'Phone', 'Insurance', 'Fitness', 'Tax', 'PUC', 'Permit', 'Staff', 'Last Alert'],
      rows,
    };
  }

  if (type === 'all') {
    const query = `
      SELECT v.id, v.vehicle_number, v.owner_name, v.owner_phone, v.vehicle_class, v.fuel_type,
             v.emission_norm, v.registration_date, v.approval_status, v.created_at,
             v.insurance_valid_until, v.fitness_valid_until, v.tax_valid_until, v.pucc_valid_until,
             v.last_alert_at, sa.full_name AS assigned_staff
      FROM vehicles v
      LEFT JOIN accounts sa ON sa.id = v.assigned_staff_id
      WHERE v.deleted_at IS NULL ${staffFilter} ${dateFilter}
      ORDER BY v.created_at DESC
    `;
    const { rows } = await pool.query(query, params);
    return {
      title: 'All Vehicles Report',
      columns: ['Vehicle', 'Owner', 'Phone', 'Class', 'Fuel', 'Norm', 'Registered', 'Status', 'Staff', 'Added On'],
      rows,
    };
  }

  if (type === 'staff') {
    const staffParams: any[] = [];
    let whereStaff = "WHERE s.role = 'staff'";
    if (userRole === 'staff') {
      staffParams.push(userId);
      whereStaff += ` AND s.id = $${staffParams.length}`;
    } else if (filter.staffId) {
      staffParams.push(filter.staffId);
      whereStaff += ` AND s.id = $${staffParams.length}`;
    }

    const query = `
      SELECT s.id, s.full_name, s.email, s.phone, s.status,
             COALESCE(SUM(sp.vehicles_added), 0)::int AS vehicles_added,
             COALESCE(SUM(sp.whatsapp_sent + sp.sms_sent), 0)::int AS alerts_sent,
             COALESCE(SUM(sp.vehicles_updated), 0)::int AS vehicles_updated,
             (COALESCE(SUM(sp.vehicles_added), 0) + COALESCE(SUM(sp.vehicles_updated), 0))::int AS total_activity
      FROM accounts s
      LEFT JOIN staff_monthly_performance sp ON sp.staff_id = s.id
      ${whereStaff}
      GROUP BY s.id, s.full_name, s.email, s.phone, s.status
      ORDER BY vehicles_added DESC, alerts_sent DESC
    `;
    const { rows } = await pool.query(query, staffParams);
    return {
      title: 'Staff Performance Report',
      columns: ['Staff Name', 'Email', 'Phone', 'Status', 'Vehicles Added', 'Alerts Sent', 'Updates', 'Total Activity'],
      rows,
    };
  }

  throw new Error(`Unsupported report type: ${type}`);
}

export function generateReportCsv(reportType: ReportType, data: { title: string; columns: string[]; rows: any[] }): string {
  const escapeCsv = (val: any) => {
    if (val == null) return '""';
    const s = String(val).replace(/"/g, '""');
    return `"${s}"`;
  };

  const lines: string[] = [];
  lines.push(escapeCsv(data.title));
  lines.push(`"Generated on: ${new Date().toISOString()}"`);
  lines.push('');
  lines.push(data.columns.map(escapeCsv).join(','));

  for (const r of data.rows) {
    let rowVals: any[] = [];
    if (reportType === 'compliance') {
      rowVals = [
        r.vehicle_number, r.owner_name, r.owner_phone || '',
        ...COMPLIANCE_DOCUMENTS.map(([, f]) => r[f] ? `${ddmmyyyy(r[f])} (${COMPLIANCE_COLOURS[complianceBand(r[`${f}_days`])].label})` : 'N/A'),
        lastAlertLabel(r.last_alert_at),
      ];
    } else if (reportType === 'expiring' || reportType === 'expired') {
      rowVals = [
        r.vehicle_number,
        r.owner_name,
        r.owner_phone || '',
        r.insurance_valid_until || 'N/A',
        r.fitness_valid_until || 'N/A',
        r.tax_valid_until || 'N/A',
        r.pucc_valid_until || 'N/A',
        r.permit_valid_until || 'N/A',
        r.assigned_staff || 'Unassigned',
        r.last_alert_at ? new Date(r.last_alert_at).toLocaleDateString() : 'Never',
      ];
    } else if (reportType === 'all') {
      rowVals = [
        r.vehicle_number,
        r.owner_name,
        r.owner_phone || '',
        r.vehicle_class || '',
        r.fuel_type || '',
        r.emission_norm || '',
        r.registration_date || '',
        r.approval_status || '',
        r.assigned_staff || 'Unassigned',
        r.created_at ? new Date(r.created_at).toLocaleDateString() : '',
      ];
    } else if (reportType === 'staff') {
      rowVals = [
        r.full_name,
        r.email,
        r.phone || '',
        r.status,
        r.vehicles_added,
        r.alerts_sent,
        r.vehicles_updated,
        r.total_activity,
      ];
    }
    lines.push(rowVals.map(escapeCsv).join(','));
  }

  return lines.join('\n');
}

export async function generateReportPdf(
  reportType: ReportType,
  data: { title: string; columns: string[]; rows: any[] }
): Promise<Buffer> {
  if (reportType === 'compliance') return generateCompliancePdf(data);
  return new Promise((resolve, reject) => {
    const doc = new PDFDocument({ margin: 36, size: 'A4', layout: 'landscape' });
    const chunks: Buffer[] = [];

    doc.on('data', chunk => chunks.push(chunk));
    doc.on('end', () => resolve(Buffer.concat(chunks)));
    doc.on('error', reject);

    // Header branding
    doc.rect(0, 0, doc.page.width, 45).fill('#B71C1C'); // JMR Red
    doc.fillColor('#FFFFFF').fontSize(16).font('Helvetica-Bold').text('LALITHA JMR TRANSPORT SERVICES', 36, 14);
    doc.fontSize(10).font('Helvetica').text('Vehicle Document Compliance & Renewal Support', doc.page.width - 280, 18, { align: 'right' });

    doc.moveDown(2);
    doc.fillColor('#212121').fontSize(14).font('Helvetica-Bold').text(data.title, 36, 60);
    doc.fontSize(9).font('Helvetica').fillColor('#616161').text(`Generated on: ${new Date().toLocaleString('en-IN')}`, 36, 78);

    // Table settings
    const startY = 96;
    let currentY = startY;
    const colWidths: Record<string, number> = {
      expiring: 78,
      expired: 78,
      all: 78,
      staff: 96,
    };
    const colW = colWidths[reportType] || 78;

    // Draw Header
    doc.rect(36, currentY, doc.page.width - 72, 20).fill('#F5F5F5');
    doc.fillColor('#333333').fontSize(8).font('Helvetica-Bold');
    data.columns.forEach((col, idx) => {
      doc.text(col, 40 + idx * colW, currentY + 6, { width: colW - 8, lineBreak: false });
    });
    currentY += 22;

    // Draw Rows with colour coding
    doc.font('Helvetica').fontSize(8);
    for (const r of data.rows) {
      if (currentY > doc.page.height - 50) {
        doc.addPage({ margin: 36, size: 'A4', layout: 'landscape' });
        currentY = 36;
      }

      let cells: { text: string; tag?: string }[] = [];
      if (reportType === 'expiring' || reportType === 'expired') {
        cells = [
          { text: r.vehicle_number },
          { text: String(r.owner_name || '').slice(0, 16) },
          { text: r.owner_phone ? String(r.owner_phone).slice(-10) : '' },
          { text: r.insurance_valid_until || 'N/A', tag: getDocumentValidityBand(r.insurance_valid_until).tag },
          { text: r.fitness_valid_until || 'N/A', tag: getDocumentValidityBand(r.fitness_valid_until).tag },
          { text: r.tax_valid_until || 'N/A', tag: getDocumentValidityBand(r.tax_valid_until).tag },
          { text: r.pucc_valid_until || 'N/A', tag: getDocumentValidityBand(r.pucc_valid_until).tag },
          { text: r.permit_valid_until || 'N/A', tag: getDocumentValidityBand(r.permit_valid_until).tag },
          { text: String(r.assigned_staff || 'None').slice(0, 12) },
          { text: r.last_alert_at ? new Date(r.last_alert_at).toLocaleDateString() : 'Never' },
        ];
      } else if (reportType === 'all') {
        cells = [
          { text: r.vehicle_number },
          { text: String(r.owner_name || '').slice(0, 16) },
          { text: r.owner_phone ? String(r.owner_phone).slice(-10) : '' },
          { text: String(r.vehicle_class || '').slice(0, 14) },
          { text: String(r.fuel_type || '').slice(0, 10) },
          { text: String(r.emission_norm || 'N/A').slice(0, 10) },
          { text: r.registration_date || 'N/A' },
          { text: r.approval_status || '' },
          { text: String(r.assigned_staff || 'None').slice(0, 12) },
          { text: r.created_at ? new Date(r.created_at).toLocaleDateString() : '' },
        ];
      } else if (reportType === 'staff') {
        cells = [
          { text: r.full_name },
          { text: r.email },
          { text: r.phone || '' },
          { text: r.status },
          { text: String(r.vehicles_added) },
          { text: String(r.alerts_sent) },
          { text: String(r.vehicles_updated) },
          { text: String(r.total_activity) },
        ];
      }

      cells.forEach((cell, idx) => {
        const x = 40 + idx * colW;
        if (cell.tag) {
          // Colour coded document cell background
          let bg = '#FFFFFF';
          let fg = '#212121';
          if (cell.tag === 'expired' || cell.tag === 'critical') {
            bg = '#FFCDD2';
            fg = '#B71C1C';
          } else if (cell.tag === 'urgent') {
            bg = '#FFE0B2';
            fg = '#E65100';
          } else if (cell.tag === 'warning') {
            bg = '#FFF9C4';
            fg = '#F57F17';
          } else if (cell.tag === 'valid') {
            bg = '#C8E6C9';
            fg = '#1B5E20';
          }
          doc.rect(x - 2, currentY - 2, colW - 4, 14).fill(bg);
          doc.fillColor(fg).text(cell.text, x, currentY, { width: colW - 8, lineBreak: false });
        } else {
          doc.fillColor('#212121').text(cell.text, x, currentY, { width: colW - 8, lineBreak: false });
        }
      });

      currentY += 16;
    }

    // Unofficial notice footer
    doc.fillColor('#9E9E9E').fontSize(7).text(
      'Unofficial JMR compliance report. For internal and customer renewal guidance only. Always refer to official Parivahan records.',
      36,
      doc.page.height - 25,
      { align: 'center', width: doc.page.width - 72 }
    );

    doc.end();
  });
}


/** Summary counts for the compliance report header. */
function complianceSummary(rows: any[]) {
  let expired = 0, expiring = 0, valid = 0;
  for (const r of rows) {
    const bands = COMPLIANCE_DOCUMENTS.map(([, f]) => complianceBand(r[`${f}_days`]));
    if (bands.includes('expired')) expired++;
    else if (bands.includes('expiring')) expiring++;
    else if (bands.includes('valid')) valid++;
  }
  return { total: rows.length, expired, expiring, valid };
}

/**
 * The colour-coded compliance table as a PDF: one row per vehicle, each document cell filled
 * red (expired), yellow (within 30 days), green (valid) or grey (N/A), like the on-screen report.
 */
function generateCompliancePdf(data: { title: string; columns: string[]; rows: any[] }): Promise<Buffer> {
  return new Promise((resolve, reject) => {
    const doc = new PDFDocument({ margin: 30, size: 'A4', layout: 'landscape', bufferPages: true });
    const chunks: Buffer[] = [];
    doc.on('data', chunk => chunks.push(chunk));
    doc.on('end', () => resolve(Buffer.concat(chunks)));
    doc.on('error', reject);

    const left = 30, width = doc.page.width - 60;
    // Column widths as fractions of the table width: vehicle, owner, phone, 4 documents, last alert.
    const fractions = [0.12, 0.22, 0.11, 0.1, 0.1, 0.1, 0.1, 0.15];
    const widths = fractions.map(f => f * width);
    const xs = widths.map((_, i) => left + widths.slice(0, i).reduce((a, b) => a + b, 0));
    const rowH = 20, headH = 24;
    const summary = complianceSummary(data.rows);

    const drawHeader = (first: boolean) => {
      doc.rect(0, 0, doc.page.width, 40).fill('#B71C1C');
      doc.fillColor('#FFFFFF').font('Helvetica-Bold').fontSize(14).text('LALITHA JMR TRANSPORT SERVICES', left, 13, { lineBreak: false });
      doc.font('Helvetica').fontSize(9).text(`Generated ${new Date().toLocaleString('en-IN', { timeZone: 'Asia/Kolkata' })}`, left, 16, { width, align: 'right' });
      let y = 50;
      if (first) {
        doc.fillColor('#111827').font('Helvetica-Bold').fontSize(13).text(data.title, left, y);
        y += 20;
        doc.font('Helvetica').fontSize(9).fillColor('#374151')
          .text(`${summary.total} vehicles  ·  ${summary.expired} with expired documents  ·  ${summary.expiring} expiring within 30 days  ·  ${summary.valid} all valid`, left, y);
        y += 16;
        // Legend
        let lx = left;
        for (const band of ['expired', 'expiring', 'valid', 'missing'] as ComplianceBand[]) {
          const c = COMPLIANCE_COLOURS[band];
          doc.rect(lx, y, 12, 10).fill(c.fill);
          doc.fillColor('#374151').fontSize(8).text(c.label, lx + 16, y + 1, { lineBreak: false });
          lx += 30 + doc.widthOfString(c.label);
        }
        y += 18;
      }
      // Column headings
      doc.rect(left, y, width, headH).fill('#F3F4F6');
      doc.fillColor('#111827').font('Helvetica-Bold').fontSize(8.5);
      data.columns.forEach((col, i) => {
        const centred = i >= 3;
        doc.text(col, xs[i] + 4, y + 8, { width: widths[i] - 8, align: centred ? 'center' : 'left', lineBreak: false });
      });
      return y + headH;
    };

    let y = drawHeader(true);
    const fit = (text: string, w: number) => {
      let t = text;
      while (t.length > 1 && doc.widthOfString(t) > w) t = t.slice(0, -1);
      return t.length < text.length ? `${t.slice(0, -1)}…` : t;
    };

    data.rows.forEach((r, idx) => {
      if (y + rowH > doc.page.height - 34) {
        doc.addPage({ margin: 30, size: 'A4', layout: 'landscape' });
        y = drawHeader(false);
      }
      if (idx % 2 === 1) doc.rect(left, y, width, rowH).fill('#FAFAFA');
      doc.font('Helvetica-Bold').fontSize(8.5).fillColor('#1D4ED8').text(fit(String(r.vehicle_number || ''), widths[0] - 8), xs[0] + 4, y + 6, { lineBreak: false });
      doc.font('Helvetica').fillColor('#111827');
      doc.text(fit(String(r.owner_name || ''), widths[1] - 8), xs[1] + 4, y + 6, { lineBreak: false });
      doc.text(String(r.owner_phone || '').slice(-10), xs[2] + 4, y + 6, { lineBreak: false });
      COMPLIANCE_DOCUMENTS.forEach(([, f], k) => {
        const i = 3 + k;
        const band = complianceBand(r[`${f}_days`]);
        const c = COMPLIANCE_COLOURS[band];
        doc.rect(xs[i], y, widths[i], rowH).fill(c.fill);
        doc.font(band === 'missing' ? 'Helvetica' : 'Helvetica-Bold').fillColor(c.text)
          .text(r[f] ? ddmmyyyy(r[f]) : 'N/A', xs[i], y + 6, { width: widths[i], align: 'center', lineBreak: false });
      });
      const alert = lastAlertLabel(r.last_alert_at);
      doc.font('Helvetica').fillColor(alert === 'Never' ? '#9CA3AF' : '#DC2626')
        .text(alert, xs[7] + 4, y + 6, { width: widths[7] - 8, align: 'center', lineBreak: false });
      // Row border
      doc.moveTo(left, y + rowH).lineTo(left + width, y + rowH).lineWidth(0.5).strokeColor('#E5E7EB').stroke();
      y += rowH;
    });
    if (!data.rows.length) doc.font('Helvetica').fontSize(10).fillColor('#6B7280').text('No vehicles match this report.', left, y + 12);

    // Footer with page numbers on every page.
    const range = doc.bufferedPageRange();
    for (let i = range.start; i < range.start + range.count; i++) {
      doc.switchToPage(i);
      // Write inside the margins temporarily: text below the bottom margin would start a new page.
      const bottom = doc.page.margins.bottom;
      doc.page.margins.bottom = 0;
      const footer = `JMR compliance report · for internal and renewal guidance only; confirm with official Parivahan records · Page ${i + 1} of ${range.count}`;
      doc.font('Helvetica').fontSize(7).fillColor('#9CA3AF');
      doc.text(footer, left + (width - doc.widthOfString(footer)) / 2, doc.page.height - 22, { lineBreak: false });
      doc.page.margins.bottom = bottom;
    }
    doc.end();
  });
}

/** The colour-coded compliance table as an Excel workbook with filled cells, frozen header and filters. */
export async function generateComplianceXlsx(data: { title: string; columns: string[]; rows: any[] }): Promise<Buffer> {
  const ExcelJS = (await import('exceljs')).default;
  const wb = new ExcelJS.Workbook();
  wb.creator = 'Lalitha JMR Transport Services';
  const ws = wb.addWorksheet('Compliance', { views: [{ state: 'frozen', ySplit: 4 }] });
  const argb = (hex: string) => `FF${hex.replace('#', '').toUpperCase()}`;
  const summary = complianceSummary(data.rows);

  ws.mergeCells(1, 1, 1, data.columns.length);
  ws.getCell(1, 1).value = `Lalitha JMR Transport Services — ${data.title}`;
  ws.getCell(1, 1).font = { bold: true, size: 14, color: { argb: 'FFFFFFFF' } };
  ws.getCell(1, 1).fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FFB71C1C' } };
  ws.getRow(1).height = 24;
  ws.mergeCells(2, 1, 2, data.columns.length);
  ws.getCell(2, 1).value = `Generated ${new Date().toLocaleString('en-IN', { timeZone: 'Asia/Kolkata' })} · ${summary.total} vehicles · ${summary.expired} expired · ${summary.expiring} expiring within 30 days · ${summary.valid} all valid · Red = expired, Yellow = within 30 days, Green = valid, Grey = N/A`;
  ws.getCell(2, 1).font = { size: 9, color: { argb: 'FF374151' } };

  const header = ws.getRow(4);
  data.columns.forEach((c, i) => {
    const cell = header.getCell(i + 1);
    cell.value = c;
    cell.font = { bold: true };
    cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FFF3F4F6' } };
    cell.alignment = { vertical: 'middle', horizontal: i >= 3 ? 'center' : 'left', wrapText: true };
  });
  header.height = 22;
  const border = { style: 'thin' as const, color: { argb: 'FFE5E7EB' } };

  data.rows.forEach((r, idx) => {
    const row = ws.getRow(5 + idx);
    row.getCell(1).value = r.vehicle_number;
    row.getCell(1).font = { bold: true, color: { argb: 'FF1D4ED8' } };
    row.getCell(2).value = r.owner_name || '';
    row.getCell(3).value = String(r.owner_phone || '');
    COMPLIANCE_DOCUMENTS.forEach(([, f], k) => {
      const band = complianceBand(r[`${f}_days`]);
      const c = COMPLIANCE_COLOURS[band];
      const cell = row.getCell(4 + k);
      cell.value = r[f] ? ddmmyyyy(r[f]) : 'N/A';
      cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: argb(c.fill) } };
      cell.font = { bold: band !== 'missing', color: { argb: argb(c.text) } };
      cell.alignment = { horizontal: 'center', vertical: 'middle' };
    });
    const alert = lastAlertLabel(r.last_alert_at);
    row.getCell(8).value = alert;
    row.getCell(8).font = { color: { argb: alert === 'Never' ? 'FF9CA3AF' : 'FFDC2626' } };
    row.getCell(8).alignment = { horizontal: 'center' };
    for (let i = 1; i <= data.columns.length; i++) row.getCell(i).border = { top: border, bottom: border, left: border, right: border };
    row.height = 20;
  });
  [16, 30, 14, 14, 15, 14, 14, 14].forEach((w, i) => { ws.getColumn(i + 1).width = w; });
  ws.autoFilter = { from: { row: 4, column: 1 }, to: { row: 4 + Math.max(data.rows.length, 1), column: data.columns.length } };
  return Buffer.from(await wb.xlsx.writeBuffer());
}
