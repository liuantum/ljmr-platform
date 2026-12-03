/**
 * PeriOne Vahan Multi-API Integration & Auto-Verification Engine
 *
 * Implements:
 * - 9 configurable PeriOne endpoints (RC by number, RC by chassis, DL verify,
 *   e-Challan, GST, FASTag by vehicle, FASTag by tag, Toll details, new-request)
 * - Per-day call limit & cost counter
 * - Auto-fill by registration number or chassis number + DL lookup
 * - Field-by-field verification diff (match ✓, mismatch ✗, missing)
 * - Auto-approval when 100% matched (admin setting)
 * - One-click "Accept Vahan values"
 * - Scheduled weekly re-verification with notification on renewals or new challans
 * - Audit storage of raw provider responses
 */

import { pool } from './db.js';
import { decryptIntegrationSecret } from './integration-secrets.js';
import { notifyCustomer } from './notify.js';

/** Default PeriOne lookup rows and the PeriOne / payment gateway settings rows (same values as migrations 014, 015, 023–025). A database that was created
 *  without them (for example from a schema-only copy) breaks the PeriOne settings page and lookups, so they
 *  are recreated when missing. Existing rows and admin changes are never overwritten. */
const PERIONE_DEFAULT_ROWS_SQL: string[] = [
  "INSERT INTO integration_configs(service_key,display_name,param_name) VALUES ('vehicle_by_number','PeriOne Vahan','vehiclenumber'), ('payment_gateway','Payment Gateway','') ON CONFLICT(service_key) DO NOTHING",
  "INSERT INTO perione_api_configs (api_key, display_name, endpoint_path, http_method, param_name, param_location, field_map) VALUES\n  ('vehicledetailsbynumber', 'RC by Vehicle Number', 'vehicledetailsbynumber', 'POST', 'vehicle_number', 'body', '{\"owner_name\": \"rcOwnerName\", \"vehicle_class\": \"rcVhClassDesc\", \"fuel_type\": \"rcFuelDesc\", \"emission_norm\": \"rcNormsDesc\", \"registration_date\": \"rcRegnDt\", \"fitness_valid_until\": \"rcFitUpto\", \"insurance_valid_until\": \"rcInsuranceUpto\", \"tax_valid_until\": \"rcTaxUpto\", \"pucc_valid_until\": \"rcPuccUpto\"}'::jsonb),\n  ('vehicledetailsbychasisnumber', 'RC by Chassis Number', 'vehicledetailsbychasisnumber', 'POST', 'chassis_number', 'body', '{\"owner_name\": \"rcOwnerName\", \"vehicle_number\": \"rcRegnNo\", \"vehicle_class\": \"rcVhClassDesc\", \"fuel_type\": \"rcFuelDesc\", \"registration_date\": \"rcRegnDt\", \"fitness_valid_until\": \"rcFitUpto\", \"insurance_valid_until\": \"rcInsuranceUpto\", \"tax_valid_until\": \"rcTaxUpto\", \"pucc_valid_until\": \"rcPuccUpto\"}'::jsonb),\n  ('vahan_dl', 'Driving Licence Verify', 'vahan/dl', 'POST', 'dl_no', 'body', '{\"dl_number\": \"dl_number\", \"holder_name\": \"name\", \"lmv_mcmg_valid_until\": \"nt_validity_to\", \"transport_valid_until\": \"tr_validity_to\"}'::jsonb),\n  ('echallan', 'e-Challan / Fines', 'vahan/echallan', 'POST', 'vehicle_number', 'body', '{\"challan_number\": \"challan_number\", \"amount\": \"amount\", \"status\": \"status\", \"offence\": \"offence\", \"issued_on\": \"issued_on\", \"due_on\": \"due_on\", \"issuing_authority\": \"issuing_authority\"}'::jsonb),\n  ('getgst', 'GST Details', 'vahan/getgst', 'POST', 'gstin', 'body', '{\"trade_name\": \"tradeNam\", \"legal_name\": \"lgnm\", \"status\": \"sts\"}'::jsonb),\n  ('fastagByVehicle', 'FASTag by Vehicle', 'Fastag/vehno', 'POST', 'vehicleno', 'body', '{\"tag_id\": \"tagId\", \"bank\": \"bankName\", \"status\": \"status\"}'::jsonb),\n  ('fastagByVehicleOrTag', 'FASTag by Vehicle or Tag', 'Fastag/VehORtagid', 'POST', 'search_val', 'body', '{\"tag_id\": \"tagId\", \"balance\": \"balance\", \"status\": \"status\"}'::jsonb),\n  ('tollDetails', 'Toll Transaction Details', 'toll-details', 'POST', 'vehicle_number', 'body', '{\"toll_name\": \"tollName\", \"amount\": \"amount\", \"timestamp\": \"readerTime\"}'::jsonb),\n  ('newRequest', 'General / Other Vahan Lookup', 'new-request', 'POST', 'query', 'body', '{}'::jsonb)\nON CONFLICT (api_key) DO NOTHING;",
  "UPDATE perione_api_configs SET field_map = '{\"vehicle_number\": \"rcRegnNo\", \"insurance_policy_no\": \"rcInsurancePolicyNo\", \"financer\": \"rcFinancer\", \"hypothecated\": \"rcFinancer\", \"vehicle_status\": \"rcStatus\", \"unladen_weight\": \"rcUnldWt\", \"manufacturer_month_year\": \"rcManuMonthYr\", \"seat_capacity\": \"rcSeatCap\", \"insurance_valid_until\": \"rcInsuranceUpto\", \"insurance_company\": \"rcInsuranceComp\", \"sale_amount\": \"rcSaleAmt\", \"present_address\": \"rcPresentAddress\", \"body_type_desc\": \"rcBodyTypeDesc\", \"tax_valid_until\": \"rcTaxUpto\", \"tax_valid_until_text\": \"rcTaxUpto\", \"purchase_date\": \"rcPurchaseDt\", \"fuel_type\": \"rcFuelDesc\", \"registering_authority\": \"rcRegisteredAt\", \"permanent_address\": \"rcPermanentAddress\", \"pucc_valid_until\": \"rcPuccUpto\", \"maker_desc\": \"rcMakerDesc\", \"registration_date\": \"rcRegnDt\", \"color\": \"rcColor\", \"maker_model\": \"rcMakerModel\", \"vehicle_class\": \"rcVhClassDesc\", \"vehicle_type\": \"rcVhType\", \"fitness_valid_until\": \"rcFitUpto\", \"cylinder_count\": \"rcNoCyl\", \"wheelbase\": \"rcWheelbase\"}'::jsonb WHERE api_key = 'vehicledetailsbynumber' AND NOT (field_map ? 'maker_model')",
  "UPDATE perione_api_configs SET field_map = '{\"vehicle_number\": \"rcRegnNo\", \"insurance_policy_no\": \"rcInsurancePolicyNo\", \"financer\": \"rcFinancer\", \"hypothecated\": \"rcFinancer\", \"vehicle_status\": \"rcStatus\", \"unladen_weight\": \"rcUnldWt\", \"manufacturer_month_year\": \"rcManuMonthYr\", \"seat_capacity\": \"rcSeatCap\", \"insurance_valid_until\": \"rcInsuranceUpto\", \"insurance_company\": \"rcInsuranceComp\", \"sale_amount\": \"rcSaleAmt\", \"present_address\": \"rcPresentAddress\", \"body_type_desc\": \"rcBodyTypeDesc\", \"tax_valid_until\": \"rcTaxUpto\", \"tax_valid_until_text\": \"rcTaxUpto\", \"purchase_date\": \"rcPurchaseDt\", \"fuel_type\": \"rcFuelDesc\", \"registering_authority\": \"rcRegisteredAt\", \"permanent_address\": \"rcPermanentAddress\", \"pucc_valid_until\": \"rcPuccUpto\", \"maker_desc\": \"rcMakerDesc\", \"registration_date\": \"rcRegnDt\", \"color\": \"rcColor\", \"maker_model\": \"rcMakerModel\", \"vehicle_class\": \"rcVhClassDesc\", \"vehicle_type\": \"rcVhType\", \"fitness_valid_until\": \"rcFitUpto\", \"cylinder_count\": \"rcNoCyl\", \"wheelbase\": \"rcWheelbase\"}'::jsonb WHERE api_key = 'vehicledetailsbychasisnumber' AND NOT (field_map ? 'maker_model')",
  "UPDATE perione_api_configs SET endpoint_path = 'vahan/vehicleno', display_name = 'Vehicle details by number'\n WHERE api_key = 'vehicledetailsbynumber' AND endpoint_path IN ('vehicledetailsbynumber', '')",
  "UPDATE perione_api_configs SET endpoint_path = 'vahan/chassisno', display_name = 'Vehicle details by chassis number'\n WHERE api_key = 'vehicledetailsbychasisnumber' AND endpoint_path IN ('vehicledetailsbychasisnumber', '')",
  "UPDATE perione_api_configs SET endpoint_path = 'vahan/getGST' WHERE api_key = 'getgst' AND endpoint_path IN ('vahan/getgst', '')",
  "UPDATE perione_api_configs SET endpoint_path = 'vahan/vehno' WHERE api_key = 'fastagByVehicle' AND endpoint_path IN ('Fastag/vehno', '')",
  "UPDATE perione_api_configs SET endpoint_path = 'vahan/tag' WHERE api_key = 'fastagByVehicleOrTag' AND endpoint_path IN ('Fastag/VehORtagid', '')",
  "UPDATE perione_api_configs SET endpoint_path = 'vahan/toll' WHERE api_key = 'tollDetails' AND endpoint_path IN ('toll-details', '')",
  "UPDATE perione_api_configs p SET\n  enabled = p.enabled OR i.enabled,\n  param_name = COALESCE(NULLIF(i.param_name, ''), p.param_name)\nFROM integration_configs i\nWHERE i.service_key = 'vehicle_by_number' AND p.api_key = 'vehicledetailsbynumber'",
  "UPDATE perione_api_configs p SET\n  enabled = p.enabled OR i.challan_enabled,\n  param_name = COALESCE(NULLIF(i.challan_param_name, ''), p.param_name)\nFROM integration_configs i\nWHERE i.service_key = 'vehicle_by_number' AND p.api_key = 'echallan'",
  "UPDATE integration_configs SET endpoint_path = 'vahan/vehicleno'\n WHERE service_key = 'vehicle_by_number' AND endpoint_path IN ('/vahan/vehicleno', '')",
  "UPDATE perione_api_configs SET param_name = 'vehiclenumber'\n WHERE api_key IN ('vehicledetailsbynumber', 'echallan') AND param_name IN ('vehicle_number', '')",
  "UPDATE integration_configs SET param_name = 'vehiclenumber'\n WHERE service_key = 'vehicle_by_number' AND param_name IN ('vehicle_number', '')",
  "UPDATE integration_configs SET challan_param_name = 'vehiclenumber'\n WHERE service_key = 'vehicle_by_number' AND challan_param_name IN ('vehicle_number', '')",
  "UPDATE perione_api_configs SET param_name = 'dlnumber' WHERE api_key = 'vahan_dl' AND param_name IN ('dl_no', '')",
];
let perioneRowsReady: Promise<void> | null = null;
export function ensurePerioneConfigs(): Promise<void> {
  perioneRowsReady ??= (async () => {
    const { rows } = await pool.query(`SELECT
        (SELECT COUNT(*)::int FROM perione_api_configs WHERE api_key IN ('vehicledetailsbynumber','vehicledetailsbychasisnumber','vahan_dl','echallan','getgst','fastagByVehicle','fastagByVehicleOrTag','tollDetails')) AS lookups,
        (SELECT COUNT(*)::int FROM integration_configs WHERE service_key IN ('vehicle_by_number','payment_gateway')) AS integrations`);
    if (rows[0]?.lookups === 8 && rows[0]?.integrations === 2) return;
    const client = await pool.connect();
    try {
      await client.query('BEGIN');
      for (const sql of PERIONE_DEFAULT_ROWS_SQL) await client.query(sql);
      await client.query('COMMIT');
    } catch (error) {
      await client.query('ROLLBACK');
      throw error;
    } finally {
      client.release();
    }
  })().catch(error => {
    perioneRowsReady = null;
    throw error;
  });
  return perioneRowsReady;
}

export interface PeriOneApiConfig {
  api_key: string;
  display_name: string;
  enabled: boolean;
  endpoint_path: string;
  http_method: 'GET' | 'POST';
  param_name: string;
  param_location: 'query' | 'body';
  request_params: Record<string, unknown>;
  response_root: string;
  field_map: Record<string, string>;
  daily_limit: number;
  calls_today: number;
  cost_per_call: number;
  timeout_ms: number;
  last_call_at: string | null;
}

export interface VerificationDiffItem {
  field: string;
  label: string;
  enteredValue: string;
  vahanValue: string;
  status: 'match' | 'mismatch' | 'missing_in_vahan' | 'missing_in_entry';
}

export interface VerificationResult {
  status: 'verified' | 'mismatched' | 'unverified';
  checkedAt: string;
  diff: VerificationDiffItem[];
  mismatchesCount: number;
  matchesCount: number;
  rawResponse?: any;
}

/**
 * The 27 registration-certificate fields PeriOne Vahan returns, as JMR vehicle columns (plus the owner name,
 * which PeriOne sends as rcOwnerName). These are the only vehicle details JMR keeps from Vahan.
 */
export const RC_FIELDS: Record<string, { path: string; label: string }> = {
  vehicle_number: { path: 'rcRegnNo', label: 'Registration number' },
  owner_name: { path: 'rcOwnerName', label: 'Owner name' },
  registration_date: { path: 'rcRegnDt', label: 'Registration date' },
  registering_authority: { path: 'rcRegisteredAt', label: 'Registered at' },
  vehicle_status: { path: 'rcStatus', label: 'RC status' },
  vehicle_class: { path: 'rcVhClassDesc', label: 'Vehicle class' },
  vehicle_type: { path: 'rcVhType', label: 'Vehicle type' },
  maker_desc: { path: 'rcMakerDesc', label: 'Maker' },
  maker_model: { path: 'rcMakerModel', label: 'Model' },
  body_type_desc: { path: 'rcBodyTypeDesc', label: 'Body type' },
  fuel_type: { path: 'rcFuelDesc', label: 'Fuel' },
  color: { path: 'rcColor', label: 'Colour' },
  manufacturer_month_year: { path: 'rcManuMonthYr', label: 'Manufactured (month/year)' },
  seat_capacity: { path: 'rcSeatCap', label: 'Seating capacity' },
  unladen_weight: { path: 'rcUnldWt', label: 'Unladen weight (kg)' },
  cylinder_count: { path: 'rcNoCyl', label: 'Cylinders' },
  wheelbase: { path: 'rcWheelbase', label: 'Wheelbase' },
  purchase_date: { path: 'rcPurchaseDt', label: 'Purchase date' },
  sale_amount: { path: 'rcSaleAmt', label: 'Sale amount' },
  financer: { path: 'rcFinancer', label: 'Financer' },
  insurance_company: { path: 'rcInsuranceComp', label: 'Insurance company' },
  insurance_policy_no: { path: 'rcInsurancePolicyNo', label: 'Insurance policy number' },
  insurance_valid_until: { path: 'rcInsuranceUpto', label: 'Insurance valid until' },
  fitness_valid_until: { path: 'rcFitUpto', label: 'Fitness valid until' },
  pucc_valid_until: { path: 'rcPuccUpto', label: 'PUC valid until' },
  tax_valid_until: { path: 'rcTaxUpto', label: 'Road tax valid until' },
  present_address: { path: 'rcPresentAddress', label: 'Present address' },
  permanent_address: { path: 'rcPermanentAddress', label: 'Permanent address' },
};
const RC_DATE_FIELDS = new Set(['registration_date', 'purchase_date', 'insurance_valid_until', 'fitness_valid_until', 'pucc_valid_until', 'tax_valid_until']);
const RC_NUMBER_FIELDS = new Set(['seat_capacity', 'unladen_weight', 'cylinder_count', 'wheelbase', 'sale_amount']);
const RC_INTEGER_FIELDS = new Set(['seat_capacity', 'cylinder_count']);
const RC_API_KEYS = new Set(['vehicledetailsbynumber', 'vehicledetailsbychasisnumber']);

/** Labels for the Vahan verification diff: the RC fields only. */
const FIELD_LABELS: Record<string, string> = Object.fromEntries(Object.entries(RC_FIELDS).map(([k, v]) => [k, v.label]));

const MONTH_MAP: Record<string, string> = {
  jan: '01', feb: '02', mar: '03', apr: '04', may: '05', jun: '06',
  jul: '07', aug: '08', sep: '09', oct: '10', nov: '11', dec: '12'
};

export function normalizeDateStr(val: any): string | null {
  if (!val) return null;
  const s = String(val).trim();
  if (!s || /^(ltt|life ?time|n\/a|na|null|none)$/i.test(s)) return null;

  // DD-Mon-YYYY or DD-MM-YYYY
  const dmyMatch = s.match(/^(\d{1,2})[-/ ]([A-Za-z]{3}|\d{1,2})[-/ ](\d{4})$/);
  if (dmyMatch) {
    const day = dmyMatch[1].padStart(2, '0');
    const monthPart = dmyMatch[2].toLowerCase();
    const month = MONTH_MAP[monthPart] || monthPart.padStart(2, '0');
    const year = dmyMatch[3];
    return `${year}-${month}-${day}`;
  }

  // YYYY-MM-DD
  const ymdMatch = s.match(/^(\d{4})[-/ ](\d{1,2})[-/ ](\d{1,2})/);
  if (ymdMatch) {
    return `${ymdMatch[1]}-${ymdMatch[2].padStart(2, '0')}-${ymdMatch[3].padStart(2, '0')}`;
  }

  const d = new Date(s);
  if (isNaN(d.getTime())) return null;
  const year = d.getFullYear();
  const month = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  return `${year}-${month}-${day}`;
}

/** Finds the RC record inside a PeriOne response, however deeply it is wrapped (data / result / response ...). */
export function locateRcRecord(value: any, depth = 0): Record<string, any> | null {
  if (!value || typeof value !== 'object' || depth > 6) return null;
  if (!Array.isArray(value) && value.rcRegnNo !== undefined) return value;
  for (const child of Array.isArray(value) ? value : Object.values(value)) {
    const found = locateRcRecord(child, depth + 1);
    if (found) return found;
  }
  return null;
}

/**
 * Maps a PeriOne RC response to JMR vehicle columns: the 27 RC fields plus owner name.
 * Dates such as "03-Jun-2027" become 2027-06-03 (no time-zone shift), "LTT" road tax becomes lifetime tax,
 * numbers lose their ".0", and addresses Vahan masks as "*****" are left out.
 */
export function mapRcRecord(raw: any): Record<string, any> {
  const rc = locateRcRecord(raw);
  if (!rc) return {};
  const out: Record<string, any> = {};
  for (const [field, { path }] of Object.entries(RC_FIELDS)) {
    const value = rc[path];
    if (value === undefined || value === null) continue;
    const text = String(value).trim();
    if (!text || /^\*+$/.test(text) || /^(null|undefined)$/i.test(text)) continue;
    if (field === 'tax_valid_until') {
      if (/^(ltt|life ?time|otp|one time)$/i.test(text)) {
        out.tax_valid_until = null;
        out.tax_valid_until_text = 'LTT';
      } else {
        out.tax_valid_until = normalizeDateStr(text);
        out.tax_valid_until_text = out.tax_valid_until ? '' : text;
      }
    } else if (RC_DATE_FIELDS.has(field)) {
      const date = normalizeDateStr(text);
      if (date) out[field] = date;
    } else if (RC_NUMBER_FIELDS.has(field)) {
      const n = Number(text.replace(/[^0-9.-]/g, ''));
      if (Number.isFinite(n)) out[field] = RC_INTEGER_FIELDS.has(field) ? Math.round(n) : n;
    } else {
      out[field] = field === 'vehicle_number' ? text.toUpperCase().replace(/\s+/g, '') : text;
    }
  }
  // Permit validity: PeriOne is adding these to the RC reply. Accept the likely key names; the first date found wins.
  for (const [field, paths] of Object.entries(PERMIT_PATHS)) {
    for (const path of paths) {
      const date = normalizeDateStr(rc[path]);
      if (date) { out[field] = date; break; }
    }
  }
  return out;
}

/** RC keys that may carry the state permit and the national (all-India) permit validity. */
export const PERMIT_PATHS: Record<'permit_valid_until' | 'national_permit_valid_until', string[]> = {
  permit_valid_until: ['rcPermitValidUpto', 'rcPermitValidUpTo', 'rcPermitUpto', 'rcStatePermitUpto', 'rcStatePermitValidUpto', 'statePermitValidUpto', 'permitValidUpto'],
  national_permit_valid_until: ['rcNpUpto', 'rcNpValidUpto', 'rcNationalPermitUpto', 'rcNationalPermitValidUpto', 'nationalPermitValidUpto', 'npValidUpto'],
};

/**
 * Maps a PeriOne driving-licence reply to JMR fields. Seen shape:
 * {"response":[{"response":{"drivingLicenseNumber","nonTransportValidity":"2039-12-19","transportValidity":null,
 *  "currentLicenseStatus","licenseType","classOfVehicleDetails","dlIssueDate",...}}]}. Name, date of birth,
 * address and photo come masked ("****") and are left out.
 */
export function mapDlRecord(raw: any): Record<string, any> {
  const find = (value: any, depth = 0): Record<string, any> | null => {
    if (!value || typeof value !== 'object' || depth > 6) return null;
    if (!Array.isArray(value) && value.drivingLicenseNumber !== undefined) return value;
    for (const child of Array.isArray(value) ? value : Object.values(value)) {
      const found = find(child, depth + 1);
      if (found) return found;
    }
    return null;
  };
  const dl = find(raw);
  if (!dl) return {};
  const text = (key: string) => {
    const v = dl[key];
    if (v === undefined || v === null) return '';
    const t = String(v).trim();
    return !t || /^\*+$/.test(t) || /^(null|undefined)$/i.test(t) ? '' : t;
  };
  const out: Record<string, any> = {};
  const number = text('drivingLicenseNumber').toUpperCase().replace(/\s+/g, '');
  if (number) out.driving_license = number;
  // Non-transport validity covers motorcycle (MCWG) and car (LMV) driving; transport validity is the TRANS endorsement.
  const nonTransport = normalizeDateStr(text('nonTransportValidity'));
  if (nonTransport) out.lmv_mcmg_valid_until = nonTransport;
  const transport = normalizeDateStr(text('transportValidity'));
  if (transport) out.transport_valid_until = transport;
  if (text('currentLicenseStatus')) out.licence_status = text('currentLicenseStatus');
  if (text('licenseType')) out.licence_type = text('licenseType');
  if (text('classOfVehicleDetails')) out.licence_classes = text('classOfVehicleDetails');
  const issued = normalizeDateStr(text('dlIssueDate'));
  if (issued) out.licence_issue_date = issued;
  return out;
}

/** True when an RC record from Vahan is for this registration number (spaces and case ignored). */
export function rcMatchesVehicle(rc: Record<string, any>, vehicleNumber: string): boolean {
  const norm = (v: any) => String(v ?? '').toUpperCase().replace(/[^A-Z0-9]/g, '');
  return Boolean(rc.vehicle_number) && norm(rc.vehicle_number) === norm(vehicleNumber);
}

function resolveDotPath(obj: any, pathStr: string): any {
  if (!obj || !pathStr) return undefined;
  return pathStr.split('.').filter(Boolean).reduce((x, k) => (x == null ? undefined : x[k]), obj);
}

function cleanStringVal(val: any): string {
  if (val == null) return '';
  return String(val).trim().toUpperCase();
}

/**
 * Loads the shared base URL and credentials for PeriOne from integration_configs.
 */
export async function getPeriOneBaseConfig(): Promise<{
  baseUrl: string;
  headers: Record<string, string>;
  isConfigured: boolean;
}> {
  const { rows } = await pool.query(
    "SELECT base_url, headers_ciphertext FROM integration_configs WHERE service_key = 'vehicle_by_number'"
  );
  const cfg = rows[0];
  if (!cfg || !cfg.base_url) {
    return { baseUrl: '', headers: {}, isConfigured: false };
  }

  let headers: Record<string, string> = { Accept: 'application/json' };
  if (cfg.headers_ciphertext) {
    try {
      const decrypted = JSON.parse(decryptIntegrationSecret(cfg.headers_ciphertext));
      Object.assign(headers, decrypted);
    } catch (e) {
      console.warn('Failed to decrypt PeriOne headers:', e);
    }
  }

  const hasCredentials = Boolean(
    headers.client_id ||
      headers['X-Client-Id'] ||
      headers.client_secret ||
      headers['X-Client-Secret']
  );

  return {
    baseUrl: cfg.base_url.replace(/\/+$/, ''),
    headers,
    isConfigured: hasCredentials && Boolean(cfg.base_url),
  };
}

/**
 * Executes a PeriOne API call by its api_key with quota tracking and cost accumulation.
 */
export async function callPeriOneApi(
  apiKey: string,
  paramValue: string,
  extraParams: Record<string, unknown> = {},
  options: { allowDisabled?: boolean } = {}
): Promise<{ raw: any; mapped: Record<string, any>; status: number }> {
  await ensurePerioneConfigs();
  const { baseUrl, headers, isConfigured } = await getPeriOneBaseConfig();
  if (!isConfigured) {
    throw new Error('PeriOne integration is not configured with official URL and credentials.');
  }

  const { rows } = await pool.query(
    "SELECT * FROM perione_api_configs WHERE api_key = $1",
    [apiKey]
  );
  const api = rows[0];
  if (!api || (!api.enabled && !options.allowDisabled)) {
    throw new Error(`The PeriOne lookup "${api?.display_name || apiKey}" is switched off. Turn it on under Settings > Integrations > PeriOne.`);
  }

  // Daily quota check
  const today = new Date().toISOString().slice(0, 10);
  if (api.last_counter_reset !== today) {
    await pool.query(
      "UPDATE perione_api_configs SET calls_today = 0, last_counter_reset = $1 WHERE api_key = $2",
      [today, apiKey]
    );
    api.calls_today = 0;
  }

  if (api.daily_limit > 0 && api.calls_today >= api.daily_limit) {
    throw new Error(`Daily call limit (${api.daily_limit}) reached for PeriOne API [${api.display_name}].`);
  }

  const url = new URL(api.endpoint_path.replace(/^\/+/, ''), `${baseUrl}/`);
  // The saved credentials must only ever go to the configured PeriOne host.
  if (url.origin !== new URL(baseUrl).origin) {
    throw new Error(`PeriOne API [${api.display_name}] path must be relative to the configured PeriOne base URL.`);
  }
  const reqBody: Record<string, unknown> = {
    ...(api.request_params || {}),
    ...extraParams,
    [api.param_name || 'vehicle_number']: paramValue,
  };

  // PeriOne identifies the account by its registered email as well as the client ID and secret.
  // Sent as a header and in the query string, never in the body: PeriOne accepts only the lookup field(s) there.
  const email = String(headers.email || headers['X-Client-Email'] || '').trim();
  const reqHeaders: Record<string, string> = {};
  for (const [k, v] of Object.entries(headers)) if (k !== 'X-Client-Email') reqHeaders[k] = String(v);
  if (email) {
    reqHeaders.email = email;
    url.searchParams.set('email', email);
  }
  if (api.http_method === 'POST' && api.param_location === 'body') {
    reqHeaders['Content-Type'] = 'application/json';
  }

  if (api.http_method === 'GET' || api.param_location === 'query') {
    for (const [k, v] of Object.entries(reqBody)) {
      url.searchParams.set(k, typeof v === 'string' ? v : JSON.stringify(v));
    }
  }

  const timeoutMs = api.timeout_ms || 15000;
  let response: globalThis.Response;

  try {
    response = await fetch(url, {
      method: api.http_method,
      headers: reqHeaders,
      signal: AbortSignal.timeout(timeoutMs),
      body: api.http_method === 'POST' && api.param_location === 'body' ? JSON.stringify(reqBody) : undefined,
    });
  } catch (err: any) {
    throw new Error(`PeriOne network call failed (${err.name === 'TimeoutError' ? 'Timeout' : err.message})`);
  }

  // Increment call counters
  await pool.query(
    `UPDATE perione_api_configs
     SET calls_today = calls_today + 1, last_call_at = NOW()
     WHERE api_key = $1`,
    [apiKey]
  );

  if (!response.ok) {
    const errText = await response.text();
    const hint = response.status === 401 || response.status === 403 ? ' Check the Client ID and Client secret.'
      : response.status === 404 ? ` Check the path "${api.endpoint_path}".`
      : response.status === 400 || response.status === 422 ? ` Check the input field name "${api.param_name}".` : '';
    throw new Error(`PeriOne returned HTTP ${response.status}: ${errText.slice(0, 200)}${hint}`);
  }

  let raw: any;
  try {
    raw = await response.json();
  } catch {
    throw new Error('PeriOne returned invalid JSON response.');
  }

  // PeriOne reports some failures inside an HTTP 200 reply ("code": "400", "responseStatus": "FAILED").
  // Seen shapes: {"code":"400",...}, {"response":[{"responseStatus":"FAILED","message":...}]},
  // and {"status":200,"data":{"error":"true","code":"400 BAD_REQUEST","message":"vehiclenumber:is mandatory field."}}.
  const first = Array.isArray(raw?.response) ? raw.response[0] : undefined;
  const data = raw?.data && typeof raw.data === 'object' && !Array.isArray(raw.data) ? raw.data : undefined;
  const okCode = (code: unknown) => code === undefined || code === null || /^(200|0)\b/.test(String(code).trim());
  const failed = !okCode(raw?.code) || !okCode(data?.code)
    || String(data?.error ?? raw?.error ?? '').toLowerCase() === 'true' || data?.error === true || raw?.error === true
    || (first && typeof first.responseStatus === 'string' && first.responseStatus.toUpperCase() !== 'SUCCESS');
  if (failed) {
    const rawReason = first?.message ?? data?.message ?? raw?.message ?? first?.responseStatus ?? data?.code ?? raw?.code;
    const reason = typeof rawReason === 'object' && rawReason !== null ? JSON.stringify(rawReason) : String(rawReason || 'Request rejected');
    const hint = /mandatory|required|missing/i.test(reason) ? ` (check the input field name; it is "${api.param_name}" now)` : '';
    throw new Error(`PeriOne could not complete the lookup: ${reason}${hint}`);
  }

  // Root unwrapping
  let root = raw;
  if (api.response_root) {
    root = resolveDotPath(raw, api.response_root) ?? raw;
  }

  // Extract mapped fields
  const fieldMap: Record<string, string> = api.field_map || {};
  const mapped: Record<string, any> = {};

  for (const [targetField, dotPath] of Object.entries(fieldMap)) {
    const val = resolveDotPath(root, String(dotPath));
    if (val !== undefined && val !== null) {
      if (targetField.endsWith('_date') || targetField.endsWith('_until')) {
        mapped[targetField] = normalizeDateStr(val);
      } else {
        mapped[targetField] = val;
      }
    }
  }

  // RC lookups: the shared mapper finds the RC record wherever it is nested and maps all 27 fields
  // correctly; the configurable field map only fills anything it does not cover.
  if (RC_API_KEYS.has(apiKey)) Object.assign(mapped, mapRcRecord(raw));
  // Licence lookups: the licence mapper replaces the old seeded field map, whose names PeriOne does not use.
  if (apiKey === 'vahan_dl') return { raw, mapped: mapDlRecord(raw), status: 200 };

  return { raw, mapped, status: 200 };
}

/**
 * Computes a field-by-field verification diff comparing user input against PeriOne data.
 */
export function computeVerificationDiff(
  enteredData: Record<string, any>,
  vahanData: Record<string, any>
): VerificationDiffItem[] {
  const diffItems: VerificationDiffItem[] = [];

  for (const [field, label] of Object.entries(FIELD_LABELS)) {
    let enteredVal = enteredData[field];
    let vahanVal = vahanData[field];

    if (field.endsWith('_date') || field.endsWith('_until')) {
      enteredVal = normalizeDateStr(enteredVal) || '';
      vahanVal = normalizeDateStr(vahanVal) || '';
    } else if (RC_NUMBER_FIELDS.has(field)) {
      // "10210.00" in the database and "10210" from Vahan are the same number.
      const num = (v: any) => (v === null || v === undefined || String(v).trim() === '' ? '' : String(Number(String(v).replace(/[^0-9.-]/g, ''))));
      enteredVal = num(enteredVal);
      vahanVal = num(vahanVal);
    } else {
      enteredVal = cleanStringVal(enteredVal);
      vahanVal = cleanStringVal(vahanVal);
    }

    let status: VerificationDiffItem['status'] = 'match';
    if (!vahanVal && !enteredVal) {
      continue; // Skip fields not present in either
    } else if (!vahanVal && enteredVal) {
      status = 'missing_in_vahan';
    } else if (vahanVal && !enteredVal) {
      status = 'missing_in_entry';
    } else if (enteredVal !== vahanVal) {
      status = 'mismatch';
    }

    diffItems.push({
      field,
      label,
      enteredValue: String(enteredData[field] ?? ''),
      vahanValue: String(vahanData[field] ?? ''),
      status,
    });
  }

  return diffItems;
}

/**
 * Approves a pending vehicle automatically once both are true: it matched Vahan (PeriOne verified) and its
 * registration fee is paid or not required. Runs after a verification and after a payment, whichever comes last.
 * Admins can switch this off in Settings > Automation ("auto-approve matching Vahan"); it is on unless set to false.
 * Returns true when the vehicle was approved by this call.
 */
export async function autoApproveIfReady(vehicleId: string | number): Promise<boolean> {
  const setting = (await pool.query("SELECT value FROM settings WHERE key = 'auto_approve_matching_vahan'")).rows[0]?.value;
  if (setting === false || setting === 'false') return false;
  const { rows } = await pool.query(
    `UPDATE vehicles SET approval_status = 'approved', updated_at = NOW()
     WHERE id = $1 AND deleted_at IS NULL AND approval_status = 'pending' AND perione_status = 'verified'
       AND registration_fee_status IN ('paid', 'not_required')
     RETURNING id, vehicle_number, customer_id`,
    [vehicleId]);
  const v = rows[0];
  if (!v) return false;
  await pool.query(
    "INSERT INTO activity_logs (account_id, action, description) VALUES (NULL, 'vehicle_auto_approved', $1)",
    [`Auto-approved ${v.vehicle_number}: matched Vahan and registration fee settled`]).catch(() => undefined);
  if (v.customer_id) {
    await notifyCustomer(v.customer_id, 'Vehicle approved',
      `${v.vehicle_number} matched Vahan and is approved. Your JMR downloads are ready.`,
      { type: 'vehicle', vehicle_id: String(v.id) });
  }
  return true;
}

/**
 * Verifies a submitted vehicle against PeriOne Vahan.
 * Updates perione_status, perione_verified_at, perione_diff and auto-approves if configured.
 */
export async function verifyVehicleWithVahan(
  vehicleId: string | number,
  userId?: string | number
): Promise<VerificationResult> {
  const { rows } = await pool.query(
    "SELECT * FROM vehicles WHERE id = $1",
    [vehicleId]
  );
  const vehicle = rows[0];
  if (!vehicle) throw new Error('Vehicle not found.');

  let vahanMapped: Record<string, any> = {};
  let rawResponse: any = null;

  try {
    const callResult = await callPeriOneApi('vehicledetailsbynumber', vehicle.vehicle_number);
    rawResponse = callResult.raw;
    vahanMapped = callResult.mapped;
  } catch (err: any) {
    console.warn(`PeriOne verification lookup failed for ${vehicle.vehicle_number}:`, err.message);
    // Mark as unverified on failure
    await pool.query(
      "UPDATE vehicles SET perione_status = 'unverified', vahan_checked_at = NOW() WHERE id = $1",
      [vehicleId]
    );
    return {
      status: 'unverified',
      checkedAt: new Date().toISOString(),
      diff: [],
      mismatchesCount: 0,
      matchesCount: 0,
    };
  }

  if (vahanMapped.vehicle_number && !rcMatchesVehicle(vahanMapped, vehicle.vehicle_number)) {
    console.warn(`PeriOne returned RC ${vahanMapped.vehicle_number} for ${vehicle.vehicle_number}; not used.`);
    await pool.query("UPDATE vehicles SET perione_status = 'unverified', vahan_checked_at = NOW() WHERE id = $1", [vehicleId]);
    return { status: 'unverified', checkedAt: new Date().toISOString(), diff: [], mismatchesCount: 0, matchesCount: 0 };
  }
  const diff = computeVerificationDiff(vehicle, vahanMapped);
  const mismatchesCount = diff.filter(d => d.status === 'mismatch').length;
  const matchesCount = diff.filter(d => d.status === 'match').length;
  const finalStatus: VerificationResult['status'] = mismatchesCount === 0 && matchesCount > 0 ? 'verified' : 'mismatched';

  await pool.query(
    `UPDATE vehicles
     SET perione_status = $1,
         perione_verified_at = NOW(),
         vahan_checked_at = NOW(),
         perione_diff = $2::jsonb,
         vahan_data = $3::jsonb
     WHERE id = $4`,
    [finalStatus, JSON.stringify(diff), JSON.stringify(rawResponse), vehicleId]
  );
  // Matched Vahan: approve now if the registration fee is already paid (or not required).
  if (finalStatus === 'verified') await autoApproveIfReady(vehicleId);

  return {
    status: finalStatus,
    checkedAt: new Date().toISOString(),
    diff,
    mismatchesCount,
    matchesCount,
    rawResponse,
  };
}

/**
 * Re-checks approved vehicles against Vahan, oldest check first, so renewed insurance, fitness, tax and PUC
 * dates update by themselves. The scheduler calls this daily with about a seventh of the fleet, so every
 * vehicle is re-checked roughly once a week without a burst of paid calls.
 * A date only moves forward (a renewal); an earlier or missing date from Vahan never overwrites ours.
 */
export async function runWeeklyReVerification(limit = 20): Promise<{ checkedCount: number; updatedCount: number; notifiedCount: number }> {
  const { isConfigured } = await getPeriOneBaseConfig();
  const api = (await pool.query("SELECT enabled FROM perione_api_configs WHERE api_key = 'vehicledetailsbynumber'")).rows[0];
  if (!isConfigured || !api?.enabled) return { checkedCount: 0, updatedCount: 0, notifiedCount: 0 };
  const { rows: vehicles } = await pool.query(
    `SELECT id, vehicle_number, customer_id, assigned_staff_id, insurance_valid_until, fitness_valid_until, tax_valid_until, pucc_valid_until,
            permit_valid_until, national_permit_valid_until
     FROM vehicles
     WHERE approval_status = 'approved' AND deleted_at IS NULL
     ORDER BY vahan_checked_at ASC NULLS FIRST
     LIMIT $1`,
    [limit]
  );

  let checkedCount = 0;
  let updatedCount = 0;
  let notifiedCount = 0;
  const labels: Record<string, string> = {
    insurance_valid_until: 'Insurance', fitness_valid_until: 'Fitness', tax_valid_until: 'Road tax', pucc_valid_until: 'PUC',
    permit_valid_until: 'State permit', national_permit_valid_until: 'National permit',
  };

  for (const v of vehicles) {
    let mapped: Record<string, any>;
    try {
      mapped = (await callPeriOneApi('vehicledetailsbynumber', v.vehicle_number)).mapped;
    } catch (e) {
      console.warn(`Scheduled verification skipped for ${v.vehicle_number}:`, e instanceof Error ? e.message : e);
      // Stop for today once the daily quota is used up; carry on past one-off failures.
      if (e instanceof Error && /daily call limit/i.test(e.message)) break;
      continue;
    }
    if (!rcMatchesVehicle(mapped, v.vehicle_number)) {
      console.warn(`Scheduled verification: PeriOne returned RC ${mapped.vehicle_number || '(none)'} for ${v.vehicle_number}; skipped.`);
      continue;
    }
    checkedCount++;
    const updateFields: Record<string, string> = {};
    const changes: string[] = [];
    for (const key of Object.keys(labels)) {
      const next = normalizeDateStr(mapped[key]);
      const current = v[key] ? String(v[key]).slice(0, 10) : null;
      if (next && (!current || next > current)) {
        updateFields[key] = next;
        changes.push(`${labels[key]} now valid until ${next}`);
      }
    }
    const keys = Object.keys(updateFields);
    const sets = keys.map((k, i) => `${k} = $${i + 2}`);
    await pool.query(
      `UPDATE vehicles SET ${[...sets, 'vahan_checked_at = NOW()', 'perione_verified_at = NOW()', 'updated_at = NOW()'].join(', ')} WHERE id = $1`,
      [v.id, ...keys.map(k => updateFields[k])]
    );
    if (!keys.length) continue;
    updatedCount++;
    await pool.query(
      "INSERT INTO activity_logs (account_id, action, description) VALUES (NULL, 'vahan_dates_updated', $1)",
      [`${v.vehicle_number}: ${changes.join('; ')}`]
    ).catch(() => undefined);
    const msg = `Vahan shows a renewal for ${v.vehicle_number}: ${changes.join('; ')}.`;
    // notifyCustomer saves this in the customer's inbox.
    if (v.customer_id) {
      await notifyCustomer(v.customer_id, 'Document renewed', msg, { type: 'update', vehicle_id: String(v.id) });
      notifiedCount++;
    }
  }
  return { checkedCount, updatedCount, notifiedCount };
}
