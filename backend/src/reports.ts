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
}

export type ReportType = 'expiring' | 'expired' | 'all' | 'staff';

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
    if (reportType === 'expiring' || reportType === 'expired') {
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

