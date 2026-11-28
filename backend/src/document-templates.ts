// JMR document templates: RC Card and Licence Card (card size, front and back).
// Everything here is JMR's own design. No government emblem, seal, layout or wording is used, and every page
// carries a fixed notice that the document is not issued by the government; admins can edit everything else.
import PDFDocument from 'pdfkit';
import QRCode from 'qrcode';
import { pool } from './db.js';
import { detectLogoMime, type SummaryBranding, type SummaryLogo } from './vehicle-summary.js';

export type TemplateKey = 'rc' | 'dl';
export const TEMPLATE_KEYS: TemplateKey[] = ['rc', 'dl'];

export type DocumentTemplate = {
  enabled: boolean;
  name: string;
  title: string;
  subtitle: string;
  color: string;
  show_qr: boolean;
  show_validity: boolean;
  fields: string[];
  footer: string;
  statement: string;
  signatory_name: string;
  signatory_title: string;
};

/** Fixed notice on every JMR document. Not editable. */
export const FIXED_NOTICE = 'JMR information document. Not issued by any government authority and not valid as proof of registration, licence, ownership or identity. For official copies use DigiLocker or mParivahan.';

/** Fields an admin can choose to print, per template. */
export const FIELD_CATALOGUE: Record<string, string> = {
  owner_name: 'Owner name',
  owner_phone: 'Owner mobile',
  registration_date: 'Registration date',
  registering_authority: 'Registered at',
  vehicle_status: 'RC status',
  vehicle_class: 'Vehicle class',
  vehicle_type: 'Vehicle type',
  maker_desc: 'Maker',
  maker_model: 'Model',
  body_type_desc: 'Body type',
  fuel_type: 'Fuel',
  color: 'Colour',
  manufacturer_month_year: 'Manufactured',
  seat_capacity: 'Seating capacity',
  unladen_weight: 'Unladen weight (kg)',
  cylinder_count: 'Cylinders',
  wheelbase: 'Wheelbase',
  purchase_date: 'Purchase date',
  sale_amount: 'Sale amount',
  financer: 'Financer',
  insurance_company: 'Insurance company',
  insurance_policy_no: 'Insurance policy no.',
  present_address: 'Present address',
  permanent_address: 'Permanent address',
  driving_license: 'Licence number',
  lmv_mcmg_valid_until: 'LMV / MCWG valid until',
  transport_valid_until: 'TRANS valid until',
  date_of_birth: 'Date of birth',
  licence_classes: 'Vehicle classes',
  licence_status: 'Licence status',
  issue_date: 'Licence issued on',
};
/** Fields that only belong on the Licence Card. */
const LICENCE_ONLY = ['driving_license', 'lmv_mcmg_valid_until', 'transport_valid_until', 'date_of_birth', 'licence_classes', 'licence_status', 'issue_date'];
export const TEMPLATE_FIELDS: Record<TemplateKey, string[]> = {
  rc: Object.keys(FIELD_CATALOGUE).filter(k => !LICENCE_ONLY.includes(k)),
  dl: ['owner_name', 'owner_phone', 'driving_license', 'date_of_birth', 'licence_classes', 'licence_status', 'issue_date', 'lmv_mcmg_valid_until', 'transport_valid_until', 'registering_authority'],
};

export const DEFAULT_TEMPLATES: Record<TemplateKey, DocumentTemplate> = {
  rc: {
    enabled: true,
    name: 'JMR RC Card',
    title: 'RC DETAILS CARD',
    subtitle: 'Vehicle registration details',
    color: '#D92D20',
    show_qr: true,
    show_validity: true,
    fields: ['owner_name', 'registration_date', 'vehicle_class', 'maker_desc', 'maker_model', 'fuel_type', 'color', 'registering_authority'],
    footer: '',
    statement: '',
    signatory_name: '',
    signatory_title: '',
  },
  dl: {
    enabled: true,
    name: 'JMR Licence Card',
    title: 'LICENCE DETAILS CARD',
    subtitle: 'Driving licence validity',
    color: '#D92D20',
    show_qr: true,
    show_validity: true,
    fields: ['owner_name', 'date_of_birth', 'licence_classes', 'lmv_mcmg_valid_until', 'transport_valid_until', 'owner_phone'],
    footer: '',
    statement: '',
    signatory_name: '',
    signatory_title: '',
  },
};

const clean = (value: unknown, max: number) => String(value ?? '').replace(/[\r\t]+/g, ' ').replace(/\n{3,}/g, '\n\n').trim().slice(0, max);

/** Keeps an admin's template edits within safe limits; unknown fields and bad colours fall back to the defaults. */
export function sanitizeTemplate(key: TemplateKey, input: any): DocumentTemplate {
  const d = DEFAULT_TEMPLATES[key];
  const color = clean(input?.color, 7);
  const allowed = new Set(TEMPLATE_FIELDS[key]);
  const fields = Array.isArray(input?.fields) ? [...new Set(input.fields.map(String).filter((f: string) => allowed.has(f)))] as string[] : d.fields;
  return {
    enabled: typeof input?.enabled === 'boolean' ? input.enabled : d.enabled,
    name: clean(input?.name, 60) || d.name,
    title: clean(input?.title, 40).replace(/\n/g, ' ') || d.title,
    subtitle: clean(input?.subtitle, 80).replace(/\n/g, ' '),
    color: /^#[0-9a-fA-F]{6}$/.test(color) ? color.toUpperCase() : d.color,
    show_qr: typeof input?.show_qr === 'boolean' ? input.show_qr : d.show_qr,
    show_validity: typeof input?.show_validity === 'boolean' ? input.show_validity : d.show_validity,
    fields,
    footer: clean(input?.footer, 240).replace(/\n/g, ' '),
    statement: '',
    signatory_name: '',
    signatory_title: '',
  };
}

export type TemplateImages = { logo: SummaryLogo | null; signature: SummaryLogo | null };

/** Saved templates (defaults filled in) and their own logo / signature images. */
export async function loadTemplates(): Promise<{ templates: Record<TemplateKey, DocumentTemplate>; images: Record<TemplateKey, TemplateImages> }> {
  const { rows } = await pool.query("SELECT key, value FROM settings WHERE key = 'document_templates' OR key LIKE 'template_image_%'");
  const values = Object.fromEntries(rows.map(r => [r.key, r.value]));
  const saved = values.document_templates || {};
  const image = (name: string): SummaryLogo | null => {
    const v = values[`template_image_${name}`];
    if (!v?.data) return null;
    const data = Buffer.from(String(v.data), 'base64'), mime = detectLogoMime(data);
    return mime ? { mime, data } : null;
  };
  const templates = {} as Record<TemplateKey, DocumentTemplate>;
  const images = {} as Record<TemplateKey, TemplateImages>;
  for (const key of TEMPLATE_KEYS) {
    templates[key] = sanitizeTemplate(key, { ...DEFAULT_TEMPLATES[key], ...(saved[key] || {}) });
    images[key] = { logo: image(`${key}_logo`), signature: null };
  }
  return { templates, images };
}

// ---------------------------------------------------------------- formatting helpers
const latin = (value: unknown) => String(value ?? '').normalize('NFKC').replace(/[‘’]/g, "'").replace(/[“”]/g, '"').replace(/[–—]/g, '-').replace(/₹/g, 'Rs ').replace(/[^\x20-\x7E\xA0-\xFF]/g, ' ').replace(/\s+/g, ' ').trim();
const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
function toDate(value: unknown): Date | null {
  if (!value) return null;
  const m = String(value).match(/^(\d{4})-(\d{2})-(\d{2})/);
  if (m) return new Date(Number(m[1]), Number(m[2]) - 1, Number(m[3]));
  const d = value instanceof Date ? value : new Date(String(value));
  return Number.isNaN(d.getTime()) ? null : d;
}
const fmtDate = (value: unknown) => { const d = toDate(value); return d ? `${String(d.getDate()).padStart(2, '0')} ${months[d.getMonth()]} ${d.getFullYear()}` : '-'; };
const isLtt = (v: any) => latin(v.tax_valid_until_text).toUpperCase() === 'LTT' && !toDate(v.tax_valid_until);

/** How one field prints. */
function fieldValue(v: any, key: string): string {
  const raw = latin(v[key]);
  if (key.endsWith('_date') || key.endsWith('_until') || key === 'date_of_birth') return fmtDate(v[key]);
  if (key === 'sale_amount') return raw ? `Rs ${Number(raw).toLocaleString('en-IN', { maximumFractionDigits: 0 })}` : '-';
  if (['unladen_weight', 'wheelbase', 'seat_capacity', 'cylinder_count'].includes(key)) return raw ? raw.replace(/\.0+$/, '') : '-';
  if (key === 'vehicle_type') return ({ T: 'Transport', N: 'Non-transport' } as Record<string, string>)[raw.toUpperCase()] || raw || '-';
  if (key.endsWith('_address') && /^\*+$/.test(raw)) return 'Not shared by Vahan';
  return raw || '-';
}

function status(value: unknown, now: Date): { label: string; color: string; fill: string } {
  const date = toDate(value);
  if (!date) return { label: 'Not on file', color: '#6B7280', fill: '#F3F4F6' };
  const days = Math.floor((date.getTime() - new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime()) / 86_400_000);
  if (days < 0) return { label: 'Expired', color: '#B42318', fill: '#FEE4E2' };
  if (days <= 30) return { label: `Due in ${days} day${days === 1 ? '' : 's'}`, color: '#B54708', fill: '#FEF0C7' };
  return { label: 'Valid', color: '#067647', fill: '#D1FADF' };
}

/** Document dates for the validity table; permit and licence dates only when on file. */
function validityRows(v: any, now: Date): { label: string; date: string; s: { label: string; color: string; fill: string } }[] {
  const rows: [string, unknown, boolean][] = [
    ['Insurance', v.insurance_valid_until, true],
    ['Fitness', v.fitness_valid_until, true],
    ['Pollution (PUC)', v.pucc_valid_until, true],
    ['Road tax', v.tax_valid_until, true],
    ['Permit', v.permit_valid_until, false],
    ['National permit', v.national_permit_valid_until, false],
  ];
  return rows
    .filter(([, value, always]) => always || toDate(value))
    .map(([label, value]) => label === 'Road tax' && isLtt(v)
      ? { label, date: 'Lifetime (LTT)', s: { label: 'Lifetime', color: '#067647', fill: '#D1FADF' } }
      : { label, date: fmtDate(value), s: status(value, now) });
}

function startDoc(size: [number, number] | 'A4', title: string, author: string) {
  const doc = new PDFDocument({ size, margin: 0, info: { Title: title, Author: author, Subject: 'JMR information document (not a government document)' } });
  const chunks: Buffer[] = [];
  doc.on('data', chunk => chunks.push(chunk as Buffer));
  const done = new Promise<Buffer>((resolve, reject) => { doc.on('end', () => resolve(Buffer.concat(chunks))); doc.on('error', reject); });
  return { doc, done };
}

function drawQr(doc: PDFKit.PDFDocument, text: string, x: number, y: number, size: number) {
  const qr = QRCode.create(text, { errorCorrectionLevel: 'M' });
  const cells = qr.modules.size, quiet = 2, cell = size / (cells + quiet * 2);
  doc.rect(x, y, size, size).fill('#FFFFFF');
  doc.fillColor('#111111');
  for (let r = 0; r < cells; r++) for (let c = 0; c < cells; c++) if (qr.modules.get(r, c)) doc.rect(x + (c + quiet) * cell, y + (r + quiet) * cell, cell + 0.1, cell + 0.1).fill();
}

function qrTarget(v: any, branding: SummaryBranding, site: string) {
  const number = latin(v.vehicle_number).toUpperCase();
  return site
    ? `${site}/vehicle-status?vehicle=${encodeURIComponent(number)}`
    : `${latin(branding.business_name)} (JMR information document)\nVehicle: ${number}\nInsurance: ${fmtDate(v.insurance_valid_until)}\nFitness: ${fmtDate(v.fitness_valid_until)}\nPUC: ${fmtDate(v.pucc_valid_until)}`;
}

/** A short reference printed on the document, e.g. JMR-CERT-GJ12BT6533-20261119. */
export function documentNumber(key: TemplateKey, v: any, now = new Date()) {
  const ymd = `${now.getFullYear()}${String(now.getMonth() + 1).padStart(2, '0')}${String(now.getDate()).padStart(2, '0')}`;
  return `JMR-${{ rc: 'RC', dl: 'DL' }[key]}-${latin(key === 'dl' && v.driving_license ? v.driving_license : v.vehicle_number).toUpperCase().replace(/[^A-Z0-9]/g, '')}-${ymd}`;
}

// ---------------------------------------------------------------- card templates (RC and Licence)
const CARD: [number, number] = [242.65, 153.07]; // 85.6 x 54 mm

function cardHeader(doc: PDFKit.PDFDocument, t: DocumentTemplate, branding: SummaryBranding, logo: SummaryLogo | null) {
  const [W] = CARD;
  doc.rect(0, 0, W, 30).fill(t.color);
  let x = 8;
  if (logo) {
    doc.roundedRect(6, 4, 44, 22, 3).fill('#FFFFFF');
    try { doc.image(logo.data, 8, 6, { fit: [40, 18], align: 'center', valign: 'center' }); } catch { /* skip */ }
    x = 56;
  }
  doc.fillColor('#FFFFFF').font('Helvetica-Bold').fontSize(7.2).text(latin(branding.business_name), x, 6, { width: W - x - 8, lineBreak: false, ellipsis: true });
  doc.fillColor('#FFFFFF').font('Helvetica-Bold').fontSize(8.6).text(latin(t.title), x, 15.5, { width: W - x - 8, lineBreak: false, ellipsis: true, characterSpacing: 0.5 });
}

function cardNotice(doc: PDFKit.PDFDocument) {
  const [W, H] = CARD;
  doc.rect(0, H - 16, W, 16).fill('#FFF7E6');
  doc.fillColor('#8A5A00').font('Helvetica').fontSize(3.6).text(FIXED_NOTICE, 6, H - 13.5, { width: W - 12, align: 'center' });
}

function cardFields(doc: PDFKit.PDFDocument, v: any, keys: string[], x: number, y: number, w: number, maxY: number) {
  const colW = w / 2;
  let i = 0;
  for (const key of keys) {
    const cx = x + (i % 2) * colW, cy = y + Math.floor(i / 2) * 17;
    if (cy > maxY) break;
    doc.fillColor('#6B7280').font('Helvetica').fontSize(4.4).text((FIELD_CATALOGUE[key] || key).toUpperCase(), cx, cy, { width: colW - 4, lineBreak: false, ellipsis: true });
    doc.fillColor('#111827').font('Helvetica-Bold').fontSize(6.2).text(fieldValue(v, key), cx, cy + 5.5, { width: colW - 4, lineBreak: false, ellipsis: true });
    i++;
  }
}

function cardBack(doc: PDFKit.PDFDocument, v: any, t: DocumentTemplate, branding: SummaryBranding, site: string, now: Date, key: TemplateKey) {
  const [W, H] = CARD;
  doc.addPage({ size: CARD, margin: 0 });
  doc.rect(0, 0, W, 4).fill(t.color);
  doc.fillColor(t.color).font('Helvetica-Bold').fontSize(6.5).text(key === 'dl' ? 'LICENCE VALIDITY' : 'DOCUMENT VALIDITY', 8, 9, { characterSpacing: 0.5 });
  let y = 20;
  const rows = key === 'dl'
    ? [['LMV / MCWG', v.lmv_mcmg_valid_until], ['TRANS', v.transport_valid_until]].map(([label, value]) => ({ label: String(label), date: fmtDate(value), s: status(value, now) }))
    : validityRows(v, now);
  if (t.show_validity) {
    for (const r of rows.slice(0, 7)) {
      doc.fillColor('#111827').font('Helvetica').fontSize(5.6).text(r.label, 8, y + 1.5, { width: 80, lineBreak: false });
      doc.font('Helvetica-Bold').fontSize(5.6).text(r.date, 90, y + 1.5, { width: 60, lineBreak: false });
      doc.font('Helvetica-Bold').fontSize(4.6);
      const pw = doc.widthOfString(r.s.label) + 8;
      doc.roundedRect(W - 8 - pw - (t.show_qr ? 56 : 0), y, pw, 9, 4.5).fill(r.s.fill);
      doc.fillColor(r.s.color).text(r.s.label, W - 8 - pw - (t.show_qr ? 56 : 0) + 4, y + 2.4, { lineBreak: false });
      y += 11.5;
    }
  }
  if (t.show_qr) {
    // The licence QR holds a short text copy (no date of birth); the RC QR links to the public vehicle status page.
    const qr = key === 'dl'
      ? `${latin(branding.business_name)} (JMR information document)\nLicence: ${latin(v.driving_license).toUpperCase()}\nLMV / MCWG: ${fmtDate(v.lmv_mcmg_valid_until)}\nTRANS: ${fmtDate(v.transport_valid_until)}`
      : qrTarget(v, branding, site);
    drawQr(doc, qr, W - 58, 18, 50);
    doc.fillColor('#6B7280').font('Helvetica').fontSize(3.8).text(site && key !== 'dl' ? 'Scan to check status' : 'Scan for a text copy', W - 62, 70, { width: 58, align: 'center' });
  }
  const foot = [latin(t.footer), latin(branding.contact_line)].filter(Boolean).join('  |  ');
  if (foot) doc.fillColor('#374151').font('Helvetica').fontSize(4.6).text(foot, 8, H - 32, { width: W - 16, align: 'center', lineBreak: false, ellipsis: true });
  doc.fillColor('#6B7280').font('Helvetica').fontSize(4.2).text(`${documentNumber(key, v, now)}  ·  ${fmtDate(now)}`, 8, H - 24, { width: W - 16, align: 'center' });
  cardNotice(doc);
}

export async function buildRcCardPdf(v: any, branding: SummaryBranding, t: DocumentTemplate, logo: SummaryLogo | null, site: string): Promise<Buffer> {
  const now = new Date(), [W, H] = CARD, number = latin(v.vehicle_number).toUpperCase();
  const { doc, done } = startDoc(CARD, `${number} ${t.name}`, latin(branding.business_name));
  cardHeader(doc, t, branding, logo);
  doc.fillColor('#6B7280').font('Helvetica').fontSize(4.6).text('REGISTRATION NUMBER', 8, 35, { characterSpacing: 0.4 });
  doc.fillColor('#111827').font('Helvetica-Bold').fontSize(14).text(number || '-', 8, 41, { width: W - 16, lineBreak: false });
  if (t.subtitle) doc.fillColor('#6B7280').font('Helvetica').fontSize(4.8).text(latin(t.subtitle), 8, 57, { width: W - 16, lineBreak: false, ellipsis: true });
  cardFields(doc, v, t.fields, 8, 66, W - 16, H - 34);
  cardNotice(doc);
  cardBack(doc, v, t, branding, site, now, 'rc');
  doc.end();
  return done;
}

export async function buildDlCardPdf(v: any, branding: SummaryBranding, t: DocumentTemplate, logo: SummaryLogo | null, site: string): Promise<Buffer> {
  const now = new Date(), [W, H] = CARD;
  const licence = latin(v.driving_license).toUpperCase();
  const { doc, done } = startDoc(CARD, `${licence || latin(v.vehicle_number)} ${t.name}`, latin(branding.business_name));
  cardHeader(doc, t, branding, logo);
  // The holder's passport-size photo and signature (uploaded in the app) sit in a column on the right.
  const photo = Buffer.isBuffer(v.holder_photo) ? v.holder_photo : null, signature = Buffer.isBuffer(v.holder_signature) ? v.holder_signature : null;
  const side = photo || signature ? 50 : 0, textW = W - 16 - side;
  if (side) {
    const x = W - 8 - 44;
    if (photo) {
      doc.roundedRect(x, 34, 44, 54, 2).lineWidth(0.5).strokeColor('#D0D5DD').stroke();
      try { doc.image(photo, x + 1, 35, { fit: [42, 52], align: 'center', valign: 'center' }); } catch { /* unreadable image: leave the frame empty */ }
    }
    if (signature) {
      doc.rect(x, 91, 44, 17).fill('#FFFFFF');
      try { doc.image(signature, x + 1, 92, { fit: [42, 15], align: 'center', valign: 'center' }); } catch { /* skip */ }
      doc.fillColor('#6B7280').font('Helvetica').fontSize(3.6).text('Holder signature', x, 109.5, { width: 44, align: 'center', lineBreak: false });
    }
  }
  doc.fillColor('#6B7280').font('Helvetica').fontSize(4.6).text('LICENCE NUMBER', 8, 35, { characterSpacing: 0.4 });
  doc.fillColor('#111827').font('Helvetica-Bold').fontSize(12).text(licence || '-', 8, 41, { width: textW, lineBreak: false, ellipsis: true });
  if (t.subtitle) doc.fillColor('#6B7280').font('Helvetica').fontSize(4.8).text(latin(t.subtitle), 8, 55, { width: textW, lineBreak: false, ellipsis: true });
  cardFields(doc, v, t.fields.filter(k => k !== 'driving_license'), 8, 64, textW, H - 34);
  cardNotice(doc);
  cardBack(doc, v, t, branding, site, now, 'dl');
  doc.end();
  return done;
}

export async function buildTemplatePdf(key: TemplateKey, v: any, branding: SummaryBranding, t: DocumentTemplate, images: TemplateImages, sharedLogo: SummaryLogo | null, site: string) {
  const logo = images.logo || sharedLogo;
  if (key === 'rc') return buildRcCardPdf(v, branding, t, logo, site);
  return buildDlCardPdf(v, branding, t, logo, site);
}

// ---------------------------------------------------------------- public compliance status (A4)
/**
 * One-page compliance status for the public vehicle status page. Only non-personal details are printed:
 * no owner name, phone, address, finance or policy numbers.
 */
export async function buildCompliancePdf(v: any, branding: SummaryBranding, logo: SummaryLogo | null, site: string): Promise<Buffer> {
  const now = new Date(), number = latin(v.vehicle_number).toUpperCase();
  const { doc, done } = startDoc('A4', `${number} compliance status`, latin(branding.business_name));
  const W = 595.28, H = 841.89, M = 48, colour = '#D92D20';
  doc.rect(0, 0, W, 96).fill(colour);
  let x = M;
  if (logo) {
    doc.roundedRect(M, 22, 112, 52, 8).fill('#FFFFFF');
    try { doc.image(logo.data, M + 8, 28, { fit: [96, 40], align: 'center', valign: 'center' }); } catch { /* skip */ }
    x = M + 128;
  }
  doc.fillColor('#FFFFFF').font('Helvetica-Bold').fontSize(13).text(latin(branding.business_name), x, 30, { width: W - x - M });
  doc.font('Helvetica-Bold').fontSize(19).text('VEHICLE COMPLIANCE STATUS', x, 50, { width: W - x - M, characterSpacing: 0.6 });

  doc.fillColor('#6B7280').font('Helvetica').fontSize(9).text('REGISTRATION NUMBER', M, 122, { characterSpacing: 0.6 });
  doc.fillColor('#111827').font('Helvetica-Bold').fontSize(30).text(number || '-', M, 136);
  const facts: [string, string][] = [
    ['Vehicle class', fieldValue(v, 'vehicle_class')], ['Fuel', fieldValue(v, 'fuel_type')],
    ['Registered at', fieldValue(v, 'registering_authority')], ['RC status', fieldValue(v, 'vehicle_status')],
  ];
  facts.forEach(([label, value], i) => {
    const fx = M + (i % 2) * ((W - 2 * M) / 2), fy = 186 + Math.floor(i / 2) * 36;
    doc.fillColor('#6B7280').font('Helvetica').fontSize(8).text(label.toUpperCase(), fx, fy, { characterSpacing: 0.4 });
    doc.fillColor('#111827').font('Helvetica-Bold').fontSize(12).text(value, fx, fy + 11, { width: (W - 2 * M) / 2 - 12, lineBreak: false, ellipsis: true });
  });

  let y = 270;
  doc.fillColor(colour).font('Helvetica-Bold').fontSize(12).text('DOCUMENT VALIDITY', M, y, { characterSpacing: 0.6 });
  y += 24;
  doc.rect(M, y, W - 2 * M, 24).fill('#F3F4F6');
  doc.fillColor('#374151').font('Helvetica-Bold').fontSize(9);
  doc.text('DOCUMENT', M + 12, y + 8); doc.text('VALID UNTIL', M + 220, y + 8); doc.text('STATUS', W - M - 130, y + 8);
  y += 24;
  const rows: [string, unknown][] = [
    ['Insurance', v.insurance_valid_until], ['Fitness', v.fitness_valid_until], ['Pollution (PUC)', v.pucc_valid_until], ['Road tax', v.tax_valid_until],
    ['Permit', v.permit_valid_until], ['National permit', v.national_permit_valid_until],
  ];
  for (const [label, value] of rows) {
    const ltt = label === 'Road tax' && isLtt(v);
    if (!ltt && !toDate(value) && (label === 'Permit' || label === 'National permit')) continue;
    const s = ltt ? { label: 'Lifetime', color: '#067647', fill: '#D1FADF' } : status(value, now);
    doc.fillColor('#111827').font('Helvetica').fontSize(11).text(label, M + 12, y + 10);
    doc.font('Helvetica-Bold').text(ltt ? 'Lifetime (LTT)' : fmtDate(value), M + 220, y + 10);
    doc.font('Helvetica-Bold').fontSize(9);
    const pw = doc.widthOfString(s.label) + 18;
    doc.roundedRect(W - M - 130, y + 6, pw, 18, 9).fill(s.fill);
    doc.fillColor(s.color).text(s.label, W - M - 130 + 9, y + 11, { lineBreak: false });
    y += 32;
    doc.moveTo(M, y).lineTo(W - M, y).lineWidth(0.5).strokeColor('#E5E7EB').stroke();
  }

  const qrSize = 92, qy = y + 30;
  if (site) {
    drawQr(doc, qrTarget(v, branding, site), M, qy, qrSize);
    doc.fillColor('#374151').font('Helvetica').fontSize(9).text('Scan to see the latest status online. Dates are as recorded by JMR on the date below and may have changed since.', M + qrSize + 16, qy + 18, { width: W - 2 * M - qrSize - 16 });
  } else {
    doc.fillColor('#374151').font('Helvetica').fontSize(9).text('Dates are as recorded by JMR on the date below and may have changed since.', M, qy, { width: W - 2 * M });
  }
  doc.fillColor('#6B7280').font('Helvetica').fontSize(9).text(`Generated ${fmtDate(now)}`, M, qy + (site ? qrSize + 14 : 20));
  const contact = latin(branding.contact_line);
  if (contact) doc.fillColor('#374151').font('Helvetica').fontSize(9).text(contact, M, H - 110, { width: W - 2 * M, align: 'center' });
  doc.rect(0, H - 80, W, 80).fill('#FFF7E6');
  doc.fillColor('#8A5A00').font('Helvetica').fontSize(9).text(FIXED_NOTICE, M, H - 60, { width: W - 2 * M, align: 'center' });
  doc.end();
  return done;
}

/** Sample vehicle (the RC sample from the live platform) for template previews. */
export const SAMPLE_VEHICLE = {
  vehicle_number: 'GJ12BT6533', owner_name: 'SAMPLE OWNER', owner_phone: '+919811111111', registration_date: '2010-02-22',
  registering_authority: 'KACHCHH, Gujarat', vehicle_status: 'ACTIVE', vehicle_class: 'Goods Carrier', vehicle_type: 'T',
  maker_desc: 'TATA MOTORS LTD', maker_model: 'LPS 4018 TC', body_type_desc: 'MXITRI MULTI AXLE (TRAI.)', fuel_type: 'DIESEL', color: 'NP',
  manufacturer_month_year: '1/2010', seat_capacity: 2, unladen_weight: 10210, cylinder_count: 6, wheelbase: 0, purchase_date: '2010-02-22',
  sale_amount: 1881746, financer: '', insurance_company: 'Universal Sompo General Insurance Co. Ltd.', insurance_policy_no: 'AVO/2315/20169575',
  insurance_valid_until: '2027-06-03', fitness_valid_until: '2027-08-23', pucc_valid_until: '2026-10-12', tax_valid_until: null, tax_valid_until_text: 'LTT',
  present_address: '****************', permanent_address: '****************', driving_license: 'GJ1220100012345',
  lmv_mcmg_valid_until: '2030-05-14', transport_valid_until: '2027-01-31',
  date_of_birth: '1990-01-01', licence_classes: 'MCWG, LMV, TRANS', licence_status: 'ACTIVE', issue_date: '2010-05-15',
};
