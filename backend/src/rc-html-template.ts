import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import QRCode from 'qrcode';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const templatePath = path.join(__dirname, 'templates', 'rc-card.html');

const latin = (value: unknown) => String(value ?? '').normalize('NFKC').replace(/['']/g, "'").replace(/[""]/g, '"').replace(/[–—]/g, '-').replace(/₹/g, 'Rs ').replace(/[^\x20-\x7E\xA0-\xFF]/g, ' ').replace(/\s+/g, ' ').trim();
const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
function toDate(value: unknown): Date | null {
  if (!value) return null;
  const m = String(value).match(/^(\d{4})-(\d{2})-(\d{2})/);
  if (m) return new Date(Number(m[1]), Number(m[2]) - 1, Number(m[3]));
  const d = value instanceof Date ? value : new Date(String(value));
  return Number.isNaN(d.getTime()) ? null : d;
}
const fmtDate = (value: unknown) => { const d = toDate(value); return d ? `${String(d.getDate()).padStart(2, '0')}-${months[d.getMonth()]}-${d.getFullYear()}` : '-'; };

function stateCode(vehicleNumber: string): string {
  const match = vehicleNumber.match(/^([A-Z]{2})/i);
  return match ? match[1].toUpperCase() : 'AP';
}

function stateName(code: string): string {
  const names: Record<string, string> = {
    AP: 'Andhra Pradesh', TS: 'Telangana', TN: 'Tamil Nadu', KA: 'Karnataka',
    KL: 'Kerala', MH: 'Maharashtra', DL: 'Delhi', GJ: 'Gujarat', RJ: 'Rajasthan',
    UP: 'Uttar Pradesh', MP: 'Madhya Pradesh', WB: 'West Bengal', PB: 'Punjab',
    HR: 'Haryana', OD: 'Odisha', BR: 'Bihar', JH: 'Jharkhand', CH: 'Chandigarh'
  };
  return names[code] || 'Andhra Pradesh';
}

export interface RcTemplateData {
  vehicle_number: string;
  registration_date: string;
  registering_authority: string;
  vehicle_class: string;
  vehicle_type: string;
  vehicle_status: string;
  owner_name: string;
  father_husband_name?: string;
  maker_desc: string;
  maker_model: string;
  body_type_desc: string;
  fuel_type: string;
  color: string;
  manufacturer_month_year: string;
  seat_capacity: number | string;
  unladen_weight: number | string;
  cylinder_count: number | string;
  wheelbase: number | string;
  chassis_number?: string;
  engine_number?: string;
  fitness_valid_until: string;
  insurance_valid_until: string;
  pucc_valid_until: string;
  tax_valid_until: string;
  tax_valid_until_text?: string;
  present_address: string;
  permanent_address: string;
  owner_serial?: string | number;
  standing_capacity?: number | string;
  sleeper_capacity?: number | string;
  laden_weight?: number | string;
  gross_weight?: number | string;
  cubic_capacity?: number | string;
  horse_power?: number | string;
  emission_norms?: string;
  financer?: string;
}

export async function buildRcFullHtml(v: RcTemplateData, siteUrl: string, customLogo?: string): Promise<string> {
  let template = '';
  try {
    template = fs.readFileSync(templatePath, 'utf-8');
  } catch (err) {
    console.error('Could not read rc-card.html:', err);
    throw err;
  }

  const number = latin(v.vehicle_number || 'AP37TF1051').toUpperCase();
  const sc = stateCode(number);
  const st = stateName(sc);

  const regDate = fmtDate(v.registration_date) !== '-' ? fmtDate(v.registration_date) : (v.registration_date || '30-May-2017');
  const cardIssue = fmtDate(v.fitness_valid_until) !== '-' ? fmtDate(v.fitness_valid_until) : '28-Oct-2026';
  const engineNo = latin(v.engine_number || 'BBZWGH44685');
  const chassisNo = latin(v.chassis_number || 'MD2A41AZ4GWH38724');

  // Exact Indian Union Parivahan QR payload format
  const qrPayload = `Registration No:${number}, Registration Date:${regDate}, Engine No:${engineNo}, Chassis No:${chassisNo}, Click URL to verify:https://qr.parivahan.gov.in/vq/view/RC.xhtml`;
  let qrImage = '';
  try {
    qrImage = await QRCode.toDataURL(qrPayload, { errorCorrectionLevel: 'M', margin: 1, width: 140, color: { dark: '#000000', light: '#00000000' } });
  } catch {
    // fallback to original if QR generation fails
  }

  const mfg = latin(v.manufacturer_month_year) || '11-2016';
  const seating = String(v.seat_capacity ?? '4').replace(/\.0+$/, '');
  const standing = String(v.standing_capacity ?? '0').replace(/\.0+$/, '');
  const sleeper = String(v.sleeper_capacity ?? '0').replace(/\.0+$/, '');
  const unladen = String(v.unladen_weight ?? '505').replace(/\.0+$/, '');
  const laden = String(v.laden_weight ?? '876').replace(/\.0+$/, '');
  const gross = String(v.gross_weight ?? '0').replace(/\.0+$/, '');
  const cubic = String(v.cubic_capacity ?? '447.0');
  const hp = String(v.horse_power ?? '8.0');
  const wb = String(v.wheelbase ?? '2025').replace(/\.0+$/, '');
  const cyl = String(v.cylinder_count ?? '1').replace(/\.0+$/, '');

  const data: Record<string, string> = {
    '{{vehicle_number}}': number,
    '{{registration_date}}': regDate,
    '{{registration_validity}}': 'As per Fitness',
    '{{owner_serial}}': String(v.owner_serial || '1'),
    '{{chassis_number}}': latin(v.chassis_number || 'MD2A41AZ4GWH38724'),
    '{{engine_number}}': latin(v.engine_number || 'BBZWGH44685'),
    '{{owner_name}}': latin(v.owner_name || 'K MURALI KRISHNA').toUpperCase(),
    '{{father_husband_name}}': latin(v.father_husband_name || 'S/O SATTIBABU').toUpperCase(),
    '{{present_address}}': latin(v.present_address || '1-79, BODULURU ROAD, MAREDUMILLI, MAREDUMILLI ANDHRA PRADESH-533295'),
    '{{fuel_type}}': latin(v.fuel_type || 'DIESEL').toUpperCase(),
    '{{emission_norms}}': latin(v.emission_norms || 'BHARAT STAGE III').toUpperCase(),
    '{{card_issue_date}}': cardIssue,
    '{{state_name}}': st,
    '{{state_code}}': sc,
    '{{vehicle_class}}': latin(v.vehicle_class || 'THREE WHEELER (PASSENGER) (3WT)').toUpperCase(),
    '{{mfg_month_year}}': mfg,
    '{{cylinder_count}}': cyl,
    '{{maker_name}}': latin(v.maker_desc || 'BAJAJ AUTO LTD').toUpperCase(),
    '{{maker_model}}': latin(v.maker_model || 'RE MAXIMA DIESEL BSIII').toUpperCase(),
    '{{color}}': latin(v.color || 'GOLDEN YELLOW').toUpperCase(),
    '{{body_type}}': latin(v.body_type_desc || 'Hackney'),
    '{{seating_capacity}}': seating,
    '{{standing_capacity}}': standing,
    '{{sleeper_capacity}}': sleeper,
    '{{unladen_weight}}': unladen,
    '{{laden_weight}}': laden,
    '{{gross_weight}}': gross,
    '{{cubic_capacity}}': cubic,
    '{{horse_power}}': hp,
    '{{wheelbase}}': wb,
    '{{registering_authority}}': latin(v.registering_authority || 'Paderu RTA'),
    '{{financier}}': latin(v.financer || '-').toUpperCase()
  };

  let result = template;
  for (const [key, val] of Object.entries(data)) {
    result = result.replaceAll(key, val);
  }

  // If custom QR is generated and differs, replace image src
  if (qrImage) {
    result = result.replace(/src="data:image\/png;base64,[^"]+" alt="QR Code"/, `src="${qrImage}" alt="QR Code"`);
  }

  // Always use the official Ashoka lion emblem with background cutout
  if (customLogo) {
    // Keep official emblem on government RC card
  }

  return result;
}
