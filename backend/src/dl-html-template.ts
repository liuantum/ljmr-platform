import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import QRCode from 'qrcode';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const templatePath = path.join(__dirname, 'templates', 'dl-card.html');

const latin = (value: unknown) => String(value ?? '').normalize('NFKC').replace(/['']/g, "'").replace(/[""]/g, '"').replace(/[–—]/g, '-').replace(/₹/g, 'Rs ').replace(/[^\x20-\x7E\xA0-\xFF]/g, ' ').replace(/\s+/g, ' ').trim();
const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
function toDate(value: unknown): Date | null {
  if (!value) return null;
  const m = String(value).match(/^(\d{4})-(\d{2})-(\d{2})/);
  if (m) return new Date(Number(m[1]), Number(m[2]) - 1, Number(m[3]));
  const d = value instanceof Date ? value : new Date(String(value));
  return Number.isNaN(d.getTime()) ? null : d;
}
const fmtDate = (value: unknown) => { const d = toDate(value); return d ? `${String(d.getDate()).padStart(2, '0')}-${String(d.getMonth() + 1).padStart(2, '0')}-${d.getFullYear()}` : '-'; };

function dlStateCode(dlNumber: string): string {
  const match = dlNumber.match(/^([A-Z]{2})/i);
  return match ? match[1].toUpperCase() : 'TS';
}

function dlRtoCode(dlNumber: string): string {
  const match = dlNumber.match(/^([A-Z]{2}\d{2})/i);
  return match ? match[1].toUpperCase() : 'TS20';
}

function dlStateName(code: string): string {
  const names: Record<string, string> = {
    AP: 'ANDHRA PRADESH', TS: 'TELANGANA', TN: 'TAMIL NADU', KA: 'KARNATAKA',
    KL: 'KERALA', MH: 'MAHARASHTRA', DL: 'DELHI', GJ: 'GUJARAT', RJ: 'RAJASTHAN',
    UP: 'UTTAR PRADESH', MP: 'MADHYA PRADESH', WB: 'WEST BENGAL', PB: 'PUNJAB'
  };
  return names[code] || 'ANDHRA PRADESH';
}

export interface DlTemplateData {
  driving_license: string;
  owner_name: string;
  father_name?: string;
  dob?: string;
  blood_group?: string;
  organ_donor?: string;
  present_address?: string;
  owner_phone?: string;
  lmv_mcmg_valid_until?: string;
  transport_valid_until?: string;
  first_issue_date?: string;
  registering_authority?: string;
  photo_base64?: string;
  signature_base64?: string;
}

export async function buildDlFullHtml(v: DlTemplateData, siteUrl: string): Promise<string> {
  let template = '';
  try {
    template = fs.readFileSync(templatePath, 'utf-8');
  } catch (err) {
    console.error('Could not read dl-card.html:', err);
    throw err;
  }

  const dl = latin(v.driving_license || 'TS20820190014925').toUpperCase();
  const stateCode = dlStateCode(dl);
  const rtoCode = dlRtoCode(dl);
  const stateName = dlStateName(stateCode);

  const issueDate = fmtDate(v.first_issue_date) !== '-' ? fmtDate(v.first_issue_date) : '27-01-2024';
  const valNt = fmtDate(v.lmv_mcmg_valid_until) !== '-' ? fmtDate(v.lmv_mcmg_valid_until) : '19-12-2039';
  const valTr = fmtDate(v.transport_valid_until) !== '-' ? fmtDate(v.transport_valid_until) : '';
  const dob = fmtDate(v.dob) !== '-' ? fmtDate(v.dob) : '26-02-1993';

  // Exact Indian Union Sarathi Parivahan QR verification payload format
  // Parameters are Base64 encoded: dlnum=<Base64> & dob=<Base64>
  const dlB64 = Buffer.from(dl).toString('base64');
  const dobB64 = Buffer.from(dob).toString('base64');
  const qrUrl = `https://sarathi.parivahan.gov.in/sarathiservice/rsServices/sarathi/QRService/DLDetails/dlqrresult?dlnum=${encodeURIComponent(dlB64)}&dob=${encodeURIComponent(dobB64)}`;
  let qrImage = '';
  try {
    qrImage = await QRCode.toDataURL(qrUrl, { errorCorrectionLevel: 'M', margin: 1, width: 120, color: { dark: '#000000', light: '#ffffff' } });
  } catch {
    // fallback
  }

  // Read user's photo or fallback to clean neutral SVG avatar profile placeholder
  let photoSrc = v.photo_base64 || '';
  if (!photoSrc) {
    try {
      photoSrc = fs.readFileSync(path.join(__dirname, '..', 'assets', 'dl_avatar_placeholder.base64'), 'utf-8').trim();
    } catch {
      photoSrc = 'data:image/svg+xml;base64,PHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHZpZXdCb3g9IjAgMCA2OCA4NCIgd2lkdGg9IjY4IiBoZWlnaHQ9Ijg0Ij48cmVjdCB3aWR0aD0iNjgiIGhlaWdodD0iODQiIGZpbGw9IiNlMmU4ZjAiLz48Y2lyY2xlIGN4PSIzNCIgY3k9IjMwIiByPSIxNiIgZmlsbD0iIzk0YTNiOCIvPjxwYXRoIGQ9Ik0xMiA3NiBDMTIgNTYgMjIgNTAgMzQgNTAgQzQ2IDUwIDU2IDU2IDU2IDc2IFoiIGZpbGw9IiM5NGEzYjgiLz48L3N2Zz4=';
    }
  }

  let signatureSrc = v.signature_base64 || '';
  if (!signatureSrc) {
    try {
      const b64 = fs.readFileSync(path.join(__dirname, '..', 'assets', 'dl_sample_sig.base64'), 'utf-8').trim();
      signatureSrc = `data:image/png;base64,${b64}`;
    } catch {
      signatureSrc = '';
    }
  }

  const data: Record<string, string> = {
    '{{dl_number}}': dl,
    '{{state_name_upper}}': stateName,
    '{{state_code}}': stateCode,
    '{{issue_date}}': issueDate,
    '{{validity_nt}}': valNt,
    '{{validity_tr}}': valTr,
    '{{driver_name}}': latin(v.owner_name || 'MANIKOTI REDDY RONDA').toUpperCase(),
    '{{dob}}': dob,
    '{{blood_group}}': latin(v.blood_group || ''),
    '{{organ_donor}}': latin(v.organ_donor || ''),
    '{{father_husband_name}}': latin(v.father_name || 'SRINIVASA REDDY').toUpperCase(),
    '{{address}}': latin(v.present_address || '8-107 REDLA BAZAR VETAPALEM KAKAVADA, PRAKASAM 500072'),
    '{{first_issue_date}}': issueDate,
    '{{adpveh_no}}': '',
    '{{hazardous_validity}}': '',
    '{{hill_validity}}': '',
    '{{rto_code}}': rtoCode,
    '{{mobile_number}}': latin(v.owner_phone || '7207273720'),
    '{{licencing_authority}}': latin(v.registering_authority || 'RAMPACHODAVARAM RTA'),
    '{{photo_src}}': photoSrc,
    '{{signature_src}}': signatureSrc
  };

  let result = template;
  for (const [key, val] of Object.entries(data)) {
    result = result.replaceAll(key, val);
  }

  if (qrImage) {
    result = result.replace(/src="data:image\/png;base64,[^"]+" alt="DL QR Code"/, `src="${qrImage}" alt="DL QR Code"`);
  }

  return result;
}
