// JMR-branded vehicle summary PDF.
// This is JMR's own customer document: it deliberately does not imitate a government
// registration certificate or licence, and it always carries an "unofficial summary" notice.
import PDFDocument from 'pdfkit';
import QRCode from 'qrcode';
import { readFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import { pool } from './db.js';

export type SummaryBranding = {
  business_name: string;
  tagline: string;
  contact_line: string;
  accent_color: string;
  site_url: string;
};
export type SummaryLogo = { mime: 'image/png' | 'image/jpeg'; data: Buffer };

export const defaultBranding: SummaryBranding = {
  business_name: 'JMR Transport Services',
  tagline: 'Vehicle compliance and renewal support',
  contact_line: '',
  accent_color: '#2A4B8D',
  site_url: '',
};
const NOTICE = 'Unofficial information summary. This is not a government-issued registration certificate, licence or permit, and it is not valid as proof of registration, ownership or identity. Always rely on the original documents or the official DigiLocker / mParivahan copies.';
const bundledLogo = fileURLToPath(new URL('../assets/jmr-logo.png', import.meta.url));

export function sanitizeBranding(input: any): SummaryBranding {
  const text = (value: unknown, max: number) => String(value ?? '').replace(/[\r\n\t]+/g, ' ').trim().slice(0, max);
  const color = text(input?.accent_color, 7);
  let site = text(input?.site_url, 200).replace(/\/+$/, '');
  if (site) { try { const url = new URL(site); if (!['https:', 'http:'].includes(url.protocol)) site = ''; } catch { site = ''; } }
  return {
    business_name: text(input?.business_name, 80) || defaultBranding.business_name,
    tagline: text(input?.tagline, 120),
    contact_line: text(input?.contact_line, 160),
    accent_color: /^#[0-9a-fA-F]{6}$/.test(color) ? color.toUpperCase() : defaultBranding.accent_color,
    site_url: site,
  };
}
export function detectLogoMime(data: Buffer): SummaryLogo['mime'] | null {
  if (data.subarray(0, 8).toString('hex') === '89504e470d0a1a0a') return 'image/png';
  if (data.subarray(0, 3).toString('hex') === 'ffd8ff') return 'image/jpeg';
  return null;
}
export async function loadBranding(): Promise<{ branding: SummaryBranding; logo: SummaryLogo | null; customLogo: boolean }> {
  const { rows } = await pool.query("SELECT key,value FROM settings WHERE key IN ('summary_branding','summary_logo')");
  const values = Object.fromEntries(rows.map(row => [row.key, row.value]));
  const branding = sanitizeBranding({ ...defaultBranding, ...(values.summary_branding || {}) });
  let logo: SummaryLogo | null = null, customLogo = false;
  if (values.summary_logo?.data) {
    const data = Buffer.from(String(values.summary_logo.data), 'base64'), mime = detectLogoMime(data);
    if (mime) { logo = { mime, data }; customLogo = true; }
  }
  if (!logo) { try { const data = await readFile(bundledLogo), mime = detectLogoMime(data); if (mime) logo = { mime, data }; } catch { /* no bundled logo */ } }
  return { branding, logo, customLogo };
}

const latin = (value: unknown) => String(value ?? '').normalize('NFKC').replace(/[‘’]/g, "'").replace(/[“”]/g, '"').replace(/[–—]/g, '-').replace(/[^\x20-\x7E\xA0-\xFF]/g, ' ').replace(/\s+/g, ' ').trim();
const shown = (value: unknown) => { const text = latin(value); return text || '-'; };
const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
function toDate(value: unknown): Date | null {
  if (!value) return null;
  const date = value instanceof Date ? value : new Date(String(value));
  return Number.isNaN(date.getTime()) ? null : date;
}
const formatDate = (value: unknown) => { const d = toDate(value); return d ? `${String(d.getDate()).padStart(2, '0')} ${months[d.getMonth()]} ${d.getFullYear()}` : '-'; };
function validity(value: unknown, now: Date): { label: string; color: string; fill: string } {
  const date = toDate(value);
  if (!date) return { label: 'Not on file', color: '#6B7280', fill: '#F3F4F6' };
  const days = Math.floor((date.getTime() - new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime()) / 86_400_000);
  if (days < 0) return { label: 'Expired', color: '#B42318', fill: '#FEE4E2' };
  if (days <= 30) return { label: `Due in ${days} day${days === 1 ? '' : 's'}`, color: '#B54708', fill: '#FEF0C7' };
  return { label: 'Valid', color: '#067647', fill: '#D1FADF' };
}

export async function buildVehicleSummaryPdf(vehicle: any, branding: SummaryBranding, logo: SummaryLogo | null, fallbackSiteUrl = ''): Promise<Buffer> {
  const now = new Date(), accent = branding.accent_color, ink = '#1F2937', muted = '#6B7280', line = '#E5E7EB';
  const number = latin(vehicle.vehicle_number).toUpperCase();
  const site = (branding.site_url || fallbackSiteUrl).replace(/\/+$/, '');
  const qrText = site
    ? `${site}/vehicle-status?vehicle=${encodeURIComponent(number)}`
    : [`${latin(branding.business_name)} - vehicle summary (unofficial)`, `Vehicle: ${number}`, `Class: ${shown(vehicle.vehicle_class)}`, `Insurance until: ${formatDate(vehicle.insurance_valid_until)}`, `Fitness until: ${formatDate(vehicle.fitness_valid_until)}`, `PUC until: ${formatDate(vehicle.pucc_valid_until)}`].join('\n');
  const qr = QRCode.create(qrText, { errorCorrectionLevel: 'M' });

  const doc = new PDFDocument({ size: 'A4', margin: 0, info: { Title: `${number} vehicle summary`, Author: latin(branding.business_name), Subject: 'Unofficial vehicle information summary' } });
  const chunks: Buffer[] = [];
  doc.on('data', chunk => chunks.push(chunk as Buffer));
  const done = new Promise<Buffer>((resolve, reject) => { doc.on('end', () => resolve(Buffer.concat(chunks))); doc.on('error', reject); });
  const W = 595.28, M = 40, CW = W - M * 2;

  // Header band
  doc.rect(0, 0, W, 8).fill(accent);
  let textX = M;
  if (logo) {
    try { doc.image(logo.data, M, 26, { fit: [150, 52], valign: 'center' }); textX = M + 164; } catch { textX = M; }
  }
  doc.fillColor(ink).font('Helvetica-Bold').fontSize(15).text(latin(branding.business_name), textX, 32, { width: W - M - textX - 130, lineBreak: false, ellipsis: true });
  if (branding.tagline) doc.fillColor(muted).font('Helvetica').fontSize(9).text(latin(branding.tagline), textX, 52, { width: W - M - textX - 130, lineBreak: false, ellipsis: true });
  doc.fillColor(accent).font('Helvetica-Bold').fontSize(9).text('VEHICLE SUMMARY', W - M - 120, 34, { width: 120, align: 'right', characterSpacing: 1 });
  doc.fillColor(muted).font('Helvetica').fontSize(8).text(`Generated ${formatDate(now)}`, W - M - 120, 48, { width: 120, align: 'right' });
  doc.moveTo(M, 92).lineTo(W - M, 92).lineWidth(1).strokeColor(line).stroke();

  // Unofficial notice strip
  doc.roundedRect(M, 104, CW, 22, 4).fill('#FFF7E6');
  doc.fillColor('#8A5A00').font('Helvetica-Bold').fontSize(8.5).text('UNOFFICIAL SUMMARY - NOT A GOVERNMENT-ISSUED DOCUMENT', M, 111, { width: CW, align: 'center', characterSpacing: 0.6 });

  // Hero: registration + QR
  const heroY = 140, qrSize = 104, qrX = W - M - qrSize;
  doc.fillColor(muted).font('Helvetica').fontSize(9).text('REGISTRATION NUMBER', M, heroY, { characterSpacing: 0.8 });
  doc.fillColor(ink).font('Helvetica-Bold').fontSize(30).text(number || '-', M, heroY + 14, { width: qrX - M - 20, lineBreak: false, ellipsis: true });
  doc.fillColor(ink).font('Helvetica').fontSize(11).text([latin(vehicle.maker_desc), latin(vehicle.maker_model)].filter(Boolean).join('  ') || shown(vehicle.vehicle_class), M, heroY + 52, { width: qrX - M - 20, lineBreak: false, ellipsis: true });
  const status = latin(vehicle.vehicle_status);
  if (status) {
    doc.font('Helvetica-Bold').fontSize(8.5);
    const label = `RC STATUS: ${status.toUpperCase()}`.slice(0, 48), chipW = doc.widthOfString(label) + 18;
    doc.roundedRect(M, heroY + 74, chipW, 18, 9).fill('#EEF2FF');
    doc.fillColor(accent).text(label, M + 9, heroY + 79.5, { lineBreak: false });
  }
  const cells = qr.modules.size, quiet = 3, cell = qrSize / (cells + quiet * 2);
  doc.rect(qrX, heroY - 4, qrSize, qrSize).fill('#FFFFFF');
  doc.fillColor('#111111');
  for (let row = 0; row < cells; row++) for (let col = 0; col < cells; col++) if (qr.modules.get(row, col)) doc.rect(qrX + (col + quiet) * cell, heroY - 4 + (row + quiet) * cell, cell + 0.15, cell + 0.15).fill();
  doc.fillColor(muted).font('Helvetica').fontSize(7.5).text(site ? `Scan to check current status on ${latin(branding.business_name)}` : 'Scan for a text copy of this summary', qrX - 20, heroY + qrSize, { width: qrSize + 20, align: 'right' });

  // Details grid
  let y = heroY + 136;
  const section = (title: string) => { doc.fillColor(accent).font('Helvetica-Bold').fontSize(10).text(title.toUpperCase(), M, y, { characterSpacing: 0.8 }); y += 16; doc.moveTo(M, y).lineTo(W - M, y).lineWidth(0.8).strokeColor(line).stroke(); y += 10; };
  const grid = (items: [string, unknown][], columns = 3) => {
    const colW = CW / columns;
    for (let i = 0; i < items.length; i += columns) {
      let rowH = 0;
      items.slice(i, i + columns).forEach(([label, value], index) => {
        const x = M + index * colW;
        doc.fillColor(muted).font('Helvetica').fontSize(7.5).text(label.toUpperCase(), x, y, { width: colW - 12, characterSpacing: 0.4 });
        doc.fillColor(ink).font('Helvetica-Bold').fontSize(10);
        const body = shown(value).slice(0, 140), h = doc.heightOfString(body, { width: colW - 12 });
        doc.text(body, x, y + 11, { width: colW - 12 });
        rowH = Math.max(rowH, h + 11);
      });
      y += rowH + 12;
    }
  };
  section('Vehicle');
  grid([
    ['Vehicle class', vehicle.vehicle_class], ['Manufacturer', vehicle.maker_desc], ['Model', vehicle.maker_model],
    ['Fuel', vehicle.fuel_type], ['Body type', vehicle.body_type_desc], ['Vehicle type', vehicle.vehicle_type],
    ['Manufactured (month/year)', vehicle.manufacturer_month_year], ['Seating capacity', vehicle.seat_capacity], ['Unladen weight (kg)', vehicle.unladen_weight ? Number(vehicle.unladen_weight) : ''],
    ['Cylinders', vehicle.cylinder_count], ['Wheelbase (mm)', vehicle.wheelbase ? Number(vehicle.wheelbase) : ''], ['Registration date', vehicle.registration_date ? formatDate(vehicle.registration_date) : ''],
  ]);
  y += 4; section('Ownership and cover');
  grid([
    ['Registered owner', vehicle.owner_name], ['Registering authority', vehicle.registering_authority], ['Financer', vehicle.financer],
    ['Insurance company', vehicle.insurance_company], ['Insurance policy number', vehicle.insurance_policy_no], ['Hypothecated', vehicle.hypothecated],
  ]);
  if (latin(vehicle.present_address)) grid([['Address on record', vehicle.present_address]], 1);

  // Validity table
  y += 4; section('Document validity');
  const taxText = latin(vehicle.tax_valid_until_text);
  const docs: [string, unknown, string?][] = [
    ['Insurance', vehicle.insurance_valid_until], ['Fitness', vehicle.fitness_valid_until], ['Pollution (PUC)', vehicle.pucc_valid_until],
    ['Road tax', vehicle.tax_valid_until, taxText && !toDate(vehicle.tax_valid_until) ? taxText : undefined], ['Permit', vehicle.permit_valid_until], ['National permit', vehicle.national_permit_valid_until],
  ];
  const half = CW / 2 - 8;
  docs.forEach(([label, value, override], index) => {
    const x = M + (index % 2) * (half + 16), rowY = y + Math.floor(index / 2) * 30, state = override ? { label: override.slice(0, 18), color: '#067647', fill: '#D1FADF' } : validity(value, now);
    doc.roundedRect(x, rowY, half, 24, 5).lineWidth(0.8).strokeColor(line).stroke();
    doc.fillColor(ink).font('Helvetica').fontSize(9.5).text(label, x + 10, rowY + 7.5, { lineBreak: false });
    doc.font('Helvetica-Bold').fontSize(8);
    const chipW = doc.widthOfString(state.label) + 14;
    doc.roundedRect(x + half - chipW - 8, rowY + 5, chipW, 14, 7).fill(state.fill);
    doc.fillColor(state.color).text(state.label, x + half - chipW - 1, rowY + 8.6, { lineBreak: false });
    if (!override && toDate(value)) doc.fillColor(ink).font('Helvetica-Bold').fontSize(9.5).text(formatDate(value), x + 100, rowY + 7.5, { lineBreak: false });
  });

  // Footer
  const footY = 760;
  doc.moveTo(M, footY).lineTo(W - M, footY).lineWidth(0.8).strokeColor(line).stroke();
  doc.fillColor(muted).font('Helvetica').fontSize(7.5).text(NOTICE, M, footY + 8, { width: CW, lineGap: 1.5 });
  const footer = [latin(branding.business_name), latin(branding.contact_line), site.replace(/^https?:\/\//, '')].filter(Boolean).join('   |   ');
  doc.fillColor(ink).font('Helvetica-Bold').fontSize(8).text(footer, M, footY + 42, { width: CW, lineBreak: false, ellipsis: true });
  doc.rect(0, 841.89 - 6, W, 6).fill(accent);
  doc.end();
  return done;
}

// Wallet-size JMR cards (85.6 x 54 mm, two pages: front and back). Same rules as the summary:
// JMR's own layout, an "unofficial" notice on both sides, no photo, signature or government marks.
export type CardKind = 'vehicle' | 'licence';
export async function buildCardPdf(kind: CardKind, vehicle: any, branding: SummaryBranding, logo: SummaryLogo | null, fallbackSiteUrl = ''): Promise<Buffer> {
  const now = new Date(), accent = branding.accent_color, ink = '#1F2937', muted = '#6B7280', line = '#E5E7EB';
  const W = 242.65, H = 153.07, M = 12;
  const number = latin(vehicle.vehicle_number).toUpperCase(), licence = latin(vehicle.driving_license).toUpperCase();
  const site = (branding.site_url || fallbackSiteUrl).replace(/\/+$/, '');
  const title = kind === 'vehicle' ? 'VEHICLE CARD' : 'LICENCE DETAILS';
  const qrText = kind === 'vehicle'
    ? (site ? `${site}/vehicle-status?vehicle=${encodeURIComponent(number)}` : [`${latin(branding.business_name)} - vehicle card (unofficial)`, `Vehicle: ${number}`, `Class: ${shown(vehicle.vehicle_class)}`, `Insurance until: ${formatDate(vehicle.insurance_valid_until)}`, `Fitness until: ${formatDate(vehicle.fitness_valid_until)}`, `PUC until: ${formatDate(vehicle.pucc_valid_until)}`].join('\n'))
    : [`${latin(branding.business_name)} - licence details (unofficial)`, `Licence no: ${licence || '-'}`, `Holder: ${shown(vehicle.owner_name)}`, `LMV / MCWG valid until: ${formatDate(vehicle.lmv_mcmg_valid_until)}`, `Transport valid until: ${formatDate(vehicle.transport_valid_until)}`, `Linked vehicle: ${number}`].join('\n');
  const qr = QRCode.create(qrText, { errorCorrectionLevel: 'M' });

  const doc = new PDFDocument({ size: [W, H], margin: 0, info: { Title: `${kind === 'vehicle' ? number : licence || number} ${kind} card`, Author: latin(branding.business_name), Subject: 'Unofficial information card' } });
  const chunks: Buffer[] = [];
  doc.on('data', chunk => chunks.push(chunk as Buffer));
  const done = new Promise<Buffer>((resolve, reject) => { doc.on('end', () => resolve(Buffer.concat(chunks))); doc.on('error', reject); });

  // Trim text to one line of the given width (uses the font and size currently set on the document).
  const fit = (text: string, width: number) => { let out = text; while (out.length > 1 && doc.widthOfString(out) > width) out = out.slice(0, -1); return out === text ? text : `${out.slice(0, -1).trimEnd()}...`; };
  const frame = () => {
    doc.rect(0, 0, W, H).fill('#FFFFFF');
    doc.rect(0, 0, 5, H).fill(accent);
    let x = M;
    if (logo) { try { doc.image(logo.data, M, 8, { fit: [54, 18], valign: 'center' }); x = M + 60; } catch { x = M; } }
    doc.fillColor(ink).font('Helvetica-Bold').fontSize(7);
    doc.text(fit(latin(branding.business_name), W - x - 78), x, 10, { lineBreak: false });
    doc.fillColor(muted).font('Helvetica').fontSize(4.6).text('UNOFFICIAL - NOT A GOVT. DOCUMENT', x, 19.5, { lineBreak: false, characterSpacing: 0.2 });
    doc.fillColor(accent).font('Helvetica-Bold').fontSize(5.6).text(title, W - M - 84, 11, { width: 84, align: 'right', characterSpacing: 0.5, lineBreak: false });
    doc.moveTo(M, 30).lineTo(W - M + 4, 30).lineWidth(0.5).strokeColor(line).stroke();
  };
  const field = (label: string, value: unknown, x: number, y: number, width: number, size = 6.6) => {
    doc.fillColor(muted).font('Helvetica').fontSize(4.4).text(label.toUpperCase(), x, y, { width, lineBreak: false, characterSpacing: 0.25 });
    doc.fillColor(ink).font('Helvetica-Bold').fontSize(size);
    doc.text(fit(shown(value), width), x, y + 6, { lineBreak: false });
  };
  const col = (W - M * 2 + 4) / 3;

  // Front
  frame();
  if (kind === 'vehicle') {
    doc.fillColor(muted).font('Helvetica').fontSize(4.6).text('REGISTRATION NUMBER', M, 36, { characterSpacing: 0.3 });
    doc.fillColor(ink).font('Helvetica-Bold').fontSize(17).text(number || '-', M, 42, { width: W - M * 2, lineBreak: false, ellipsis: true });
    doc.fillColor(ink).font('Helvetica').fontSize(6.4).text([latin(vehicle.maker_desc), latin(vehicle.maker_model)].filter(Boolean).join('  ') || shown(vehicle.vehicle_class), M, 61, { width: W - M * 2, lineBreak: false, ellipsis: true });
    field('Registered owner', vehicle.owner_name, M, 76, col * 2 - 6);
    field('Registration date', vehicle.registration_date ? formatDate(vehicle.registration_date) : '', M + col * 2, 76, col - 4);
    field('Vehicle class', vehicle.vehicle_class, M, 96, col * 2 - 6);
    field('Fuel', vehicle.fuel_type, M + col * 2, 96, col - 4);
    field('Registering authority', vehicle.registering_authority, M, 116, col * 2 - 6);
    field('RC status', vehicle.vehicle_status, M + col * 2, 116, col - 4);
  } else {
    doc.fillColor(muted).font('Helvetica').fontSize(4.6).text('DRIVING LICENCE NUMBER (AS ON FILE)', M, 36, { characterSpacing: 0.3 });
    doc.fillColor(ink).font('Helvetica-Bold').fontSize(15).text(licence || '-', M, 42, { width: W - M * 2, lineBreak: false, ellipsis: true });
    field('Licence holder', vehicle.owner_name, M, 66, W - M * 2, 8);
    field('LMV / MCWG valid until', formatDate(vehicle.lmv_mcmg_valid_until), M, 90, col * 1.5 - 6);
    field('Transport valid until', formatDate(vehicle.transport_valid_until), M + col * 1.5, 90, col * 1.5 - 4);
    field('Linked vehicle', number, M, 112, col * 1.5 - 6);
    field('Address on record', vehicle.present_address, M + col * 1.5, 112, col * 1.5 - 4);
  }
  doc.fillColor(muted).font('Helvetica').fontSize(4.2).text(`Generated ${formatDate(now)}`, M, H - 11, { lineBreak: false });
  doc.rect(5, H - 3, W - 5, 3).fill(accent);

  // Back
  doc.addPage({ size: [W, H], margin: 0 });
  frame();
  const qrSize = 74, qrX = M, qrY = 36, cells = qr.modules.size, quiet = 2, cell = qrSize / (cells + quiet * 2);
  doc.fillColor('#111111');
  for (let row = 0; row < cells; row++) for (let c = 0; c < cells; c++) if (qr.modules.get(row, c)) doc.rect(qrX + (c + quiet) * cell, qrY + (row + quiet) * cell, cell + 0.1, cell + 0.1).fill();
  doc.fillColor(muted).font('Helvetica').fontSize(4.2).text(kind === 'vehicle' && site ? 'Scan to check current status' : 'Scan for a text copy', qrX, qrY + qrSize + 1, { width: qrSize, align: 'center', lineBreak: false });
  const listX = qrX + qrSize + 10, listW = W - M - listX + 4;
  const taxText = latin(vehicle.tax_valid_until_text);
  const rows: [string, unknown, string?][] = kind === 'vehicle'
    ? [['Insurance', vehicle.insurance_valid_until], ['Fitness', vehicle.fitness_valid_until], ['PUC', vehicle.pucc_valid_until], ['Road tax', vehicle.tax_valid_until, taxText && !toDate(vehicle.tax_valid_until) ? taxText : undefined], ['Permit', vehicle.permit_valid_until], ['National permit', vehicle.national_permit_valid_until]]
    : [['LMV / MCWG', vehicle.lmv_mcmg_valid_until], ['Transport', vehicle.transport_valid_until]];
  doc.fillColor(accent).font('Helvetica-Bold').fontSize(5).text('VALIDITY', listX, 36, { characterSpacing: 0.4, lineBreak: false });
  rows.forEach(([label, value, override], index) => {
    const y = 45 + index * 11.5, state = override ? { label: override.slice(0, 14), color: '#067647', fill: '#D1FADF' } : validity(value, now);
    doc.fillColor(ink).font('Helvetica').fontSize(5.6).text(label, listX, y, { lineBreak: false });
    doc.fillColor(state.color).font('Helvetica-Bold').fontSize(5.6).text(override ? state.label : toDate(value) ? `${formatDate(value)}${state.label === 'Valid' ? '' : state.label === 'Expired' ? ' (expired)' : ' (due)'}` : 'Not on file', listX + 44, y, { width: listW - 44, align: 'right', lineBreak: false });
    doc.moveTo(listX, y + 8.2).lineTo(listX + listW, y + 8.2).lineWidth(0.3).strokeColor(line).stroke();
  });
  doc.fillColor(muted).font('Helvetica').fontSize(4.1).text(`Unofficial information card from ${latin(branding.business_name)}. Not a government-issued ${kind === 'vehicle' ? 'registration certificate' : 'driving licence'} and not valid as proof of ${kind === 'vehicle' ? 'registration or ownership' : 'identity or permission to drive'}. Carry the original or the official DigiLocker / mParivahan copy.`, M, H - 31, { width: W - M * 2 + 4, lineGap: 0.6 });
  const footer = [latin(branding.contact_line), site.replace(/^https?:\/\//, '')].filter(Boolean).join('  |  ');
  if (footer) doc.fillColor(ink).font('Helvetica-Bold').fontSize(4.4).text(footer, M, H - 11, { width: W - M * 2, lineBreak: false, ellipsis: true });
  doc.rect(5, H - 3, W - 5, 3).fill(accent);
  doc.end();
  return done;
}
