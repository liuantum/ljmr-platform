import 'dotenv/config';
import express, { type NextFunction, type Request, type Response } from 'express';
import cors from 'cors';
import bcrypt from 'bcryptjs';
import nodemailer from 'nodemailer';
import { createHash, createHmac, randomBytes, randomUUID } from 'node:crypto';
import { pool } from './db.js';
import { decryptIntegrationSecret, encryptIntegrationSecret, secretEqualHex } from './integration-secrets.js';
import { createPaymentLink, fetchPaymentLinkStatus, type GatewayConfig } from './payment-links.js';
import { EVENT_ALERT_CHANNELS, eventAlertChannels, notifyCustomer } from './notify.js';
import { defaultBranding, detectLogoMime, loadBranding, sanitizeBranding } from './vehicle-summary.js';
import { buildCompliancePdf, buildTemplatePdf, FIELD_CATALOGUE, FIXED_NOTICE, loadTemplates, SAMPLE_VEHICLE, sanitizeTemplate, TEMPLATE_FIELDS, TEMPLATE_KEYS, type TemplateKey } from './document-templates.js';
import { buildRcFullHtml, type RcTemplateData } from './rc-html-template.js';
import { buildDlFullHtml, type DlTemplateData } from './dl-html-template.js';
import { requestOtp, verifyOtp, normalizeMobile as normalizeMobileOtp } from './otp.js';
import { parseIsoDate, validDateOfBirth, recoveryMatches, checkImage, normalizeId, missingUploads, RENEWAL_UPLOADS, UPLOAD_LABELS, type UploadKind } from './customer-records.js';
import { getAlertSettings, collectPendingAlerts, dispatchAlerts, pruneOldMessageLogs, pickTemplateForThreshold, creditStaffAlert, MONITORED_DOCUMENTS, alertBand, displayDate } from './alerts-engine.js';
import { callPeriOneApi, ensurePerioneConfigs, locateRcRecord, verifyVehicleWithVahan, autoApproveIfReady, runWeeklyReVerification, normalizeDateStr, getPeriOneBaseConfig, mapRcRecord, rcMatchesVehicle } from './perione.js';
import { fetchReportData, generateReportCsv, generateReportPdf, generateComplianceXlsx, type ReportType } from './reports.js';
import { generateReceiptPdf } from './receipt-pdf.js';
import { BHASHSMS_DEFAULTS, BHASHSMS_TEMPLATE_KEYS, TEMPLATE_NAME, bhashsmsParam, bhashsmsRejected, bhashsmsUrl } from './bhashsms.js';
import { asPlacement, cachedMedia, decodeBase64, detectAdMime, forgetMedia, MAX_AD_IMAGE_BYTES, MAX_AD_VIDEO_BYTES, MAX_APP_LOGO_BYTES, readAdFields, sendMedia } from './ads.js';

type Account = { id: string; full_name: string; email: string; role: 'admin' | 'staff' | 'customer'; status: string };
type AuthRequest = Request & { account?: Account };
const app = express();
const port = Number(process.env.PORT || 4000);
const cookieName = process.env.SESSION_COOKIE_NAME || 'jmr_session';
const ttlDays = Number(process.env.SESSION_TTL_DAYS || 14);
const loginAttempts = new Map<string, { count: number; resetAt: number }>();
const publicSubmissions = new Map<string, { count: number; resetAt: number }>();
// CLIENT_ORIGIN may list several origins separated by commas (React site, Flutter web build).
// Outside production any localhost origin is accepted so `flutter run -d chrome` works on its random port.
const allowedOrigins = (process.env.CLIENT_ORIGIN || process.env.PUBLIC_SITE_URL || 'http://localhost:5173').split(',').map(value => value.trim()).filter(Boolean);
app.use(cors({
  origin: (origin, callback) => callback(null, !origin || allowedOrigins.includes(origin) || (typeof origin === 'string' && origin.endsWith('.vercel.app')) || (process.env.NODE_ENV !== 'production' && /^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/.test(origin))),
  credentials: true
}));
app.get('/', (_req, res) => res.json({ status: 'ok', name: 'LJMR API' }));
// Ad uploads can carry a short video (up to 25 MB, sent as base64), so they get a larger body limit.
const jsonBody = express.json({ limit: '8mb' }), adUploadBody = express.json({ limit: '36mb' });
app.use((req, res, next) => (/^\/api\/promotions(\/\d+)?$/.test(req.path) && (req.method === 'POST' || req.method === 'PATCH') ? adUploadBody : jsonBody)(req, res, next));
app.disable('x-powered-by');
// Provider failures (PeriOne, BhashSMS, payment gateways) answer 424 "Failed Dependency", never 502/504:
// Cloudflare replaces a 502/504 from the server with its own error page, which hides the real message.
app.use((_req, res, next) => {
  const status = res.status.bind(res);
  res.status = (code: number) => status(code === 502 || code === 504 ? 424 : code);
  next();
});
// In production requests pass through Coolify's proxy (Traefik) and the web container's nginx.
// Trusting those hops makes req.ip the real visitor address, which the rate limits depend on.
const trustedProxies = Number(process.env.TRUST_PROXY_HOPS ?? (process.env.NODE_ENV === 'production' ? 2 : 0));
if (trustedProxies > 0) app.set('trust proxy', trustedProxies);
app.use((_req, res, next) => {
  res.setHeader('X-Content-Type-Options', 'nosniff');
  res.setHeader('Referrer-Policy', 'strict-origin-when-cross-origin');
  res.setHeader('X-Frame-Options', 'DENY');
  if (process.env.NODE_ENV === 'production') res.setHeader('Strict-Transport-Security', 'max-age=31536000; includeSubDomains');
  next();
});

const hash = (value: string) => createHash('sha256').update(value).digest('hex');
function readCookie(req: Request, name: string) {
  const item = req.headers.cookie?.split(';').map(x => x.trim()).find(x => x.startsWith(`${name}=`));
  if (!item) return null;
  try { return decodeURIComponent(item.slice(name.length + 1)); } catch { return null; }
}
function allowPublicSubmission(req: Request) {
  const key=req.ip||'local', now=Date.now(), previous=publicSubmissions.get(key);
  if(previous&&previous.resetAt>now&&previous.count>=6)return false;
  if(!previous||previous.resetAt<=now)publicSubmissions.set(key,{count:1,resetAt:now+15*60_000});else previous.count+=1;
  return true;
}
// Web uses the HttpOnly cookie; the Android and iOS apps send `Authorization: Bearer <token>`.
function sessionToken(req: Request) {
  const header = req.headers.authorization;
  if (header && /^Bearer\s+/i.test(header)) { const value = header.replace(/^Bearer\s+/i, '').trim(); if (value.length >= 20 && value.length <= 200) return value; }
  return readCookie(req, cookieName);
}
/** Indian mobile number as its last 10 digits ("+91 98765 43210" -> "9876543210"), or '' when it is not one. */
function normalizeMobile(value: string): string {
  const digits = value.replace(/\D/g, '');
  const local = digits.length === 12 && digits.startsWith('91') ? digits.slice(2) : digits.length === 11 && digits.startsWith('0') ? digits.slice(1) : digits;
  return /^[6-9]\d{9}$/.test(local) ? local : '';
}
/** Minimum password length: customers 8, staff and admins 12. */
const minPasswordLength = (role: string) => (role === 'customer' ? 8 : 12);
/** Sends an OTP and turns delivery or rate-limit failures into a clear 429/503 response instead of a generic 500. */
async function sendOtpOrFail(res: Response, phone: string, purpose: 'login' | 'register' | '2fa' | 'reset', ip: string) {
  try {
    return await requestOtp(phone, purpose, ip);
  } catch (error) {
    const message = error instanceof Error ? error.message : 'Could not send the verification code.';
    res.status(/wait|too many/i.test(message) ? 429 : 503).json({ error: message });
    return null;
  }
}
/** Customer registration is closed until the terms and privacy policy are published. */
async function registrationOpen() {
  const { rows } = await pool.query("SELECT key,value FROM settings WHERE key IN ('terms_conditions','privacy_policy')");
  const v = Object.fromEntries(rows.map(r => [r.key, r.value]));
  return Boolean(v.terms_conditions && v.privacy_policy);
}
/** Checks a newly submitted vehicle against Vahan in the background, when PeriOne is set up. Never throws. */
function verifyInBackground(vehicleId: string | number) {
  void (async () => {
    const { isConfigured } = await getPeriOneBaseConfig();
    const api = (await pool.query("SELECT enabled FROM perione_api_configs WHERE api_key='vehicledetailsbynumber'")).rows[0];
    if (isConfigured && api?.enabled) await verifyVehicleWithVahan(vehicleId);
  })().catch(error => console.warn(`Background Vahan verification failed for vehicle ${vehicleId}:`, error instanceof Error ? error.message : error));
}
/** Admins may act on any vehicle; staff only on vehicles assigned to them. Deleted vehicles are out of reach. */
async function canManageVehicle(req: AuthRequest, vehicleId: unknown) {
  if (!/^\d+$/.test(String(vehicleId))) return false;
  const { rows } = await pool.query(
    "SELECT 1 FROM vehicles WHERE id=$1 AND deleted_at IS NULL AND ($2='admin' OR assigned_staff_id=$3)",
    [String(vehicleId), req.account!.role, req.account!.id]);
  return Boolean(rows[0]);
}
const isMobileClient = (req: Request) => String(req.headers['x-client-platform'] || '').toLowerCase() === 'mobile';
function setSessionCookie(res: Response, token: string, maxAge: number) {
  const secure = process.env.NODE_ENV === 'production' ? '; Secure' : '';
  res.setHeader('Set-Cookie', `${cookieName}=${encodeURIComponent(token)}; HttpOnly; SameSite=Lax; Path=/; Max-Age=${maxAge}${secure}`);
}
async function requireAccount(req: AuthRequest, res: Response, next: NextFunction) {
  try {
    const token = sessionToken(req);
    if (!token) return res.status(401).json({ error: 'Sign in to continue.' });
    const { rows } = await pool.query<Account>(`SELECT a.id, a.full_name, a.email, a.role, a.status
      FROM auth_sessions s JOIN accounts a ON a.id = s.account_id
      WHERE s.token_hash = $1 AND s.expires_at > NOW() AND a.status = 'active'`, [hash(token)]);
    if (!rows[0]) return res.status(401).json({ error: 'Your session has expired. Sign in again.' });
    req.account = rows[0];
    next();
  } catch (error) { next(error); }
}
function requireRole(...roles: Account['role'][]) {
  return (req: AuthRequest, res: Response, next: NextFunction) => {
    if (!req.account || !roles.includes(req.account.role)) return res.status(403).json({ error: 'You do not have access to this action.' });
    next();
  };
}
export async function logActivity(req: Request, accountId: string | number | null, action: string, description: string) {
  const ip = req.ip || null;
  const ua = (req.headers['user-agent'] || '').slice(0, 500) || null;
  try {
    await pool.query(
      `INSERT INTO activity_logs (account_id, action, description, ip_address, user_agent)
       VALUES ($1, $2, $3, $4::inet, $5)`,
      [accountId, action, description, ip && ip !== '::1' && ip !== '127.0.0.1' ? ip : null, ua]
    );
  } catch (err) {
    console.warn('Failed to log activity:', err);
  }
}
const asyncRoute = (fn: (req: AuthRequest, res: Response) => Promise<unknown>) =>
  (req: AuthRequest, res: Response, next: NextFunction) => { void fn(req, res).catch(next); };

app.get('/api/health', asyncRoute(async (_req, res) => {
  await pool.query('SELECT 1');
  res.json({ status: 'ok', database: 'connected' });
}));
app.get('/api/settings/integrations', requireAccount, requireRole('admin'), asyncRoute(async (_req,res)=>{
  await ensurePerioneConfigs();
  const {rows}=await pool.query(`SELECT service_key,display_name,enabled,base_url,endpoint_path,http_method,param_name,param_location,request_params,response_root,field_map,
    challan_enabled,challan_endpoint_path,challan_http_method,challan_param_name,challan_param_location,challan_request_params,challan_response_root,challan_field_map,vahan_environment,vahan_service,
    headers_ciphertext,(headers_ciphertext <> '') AS headers_configured,gateway_provider,gateway_environment,gateway_public_key,gateway_api_version,
    gateway_secrets_ciphertext,(gateway_secrets_ciphertext <> '') AS gateway_secrets_configured,updated_at FROM integration_configs ORDER BY display_name`);
  res.json({items:rows.map(row=>{let secrets:Record<string,string>={},providerHeaders:Record<string,string>={};try{if(row.gateway_secrets_ciphertext)secrets=JSON.parse(decryptIntegrationSecret(row.gateway_secrets_ciphertext));}catch{}try{if(row.headers_ciphertext)providerHeaders=JSON.parse(decryptIntegrationSecret(row.headers_ciphertext));}catch{}const {gateway_secrets_ciphertext,headers_ciphertext,...safe}=row;return {...safe,perione_client_id_configured:Boolean(providerHeaders.client_id||providerHeaders['X-Client-Id']),perione_client_secret_configured:Boolean(providerHeaders.client_secret||providerHeaders['X-Client-Secret']),perione_client_email_configured:Boolean(providerHeaders.email||providerHeaders['X-Client-Email']),razorpay_secret_configured:Boolean(secrets.razorpay_key_secret),cashfree_secret_configured:Boolean(secrets.cashfree_app_secret)};})});
}));
app.patch('/api/settings/integrations/:serviceKey', requireAccount, requireRole('admin'), asyncRoute(async(req,res)=>{
  await ensurePerioneConfigs();
  const body=req.body||{}, key=String(req.params.serviceKey);
  const {rows:existing}=await pool.query('SELECT service_key,headers_ciphertext FROM integration_configs WHERE service_key=$1',[key]);
  if(!existing[0])return res.status(404).json({error:'Integration service not found.'});
  if(key==='payment_gateway'){
    const provider=String(body.gateway_provider||'razorpay'),environment=String(body.gateway_environment||'sandbox');
    if(!['razorpay','cashfree'].includes(provider)||!['sandbox','live'].includes(environment))return res.status(400).json({error:'Choose Razorpay or Cashfree and a valid environment.'});
    const publicKey=String(body.gateway_public_key||'').trim();
    const apiVersion=String(body.gateway_api_version||'2026-01-01').trim();
    const current=await pool.query('SELECT gateway_secrets_ciphertext FROM integration_configs WHERE service_key=$1',[key]);
    let secrets:Record<string,string>={};
    try{if(current.rows[0]?.gateway_secrets_ciphertext)secrets=JSON.parse(decryptIntegrationSecret(current.rows[0].gateway_secrets_ciphertext));}catch{return res.status(503).json({error:'Saved gateway credentials could not be read. Re-enter the provider secret.'});}
    if(body.clear_gateway_secrets===true)secrets={};
    const secret=String(body.gateway_secret||'').trim();
    if(secret)secrets[provider==='razorpay'?'razorpay_key_secret':'cashfree_app_secret']=secret;
    const secretName=provider==='razorpay'?'razorpay_key_secret':'cashfree_app_secret';
    const configured=Boolean(secrets[secretName]);
    if(body.enabled===true&&(!publicKey||!configured))return res.status(400).json({error:`Enter the ${provider==='razorpay'?'Key ID':'App ID'} and save its secret before enabling checkout.`});
    if(provider==='razorpay'&&!/^rzp_(test|live)_[A-Za-z0-9]+$/.test(publicKey)&&publicKey)return res.status(400).json({error:'Enter a valid Razorpay Key ID.'});
    const secretCipher=Object.keys(secrets).length?encryptIntegrationSecret(JSON.stringify(secrets)):'';
    const {rows}=await pool.query(`UPDATE integration_configs SET enabled=$1,gateway_provider=$2,gateway_environment=$3,gateway_public_key=$4,gateway_api_version=$5,gateway_secrets_ciphertext=$6,updated_by=$7,updated_at=NOW()
      WHERE service_key=$8 RETURNING service_key,display_name,enabled,base_url,endpoint_path,http_method,param_name,param_location,request_params,response_root,field_map,(headers_ciphertext<>'') AS headers_configured,gateway_provider,gateway_environment,gateway_public_key,gateway_api_version,(gateway_secrets_ciphertext<>'') AS gateway_secrets_configured,updated_at`,
      [body.enabled===true,provider,environment,publicKey,apiVersion,secretCipher,req.account!.id,key]);
    return res.json({item:{...rows[0],razorpay_secret_configured:Boolean(secrets.razorpay_key_secret),cashfree_secret_configured:Boolean(secrets.cashfree_app_secret)}});
  }
  const enabled=body.enabled===true, baseUrl=String(body.base_url||'').trim(), endpoint=String(body.endpoint_path||'').trim();
  const method=String(body.http_method||'GET').toUpperCase(), paramLocation=String(body.param_location||'query');
  let parsedUrl:URL|undefined;
  if(baseUrl){try{parsedUrl=new URL(baseUrl);}catch{return res.status(400).json({error:'Enter a valid base URL.'});}}
  if(parsedUrl&&parsedUrl.protocol!=='https:'&&!(process.env.NODE_ENV!=='production'&&['localhost','127.0.0.1'].includes(parsedUrl.hostname)))return res.status(400).json({error:'Integration URLs must use HTTPS.'});
  if(endpoint&&(endpoint.startsWith('/')||endpoint.includes('://')||endpoint.split('/').includes('..')))return res.status(400).json({error:'Endpoint path must be relative to the base URL.'});
  if(!['GET','POST'].includes(method)||!['query','body'].includes(paramLocation))return res.status(400).json({error:'Choose a supported request method and parameter location.'});
  if(enabled&&(!parsedUrl||!endpoint))return res.status(400).json({error:'Enter a base URL and endpoint path before enabling this integration.'});
  if(key==='vehicle_by_number'&&enabled&&!String(body.param_name||'').trim())return res.status(400).json({error:'Enter the vehicle-number field name from your PeriOne API reference before enabling lookup.'});
  let fieldMap:Record<string,string>={};
  try{fieldMap=typeof body.field_map==='string'?JSON.parse(body.field_map||'{}'):body.field_map||{};}catch{return res.status(400).json({error:'Field mapping must be valid JSON.'});}
  if(!fieldMap||typeof fieldMap!=='object'||Array.isArray(fieldMap)||Object.values(fieldMap).some(v=>typeof v!=='string'))return res.status(400).json({error:'Field mapping must be an object of field names and response paths.'});
  let requestParams:Record<string,unknown>={};try{requestParams=typeof body.request_params==='string'?JSON.parse(body.request_params||'{}'):body.request_params||{};}catch{return res.status(400).json({error:'Additional request parameters must be valid JSON.'});}
  if(!requestParams||typeof requestParams!=='object'||Array.isArray(requestParams))return res.status(400).json({error:'Additional request parameters must be a JSON object.'});
  let challanMap:Record<string,string>={};try{challanMap=typeof body.challan_field_map==='string'?JSON.parse(body.challan_field_map||'{}'):body.challan_field_map||{};}catch{return res.status(400).json({error:'Challan field mapping must be valid JSON.'});}
  if(!challanMap||typeof challanMap!=='object'||Array.isArray(challanMap)||Object.values(challanMap).some(v=>typeof v!=='string'))return res.status(400).json({error:'Challan mapping must be an object of field names and response paths.'});
  let challanParams:Record<string,unknown>={};try{challanParams=typeof body.challan_request_params==='string'?JSON.parse(body.challan_request_params||'{}'):body.challan_request_params||{};}catch{return res.status(400).json({error:'Challan request fields must be valid JSON.'});}
  if(!challanParams||typeof challanParams!=='object'||Array.isArray(challanParams))return res.status(400).json({error:'Challan request fields must be a JSON object.'});
  const challanPath=String(body.challan_endpoint_path||'vahan/echallan').trim(),challanMethod=String(body.challan_http_method||'POST').toUpperCase(),challanLocation=String(body.challan_param_location||'body');
  if(challanPath.startsWith('/')||challanPath.includes('://')||challanPath.split('/').includes('..'))return res.status(400).json({error:'e-Challan endpoint path must be relative to the PeriOne base URL.'});
  if(!['GET','POST'].includes(challanMethod)||!['query','body'].includes(challanLocation))return res.status(400).json({error:'Choose a supported e-Challan request method and parameter location.'});
  if(body.challan_enabled===true&&(!baseUrl||!endpoint||!String(body.challan_param_name||'').trim()))return res.status(400).json({error:'Configure the shared PeriOne URL and e-Challan vehicle-number field before enabling fine lookup.'});
  let headersCipher=existing[0].headers_ciphertext;
  let perioneHeaders:Record<string,string>={};try{if(headersCipher)perioneHeaders=JSON.parse(decryptIntegrationSecret(headersCipher));}catch{return res.status(503).json({error:'Saved PeriOne credentials could not be read. Re-enter them.'});}
  if(body.clear_perione_credentials===true){for(const key of ['X-Client-Id','X-Client-Secret','X-Client-Email','client_id','client_secret','email'])delete perioneHeaders[key];}
  if(String(body.perione_client_id||'').trim())perioneHeaders.client_id=String(body.perione_client_id).trim();
  if(String(body.perione_client_secret||'').trim())perioneHeaders.client_secret=String(body.perione_client_secret).trim();
  if(String(body.perione_client_email||'').trim())perioneHeaders.email=String(body.perione_client_email).trim();
  if(perioneHeaders['X-Client-Id']&&!perioneHeaders.client_id)perioneHeaders.client_id=perioneHeaders['X-Client-Id'];
  if(perioneHeaders['X-Client-Secret']&&!perioneHeaders.client_secret)perioneHeaders.client_secret=perioneHeaders['X-Client-Secret'];
  if(perioneHeaders['X-Client-Email']&&!perioneHeaders.email)perioneHeaders.email=perioneHeaders['X-Client-Email'];
  for(const key of ['X-Client-Id','X-Client-Secret','X-Client-Email'])delete perioneHeaders[key];
  if(body.clear_saved_headers===true){headersCipher='';perioneHeaders={};}
  if(String(body.auth_headers||'').trim()){
    let headers:unknown;try{headers=JSON.parse(body.auth_headers);}catch{return res.status(400).json({error:'Authentication headers must be valid JSON.'});}
    if(!headers||typeof headers!=='object'||Array.isArray(headers)||Object.entries(headers).some(([k,v])=>!k||typeof v!=='string'))return res.status(400).json({error:'Authentication headers must be a JSON object with string values.'});
    headersCipher=encryptIntegrationSecret(JSON.stringify(headers));
  }
  if(enabled&&(!perioneHeaders.client_id||!perioneHeaders.client_secret))return res.status(400).json({error:'Enter the PeriOne Client ID and Client Secret before enabling vehicle lookup.'});
  if(!['production','staging'].includes(String(body.vahan_environment||'production')))return res.status(400).json({error:'Choose production or staging for PeriOne Vahan.'});
  if(body.clear_perione_credentials===true||String(body.perione_client_id||'').trim()||String(body.perione_client_secret||'').trim()||String(body.perione_client_email||'').trim())headersCipher=Object.keys(perioneHeaders).length?encryptIntegrationSecret(JSON.stringify(perioneHeaders)):'';
  const {rows}=await pool.query(`UPDATE integration_configs SET enabled=$1,base_url=$2,endpoint_path=$3,http_method=$4,param_name=$5,param_location=$6,request_params=$7::jsonb,response_root=$8,field_map=$9::jsonb,headers_ciphertext=$10,challan_enabled=$11,challan_endpoint_path=$12,challan_http_method=$13,challan_param_name=$14,challan_param_location=$15,challan_request_params=$16::jsonb,challan_response_root=$17,challan_field_map=$18::jsonb,vahan_environment=$19,vahan_service='vahan',updated_by=$20,updated_at=NOW()
    WHERE service_key=$21 RETURNING service_key,display_name,enabled,base_url,endpoint_path,http_method,param_name,param_location,request_params,response_root,field_map,(headers_ciphertext<>'') AS headers_configured,challan_enabled,challan_endpoint_path,challan_http_method,challan_param_name,challan_param_location,challan_request_params,challan_response_root,challan_field_map,vahan_environment,vahan_service,updated_at`,
    [enabled,baseUrl,endpoint,method,String(body.param_name||''),paramLocation,JSON.stringify(requestParams),String(body.response_root||''),JSON.stringify(fieldMap),headersCipher,body.challan_enabled===true,challanPath,challanMethod,String(body.challan_param_name||'vehicle_number'),challanLocation,JSON.stringify(challanParams),String(body.challan_response_root||''),JSON.stringify(challanMap),String(body.vahan_environment||'production'),req.account!.id,key]);
  res.json({item:rows[0]});
}));
const lookupAttempts=new Map<string,{count:number;resetAt:number}>();
app.post('/api/integrations/vehicle-lookup', asyncRoute(async(req,res)=>{
  const ip=req.ip||'local',now=Date.now(),attempt=lookupAttempts.get(ip);
  if(attempt&&attempt.resetAt>now&&attempt.count>=10)return res.status(429).json({error:'Too many vehicle lookups. Try again later.'});
  if(!attempt||attempt.resetAt<=now)lookupAttempts.set(ip,{count:1,resetAt:now+15*60_000});else attempt.count++;
  const vehicleNumber=String(req.body?.vehicle_number||'').trim().toUpperCase();
  if(!/^[A-Z0-9 -]{4,20}$/.test(vehicleNumber))return res.status(400).json({error:'Enter a valid vehicle registration number.'});
  // Same PeriOne call as Settings > Integrations > PeriOne > Test: path, credentials, daily limit and error checks.
  let result:{raw:any;mapped:Record<string,any>};
  try{result=await callPeriOneApi('vehicledetailsbynumber',vehicleNumber);}
  catch(error:any){
    const message=String(error?.message||'');
    if(/switched off|not configured/i.test(message))return res.status(503).json({error:'Vehicle lookup is not set up yet. Fill in the details by hand, or ask an administrator to turn on PeriOne.'});
    console.warn(`Vahan lookup for ${vehicleNumber} failed:`,message);
    return res.status(424).json({error:`Vahan lookup failed: ${message.replace(/^PeriOne could not complete the lookup: /,'')}`});
  }
  const raw=result.raw;
  const mapped:Record<string,any>={...result.mapped,...mapRcRecord(raw)};
  for(const [key,value] of Object.entries(mapped))if(typeof value==='string'&&/^\*+$/.test(value.trim()))delete mapped[key]; // Vahan masks addresses
  if(!mapped.vehicle_number)return res.status(404).json({error:`Vahan returned no RC details for ${vehicleNumber}. Check the number, or fill in the details by hand.`});
  const pickRaw=(...keys:string[])=>{const rc=locateRcRecord(raw)||{};for(const key of keys){const value=rc[key];if(value!==undefined&&value!==null&&String(value).trim()!==''&&!/^\*+$/.test(String(value).trim()))return value;}return undefined;};
  if(!mapped.owner_name)mapped.owner_name=pickRaw('rcOwnerName','rcOwner','owner_name','ownerName')||'';
  if(!mapped.owner_phone)mapped.owner_phone=pickRaw('rcOwnerMobileNo','rcMobileNo','owner_phone','ownerMobile','mobile_number')||'';
  mapped.vahan_data=raw;
  res.json({vehicle:mapped,source:'perione',checked_at:new Date().toISOString()});
}));
app.get('/api/public/vehicles/:number', asyncRoute(async(req,res)=>{
  const number=String(req.params.number||'').trim().toUpperCase();
  if(!/^[A-Z0-9 -]{4,20}$/.test(number))return res.status(400).json({error:'Enter a valid vehicle registration number.'});
  const {rows}=await pool.query(`SELECT vehicle_number,registering_authority,vehicle_class,fuel_type,registration_date,vehicle_status,
    fitness_valid_until,insurance_valid_until,tax_valid_until,permit_valid_until,national_permit_valid_until,pucc_valid_until,lmv_mcmg_valid_until,transport_valid_until
    FROM vehicles WHERE vehicle_number=$1 AND approval_status='approved' AND deleted_at IS NULL`,[number]);
  if(!rows[0])return res.status(404).json({error:'Vehicle was not found or is not yet approved.'});
  res.json({vehicle:rows[0]});
}));
app.post('/api/auth/login', asyncRoute(async (req, res) => {
  // Customers may sign in with their email or their 10-digit mobile number (with or without +91).
  const identifier = String(req.body?.identifier ?? req.body?.email ?? '').trim().toLowerCase();
  const password = String(req.body?.password || '');
  const mobile = identifier.includes('@') ? '' : normalizeMobile(identifier);
  if (!identifier || !password || password.length > 200 || (!identifier.includes('@') && !mobile)) {
    return res.status(400).json({ error: 'Enter your email or 10-digit mobile number, and your password.' });
  }
  const limitKey = `${req.ip}:${mobile || identifier}`;
  const now = Date.now();
  const attempt = loginAttempts.get(limitKey);
  if (attempt && attempt.resetAt > now && attempt.count >= 10) return res.status(429).json({ error: 'Too many sign-in attempts. Try again in a few minutes.' });
  if (!attempt || attempt.resetAt <= now) loginAttempts.set(limitKey, { count: 1, resetAt: now + 15 * 60_000 });
  else attempt.count += 1;
  const { rows } = mobile
    ? await pool.query<Account & { password_hash: string }>(
      `SELECT id, full_name, email, role, status, password_hash, two_factor_enabled FROM accounts WHERE right(regexp_replace(COALESCE(phone,''), '\\D', '', 'g'), 10) = $1 LIMIT 2`, [mobile])
    : await pool.query<Account & { password_hash: string }>(
      `SELECT id, full_name, email, role, status, password_hash, two_factor_enabled FROM accounts WHERE lower(email) = $1 LIMIT 1`, [identifier]);
  if (rows.length > 1) return res.status(409).json({ error: 'More than one account uses this mobile number. Sign in with your email instead.' });
  const account = rows[0];
  if (!account) {
    if (mobile) {
      return res.status(404).json({
        error: 'No account found with this mobile number. Redirecting to sign up...',
        not_registered: true,
        phone: identifier,
      });
    }
    return res.status(401).json({ error: 'Email or password is incorrect.' });
  }
  if (account.status !== 'active' || !(await bcrypt.compare(password, account.password_hash))) {
    return res.status(401).json({ error: mobile ? 'Mobile number or password is incorrect.' : 'Email or password is incorrect.' });
  }
  if (isMobileClient(req) && account.role !== 'customer') return res.status(403).json({ error: 'The mobile app is for customers. Admin and staff accounts sign in on the JMR web portal.' });

  // Optional 2FA for Admin and Staff
  if (account.role === 'admin' || account.role === 'staff') {
    const twoFaSetting = await pool.query("SELECT value FROM settings WHERE key='two_factor_admin_staff'");
    const require2fa = twoFaSetting.rows[0]?.value === true || twoFaSetting.rows[0]?.value === 'true' || (account as any).two_factor_enabled === true;
    const { rows: fullAcc } = await pool.query("SELECT phone FROM accounts WHERE id=$1", [account.id]);
    const staffPhone = fullAcc[0]?.phone;
    if (require2fa) {
      // Two-step verification is mandatory once switched on: never fall through to a session without it.
      if (!staffPhone) return res.status(403).json({ error: 'Two-step verification is on, but this account has no mobile number. Ask an administrator to add one.' });
      const otpRes = await sendOtpOrFail(res, staffPhone, '2fa', req.ip || 'local');
      if (!otpRes) return;
      const tempToken = randomBytes(24).toString('base64url');
      pending2faLogins.set(tempToken, { accountId: account.id, expiresAt: Date.now() + 5 * 60 * 1000 });
      return res.json({
        requires_2fa: true,
        temp_token: tempToken,
        channel: otpRes.channel,
        phone_masked: String(staffPhone).replace(/(\+\d{2})(\d{3})\d{4}(\d{3})/, '$1 $2****$3'),
        message: 'Enter the 6-digit verification code sent to your phone.'
      });
    }
  }

  const token = randomBytes(32).toString('base64url');
  const expiresAt = new Date(Date.now() + ttlDays * 86400000);
  await pool.query('INSERT INTO auth_sessions (account_id, token_hash, expires_at) VALUES ($1, $2, $3)', [account.id, hash(token), expiresAt]);
  await pool.query('UPDATE accounts SET last_login_at = NOW() WHERE id = $1', [account.id]);
  setSessionCookie(res, token, ttlDays * 86400);
  loginAttempts.delete(limitKey);
  await logActivity(req, account.id, 'user_login', `Signed in as ${account.role}`);
  res.json({ account: { id: account.id, full_name: account.full_name, email: account.email, role: account.role }, ...(isMobileClient(req) ? { token } : {}) });
}));

const pending2faLogins = new Map<string, { accountId: string; expiresAt: number }>();

app.post('/api/auth/2fa/verify', asyncRoute(async (req, res) => {
  const tempToken = String(req.body?.temp_token || '');
  const code = String(req.body?.code || '').trim();
  const pending = pending2faLogins.get(tempToken);
  if (!pending || pending.expiresAt < Date.now()) {
    pending2faLogins.delete(tempToken);
    return res.status(401).json({ error: 'Verification session expired. Please sign in again.' });
  }

  const { rows } = await pool.query<Account & { phone: string }>("SELECT id, full_name, email, role, phone, status FROM accounts WHERE id = $1", [pending.accountId]);
  const account = rows[0];
  if (!account || account.status !== 'active') return res.status(401).json({ error: 'Account not found or inactive.' });

  const verifyRes = await verifyOtp(account.phone, code, '2fa');
  if (!verifyRes.valid) return res.status(400).json({ error: verifyRes.error || 'Invalid code.' });

  pending2faLogins.delete(tempToken);
  const token = randomBytes(32).toString('base64url');
  const expiresAt = new Date(Date.now() + ttlDays * 86400000);
  await pool.query('INSERT INTO auth_sessions (account_id, token_hash, expires_at) VALUES ($1, $2, $3)', [account.id, hash(token), expiresAt]);
  await pool.query('UPDATE accounts SET last_login_at = NOW() WHERE id = $1', [account.id]);
  setSessionCookie(res, token, ttlDays * 86400);
  await logActivity(req, account.id, 'user_login_2fa', `Signed in with 2FA`);
  res.json({ account: { id: account.id, full_name: account.full_name, email: account.email, role: account.role }, ...(isMobileClient(req) ? { token } : {}) });
}));

// Customers sign in with a password. There is no WhatsApp / SMS code anywhere in sign-in, sign-up or password reset.
// A forgotten password is reset with the mobile number, date of birth and (when on file) the licence or a vehicle number.
const recoveryAttempts = new Map<string, { count: number; resetAt: number }>();
function recoveryAllowed(key: string, max: number) {
  const now = Date.now(), entry = recoveryAttempts.get(key);
  if (!entry || entry.resetAt <= now) { recoveryAttempts.set(key, { count: 0, resetAt: now + 60 * 60_000 }); return true; }
  return entry.count < max;
}
function recoveryFailed(...keys: string[]) {
  for (const key of keys) { const entry = recoveryAttempts.get(key); if (entry) entry.count += 1; }
}
app.post('/api/auth/recover-password', asyncRoute(async (req, res) => {
  const mobile = normalizeMobile(String(req.body?.phone || ''));
  const dob = parseIsoDate(req.body?.date_of_birth);
  const proof = String(req.body?.proof || '');
  const password = String(req.body?.new_password || '');
  if (!mobile) return res.status(400).json({ error: 'Enter the 10-digit mobile number on your account.' });
  if (!dob) return res.status(400).json({ error: 'Choose your date of birth.' });
  if (password.length < minPasswordLength('customer') || password.length > 200) return res.status(400).json({ error: `Choose a new password with at least ${minPasswordLength('customer')} characters.` });
  // 5 wrong tries per number and 20 per network address in an hour.
  const phoneKey = `phone:${mobile}`, ipKey = `ip:${req.ip || 'local'}`;
  if (!recoveryAllowed(phoneKey, 5) || !recoveryAllowed(ipKey, 20)) return res.status(429).json({ error: 'Too many attempts. Try again in an hour, or ask JMR to reset your password.' });
  const fail = () => { recoveryFailed(phoneKey, ipKey); return res.status(400).json({ error: 'Those details do not match our records. Check your date of birth and licence / vehicle number.' }); };
  const { rows } = await pool.query(
    `SELECT a.id, a.date_of_birth::text AS dob, l.date_of_birth::text AS licence_dob, l.driving_license
     FROM accounts a LEFT JOIN customer_licences l ON l.account_id = a.id
     WHERE right(regexp_replace(COALESCE(a.phone,''),'\\D','','g'),10) = $1 AND a.role = 'customer' AND a.status = 'active' LIMIT 2`, [mobile]);
  if (rows.length !== 1) return fail();
  const account = rows[0];
  const plates = (await pool.query('SELECT vehicle_number FROM vehicles WHERE customer_id = $1 AND deleted_at IS NULL', [account.id])).rows.map((r: any) => r.vehicle_number);
  if (!recoveryMatches({ dobs: [account.dob, account.licence_dob], proofs: [account.driving_license, ...plates] }, { dob, proof })) return fail();
  await pool.query('UPDATE accounts SET password_hash = $1, updated_at = NOW() WHERE id = $2', [await bcrypt.hash(password, 12), account.id]);
  await pool.query('DELETE FROM auth_sessions WHERE account_id = $1', [account.id]);
  recoveryAttempts.delete(phoneKey);
  await logActivity(req, account.id, 'password_recovered', 'Password reset with date of birth check');
  void notifyCustomer(account.id, 'Password changed', 'Your JMR password was just reset. If this was not you, contact JMR right away.', { type: 'update' });
  res.json({ ok: true, message: 'Password changed. Sign in with your new password.' });
}));
app.post('/api/auth/register', asyncRoute(async (req, res) => {
  const fullName = String(req.body?.full_name || '').trim();
  const rawEmail = String(req.body?.email || '').trim().toLowerCase();
  const phone = String(req.body?.phone || '').trim();
  const password = String(req.body?.password || '');
  const dateOfBirth = validDateOfBirth(req.body?.date_of_birth);

  if (fullName.length < 2 || fullName.length > 180) {
    return res.status(400).json({ error: 'Enter your full name.' });
  }
  if (!/^\S+@\S+\.\S+$/.test(rawEmail)) {
    return res.status(400).json({ error: 'Enter a valid email address.' });
  }
  const email = rawEmail ? rawEmail : null;
  if (password.length < minPasswordLength('customer') || password.length > 200) {
    return res.status(400).json({ error: `Password must be at least ${minPasswordLength('customer')} characters.` });
  }
  const mobileNorm = normalizeMobile(phone);
  if (!mobileNorm) return res.status(400).json({ error: 'Enter a valid 10-digit mobile number.' });

  // Date of birth is how a customer resets a forgotten password (no WhatsApp code).
  if (!dateOfBirth) return res.status(400).json({ error: 'Choose your date of birth (you must be at least 16).' });

  if (req.body?.accept_terms !== true) return res.status(400).json({ error: 'Accept the terms and privacy notice to continue.' });

  const taken = await pool.query(
    `SELECT 1 FROM accounts WHERE ($1::text IS NOT NULL AND lower(COALESCE(email,'')) = lower($1)) OR right(regexp_replace(COALESCE(phone,''),'\\D','','g'),10) = $2 LIMIT 1`,
    [email, mobileNorm.slice(-10)]
  );
  if (taken.rows[0]) return res.status(409).json({ error: 'An account with this mobile number (or email) already exists. Sign in instead.' });

  const policies = await pool.query("SELECT key,value FROM settings WHERE key IN ('terms_conditions','privacy_policy')");
  const policyValues = Object.fromEntries(policies.rows.map(row => [row.key, row.value]));
  if (!policyValues.terms_conditions || !policyValues.privacy_policy) {
    return res.status(403).json({ error: 'Customer registration is paused until the terms and privacy policy are configured.' });
  }
  const passwordHash = await bcrypt.hash(password, 12), initial = req.body?.initial_vehicle || {};
  const initialPlate = String(initial.vehicle_number || '').trim().toUpperCase();
  if (initialPlate && !/^[A-Z0-9 -]{4,20}$/.test(initialPlate)) {
    return res.status(400).json({ error: 'Enter a valid first vehicle registration number.' });
  }
  const client = await pool.connect();
  let account;
  let initialVehicleId: string | undefined;
  const token = randomBytes(32).toString('base64url'), expiresAt = new Date(Date.now() + ttlDays * 86400000);
  try {
    await client.query('BEGIN');
    const { rows } = await client.query(
      `INSERT INTO accounts(full_name, email, phone, password_hash, role, status, terms_accepted_at, whatsapp_opt_in, whatsapp_opt_in_updated_at, date_of_birth)
       VALUES($1, $2, $3, $4, 'customer', 'active', NOW(), $5, CASE WHEN $5 THEN NOW() ELSE NULL END, $6)
       RETURNING id, full_name, email, role`,
      [fullName, email, `+91${mobileNorm}`, passwordHash, req.body?.whatsapp_opt_in !== false, dateOfBirth]
    );
    account = rows[0];
    if (initialPlate) {
      const fields = ['vehicle_class','fuel_type','vehicle_status','registering_authority','vehicle_type','maker_desc','maker_model','body_type_desc','insurance_policy_no','financer','unladen_weight','manufacturer_month_year','seat_capacity','insurance_company','sale_amount','present_address','permanent_address','purchase_date','tax_valid_until_text','cylinder_count','wheelbase','registration_date','fitness_valid_until','insurance_valid_until','tax_valid_until','permit_valid_until','national_permit_valid_until','pucc_valid_until','vahan_data'];
      const source = initial.data_source === 'perione' ? 'perione' : 'manual';
      const cols = ['customer_id','created_by','vehicle_number','owner_name','owner_phone','approval_status',...fields,'data_source','vahan_checked_at'];
      const vals = [account.id, account.id, initialPlate, String(initial.owner_name || fullName), `+91${mobileNorm}`, 'pending', ...fields.map(key => key === 'vahan_data' ? (typeof initial[key] === 'string' ? (initial[key] || '{}') : JSON.stringify(initial[key] || {})) : (new Set(['insurance_policy_no','financer','manufacturer_month_year','insurance_company','present_address','permanent_address','body_type_desc','tax_valid_until_text','maker_desc','maker_model','vehicle_type','color']).has(key) ? String(initial[key] || '') : initial[key] || null)), source, source === 'perione' ? new Date() : null];
      const added = await client.query(`INSERT INTO vehicles(${cols.join(',')}) VALUES(${vals.map((_, i) => cols[i] === 'vahan_data' ? `$${i + 1}::jsonb` : `$${i + 1}`).join(',')}) RETURNING id`, vals);
      initialVehicleId = added.rows[0]?.id;
    }
    await client.query('INSERT INTO auth_sessions(account_id, token_hash, expires_at) VALUES($1, $2, $3)', [account.id, hash(token), expiresAt]);
    await client.query("INSERT INTO activity_logs(account_id, action, description) VALUES($1, 'account_registered', $2)", [account.id, initialPlate ? 'Customer account and first vehicle submitted' : 'Customer account created']);
    await client.query('COMMIT');
  } catch (error) {
    await client.query('ROLLBACK');
    throw error;
  } finally {
    client.release();
  }
  if (initialVehicleId) verifyInBackground(initialVehicleId);
  setSessionCookie(res,token,ttlDays*86400);
  res.status(201).json({account,...(isMobileClient(req)?{token}:{})});
}));
// ---- Password reset: a 6-digit code sent by email (or SMS when email is not set up). Valid 20 minutes, 5 tries.
app.post('/api/auth/forgot-password', asyncRoute(async (req, res) => {
  if (!allowPublicSubmission(req)) return res.status(429).json({ error: 'Too many requests. Try again in a few minutes.' });
  const email = String(req.body?.email || '').trim().toLowerCase();
  const generic = { ok: true, message: 'If an account exists for that email, a reset code has been sent.' };
  if (!/^\S+@\S+\.\S+$/.test(email)) return res.status(400).json({ error: 'Enter a valid email address.' });
  const { rows } = await pool.query("SELECT id,full_name,email,phone FROM accounts WHERE lower(email)=$1 AND status='active'", [email]);
  const account = rows[0];
  if (!account) return res.json(generic);
  const recent = await pool.query("SELECT COUNT(*)::int AS n FROM password_resets WHERE account_id=$1 AND created_at>NOW()-interval '1 hour'", [account.id]);
  if (recent.rows[0].n >= 5) return res.json(generic);
  const code = String(randomBytes(4).readUInt32BE(0) % 1_000_000).padStart(6, '0');
  await pool.query("UPDATE password_resets SET used_at=NOW() WHERE account_id=$1 AND used_at IS NULL", [account.id]);
  await pool.query("INSERT INTO password_resets(account_id,code_hash,expires_at) VALUES($1,$2,NOW()+interval '20 minutes')", [account.id, hash(`${account.id}:${code}`)]);
  const text = `Your JMR password reset code is ${code}. It expires in 20 minutes. If you did not ask for this, ignore this message.`;
  const channels = (await pool.query("SELECT channel FROM notification_channels WHERE enabled=true AND channel IN ('email','sms')")).rows.map((r: any) => r.channel);
  let sent = false;
  if (channels.includes('email')) { try { await sendNotification('email', account.email, text); sent = true; } catch (error) { console.error('Reset email failed:', error); } }
  if (!sent && channels.includes('sms') && account.phone) { try { await sendNotification('sms', account.phone, text); sent = true; } catch (error) { console.error('Reset SMS failed:', error); } }
  if (!sent) console.error(`Password reset requested for account ${account.id} but no email or SMS channel could deliver it.`);
  res.json(generic);
}));
app.post('/api/auth/reset-password', asyncRoute(async (req, res) => {
  const email = String(req.body?.email || '').trim().toLowerCase(), code = String(req.body?.code || '').trim(), password = String(req.body?.password || '');
  if (!/^\d{6}$/.test(code)) return res.status(400).json({ error: 'Enter the 6-digit code from the message.' });
  if (password.length < 8 || password.length > 200) return res.status(400).json({ error: 'Choose a password with at least 8 characters.' });
  const { rows } = await pool.query(`SELECT r.id,r.account_id,r.code_hash,r.attempts,a.role FROM password_resets r JOIN accounts a ON a.id=r.account_id
    WHERE lower(a.email)=$1 AND a.status='active' AND r.used_at IS NULL AND r.expires_at>NOW() ORDER BY r.created_at DESC LIMIT 1`, [email]);
  const reset = rows[0];
  const invalid = () => res.status(400).json({ error: 'That code is wrong or has expired. Request a new one.' });
  if (!reset || reset.attempts >= 5) return invalid();
  if (password.length < minPasswordLength(reset.role)) return res.status(400).json({ error: `Choose a password with at least ${minPasswordLength(reset.role)} characters.` });
  if (!secretEqualHex(hash(`${reset.account_id}:${code}`), reset.code_hash)) {
    await pool.query('UPDATE password_resets SET attempts=attempts+1 WHERE id=$1', [reset.id]);
    return invalid();
  }
  await pool.query('UPDATE accounts SET password_hash=$1,updated_at=NOW() WHERE id=$2', [await bcrypt.hash(password, 12), reset.account_id]);
  await pool.query('UPDATE password_resets SET used_at=NOW() WHERE account_id=$1 AND used_at IS NULL', [reset.account_id]);
  await pool.query('DELETE FROM auth_sessions WHERE account_id=$1', [reset.account_id]);
  res.json({ ok: true });
}));
app.patch('/api/accounts/:id/password', requireAccount, requireRole('admin'), asyncRoute(async (req, res) => {
  const password = String(req.body?.password || '');
  const target = (await pool.query('SELECT role FROM accounts WHERE id=$1', [req.params.id])).rows[0];
  if (!target) return res.status(404).json({ error: 'Account not found.' });
  const min = minPasswordLength(target.role);
  if (password.length < min || password.length > 200) return res.status(400).json({ error: `Choose a temporary password with at least ${min} characters.` });
  const { rows } = await pool.query('UPDATE accounts SET password_hash=$1,updated_at=NOW() WHERE id=$2 RETURNING id', [await bcrypt.hash(password, 12), req.params.id]);
  if (!rows[0]) return res.status(404).json({ error: 'Account not found.' });
  await pool.query('DELETE FROM auth_sessions WHERE account_id=$1', [req.params.id]);
  res.json({ ok: true });
}));
app.get('/api/auth/me', requireAccount, (req: AuthRequest, res) => res.json({ account: req.account }));
app.post('/api/auth/logout', asyncRoute(async (req, res) => {
  const token = sessionToken(req);
  if (token) await pool.query('DELETE FROM auth_sessions WHERE token_hash = $1', [hash(token)]);
  setSessionCookie(res, '', 0);
  res.json({ ok: true });
}));
app.get('/api/profile', requireAccount, asyncRoute(async (req,res) => {
  const {rows}=await pool.query(`SELECT id,full_name,email,phone,address,city,state,postal_code,role,status,whatsapp_opt_in,created_at,date_of_birth::text AS date_of_birth
    FROM accounts WHERE id=$1`,[req.account!.id]);
  res.json({profile:rows[0]});
}));
app.patch('/api/profile', requireAccount, asyncRoute(async (req,res) => {
  const fullName=String(req.body?.full_name||'').trim(), phone=String(req.body?.phone||'').trim();
  if(fullName.length<2||fullName.length>180) return res.status(400).json({error:'Enter a valid name.'});
  if(phone){
    // Mobile numbers are a sign-in name, so each one may belong to one account only.
    const mobile=normalizeMobile(phone);
    if(!mobile) return res.status(400).json({error:'Enter a valid 10-digit mobile number.'});
    const taken=await pool.query(`SELECT 1 FROM accounts WHERE id<>$1 AND right(regexp_replace(COALESCE(phone,''),'\\D','','g'),10)=$2 LIMIT 1`,[req.account!.id,mobile]);
    if(taken.rows[0]) return res.status(409).json({error:'Another account already uses this mobile number.'});
  }
  const fields=['address','city','state','postal_code'] as const;
  const values:unknown[]=[fullName,phone||null], sets=['full_name=$1','phone=$2'];
  if(req.account!.role==='customer'&&Object.hasOwn(req.body||{},'whatsapp_opt_in')){values.push(req.body.whatsapp_opt_in===true);sets.push(`whatsapp_opt_in=$${values.length}`,`whatsapp_opt_in_updated_at=NOW()`);}
  for(const key of fields) if(Object.hasOwn(req.body||{},key)){values.push(String(req.body[key]||'').trim()||null);sets.push(`${key}=$${values.length}`);}
  // Date of birth is the customer's password-recovery check.
  if(req.account!.role==='customer'&&Object.hasOwn(req.body||{},'date_of_birth')){const dob=validDateOfBirth(req.body.date_of_birth);if(!dob)return res.status(400).json({error:'Choose a valid date of birth (you must be at least 16).'});values.push(dob);sets.push(`date_of_birth=$${values.length}`);}
  values.push(req.account!.id);
  const {rows}=await pool.query(`UPDATE accounts SET ${sets.join(',')},updated_at=NOW() WHERE id=$${values.length} RETURNING id,full_name,email,phone,address,city,state,postal_code,role,status,whatsapp_opt_in,date_of_birth::text AS date_of_birth`,values);
  res.json({profile:rows[0]});
}));
app.patch('/api/profile/password', requireAccount, asyncRoute(async(req,res)=>{
  const current=String(req.body?.current_password||''), next=String(req.body?.new_password||'');
  const min=minPasswordLength(req.account!.role);
  if(next.length<min||next.length>200) return res.status(400).json({error:`Choose a new password with at least ${min} characters.`});
  const {rows}=await pool.query('SELECT password_hash FROM accounts WHERE id=$1',[req.account!.id]);
  if(!rows[0]||!(await bcrypt.compare(current,rows[0].password_hash))) return res.status(400).json({error:'Current password is incorrect.'});
  await pool.query('UPDATE accounts SET password_hash=$1,updated_at=NOW() WHERE id=$2',[await bcrypt.hash(next,12),req.account!.id]);
  await pool.query('DELETE FROM auth_sessions WHERE account_id=$1',[req.account!.id]);
  setSessionCookie(res,'',0);
  res.json({ok:true});
}));

app.get('/api/dashboard/summary', requireAccount, requireRole('admin','staff'), asyncRoute(async (req, res) => {
  const { rows } = await pool.query(`SELECT
    (SELECT COUNT(*)::int FROM vehicles v WHERE v.deleted_at IS NULL AND ($1='admin' OR v.assigned_staff_id=$2)) AS vehicles,
    (SELECT CASE WHEN $1='admin' THEN COUNT(*)::int ELSE 1 END FROM accounts WHERE role = 'staff' AND status = 'active') AS active_staff,
    (SELECT COUNT(DISTINCT v.id)::int FROM vehicles v WHERE v.deleted_at IS NULL AND ($1='admin' OR v.assigned_staff_id=$2) AND (
      (v.insurance_valid_until BETWEEN CURRENT_DATE AND CURRENT_DATE + 30) OR
      (v.fitness_valid_until BETWEEN CURRENT_DATE AND CURRENT_DATE + 30) OR
      (v.tax_valid_until BETWEEN CURRENT_DATE AND CURRENT_DATE + 30) OR
      (v.pucc_valid_until BETWEEN CURRENT_DATE AND CURRENT_DATE + 30) OR
      (v.national_permit_valid_until BETWEEN CURRENT_DATE AND CURRENT_DATE + 30) OR
      (v.lmv_mcmg_valid_until BETWEEN CURRENT_DATE AND CURRENT_DATE + 30) OR
      (v.transport_valid_until BETWEEN CURRENT_DATE AND CURRENT_DATE + 30))) AS expiring_soon,
    (SELECT COUNT(*)::int FROM accounts c WHERE c.role='customer' AND c.created_at>=date_trunc('month',CURRENT_DATE) AND ($1='admin' OR EXISTS(SELECT 1 FROM vehicles cv WHERE cv.customer_id=c.id AND cv.assigned_staff_id=$2))) AS new_customers_month,
    (SELECT COUNT(*)::int FROM vehicles v CROSS JOIN LATERAL(VALUES(v.insurance_valid_until),(v.fitness_valid_until),(v.tax_valid_until),(v.pucc_valid_until),(v.permit_valid_until),(v.national_permit_valid_until),(v.transport_valid_until)) d(expiry) WHERE v.deleted_at IS NULL AND ($1='admin' OR v.assigned_staff_id=$2) AND d.expiry<CURRENT_DATE) AS expired_documents,
    (SELECT COUNT(DISTINCT al.account_id)::int FROM activity_logs al JOIN accounts st ON st.id=al.account_id WHERE st.role='staff' AND al.created_at>=date_trunc('month',CURRENT_DATE) AND ($1='admin' OR al.account_id=$2)) AS staff_active_this_month,
    (SELECT CASE WHEN $1='admin' THEN COUNT(*)::int ELSE 0 END FROM transactions WHERE status = 'pending') AS pending_payments,
    (SELECT CASE WHEN $1='admin' THEN COALESCE(SUM(amount), 0)::numeric(12,2) ELSE 0 END FROM transactions WHERE status = 'success' AND created_at >= date_trunc('month', CURRENT_DATE)) AS month_revenue`,[req.account!.role,req.account!.id]);
  res.json(rows[0]);
}));
app.get('/api/dashboard/activity', requireAccount, requireRole('admin','staff'), asyncRoute(async (req,res)=>{
  const {rows}=await pool.query(`WITH months AS (
    SELECT date_trunc('month',CURRENT_DATE)-make_interval(months=>n) AS month_start
    FROM generate_series(11,0,-1) AS offsets(n)
  ) SELECT to_char(months.month_start,'Mon') AS label,COUNT(v.id)::int AS count
    FROM months LEFT JOIN vehicles v ON v.created_at>=months.month_start AND v.created_at<months.month_start+interval '1 month' AND ($1='admin' OR v.assigned_staff_id=$2)
    GROUP BY months.month_start ORDER BY months.month_start`,[req.account!.role,req.account!.id]);
  res.json({items:rows});
}));

app.get('/api/vehicles', requireAccount, asyncRoute(async (req, res) => {
  const page = Math.max(1, Number(req.query.page) || 1), limit = Math.min(100, Math.max(1, Number(req.query.limit) || 20));
  const term = `%${String(req.query.search || '').trim().slice(0, 80)}%`;
  const status = String(req.query.status || '');
  const filter = String(req.query.filter || '');
  const staffId = req.query.staff_id ? String(req.query.staff_id) : '';
  const isDeleted = req.query.deleted === 'true';

  const values: unknown[] = [term];
  let where = `(v.vehicle_number ILIKE $1 OR v.owner_name ILIKE $1 OR COALESCE(v.owner_phone,'') ILIKE $1)`;

  if (isDeleted && req.account!.role === 'admin') {
    where += ` AND v.deleted_at IS NOT NULL`;
  } else {
    where += ` AND v.deleted_at IS NULL`;
  }

  if (req.account!.role === 'customer') { values.push(req.account!.id); where += ` AND v.customer_id = $${values.length}`; }
  if (req.account!.role === 'staff') { values.push(req.account!.id); where += ` AND v.assigned_staff_id = $${values.length}`; }
  else if (staffId && req.account!.role === 'admin') { values.push(staffId); where += ` AND v.assigned_staff_id = $${values.length}`; }

  if (['pending', 'approved', 'rejected'].includes(status)) { values.push(status); where += ` AND v.approval_status = $${values.length}`; }

  if (filter === 'expiring') {
    where += ` AND ((v.insurance_valid_until BETWEEN CURRENT_DATE AND CURRENT_DATE + 30) OR (v.fitness_valid_until BETWEEN CURRENT_DATE AND CURRENT_DATE + 30) OR (v.tax_valid_until BETWEEN CURRENT_DATE AND CURRENT_DATE + 30) OR (v.pucc_valid_until BETWEEN CURRENT_DATE AND CURRENT_DATE + 30) OR (v.permit_valid_until BETWEEN CURRENT_DATE AND CURRENT_DATE + 30) OR (v.national_permit_valid_until BETWEEN CURRENT_DATE AND CURRENT_DATE + 30))`;
  } else if (filter === 'expired') {
    where += ` AND (v.insurance_valid_until < CURRENT_DATE OR v.fitness_valid_until < CURRENT_DATE OR v.tax_valid_until < CURRENT_DATE OR v.pucc_valid_until < CURRENT_DATE OR v.permit_valid_until < CURRENT_DATE OR v.national_permit_valid_until < CURRENT_DATE)`;
  } else if (filter === 'customer_added') {
    where += ` AND v.customer_id IS NOT NULL`;
  } else if (filter === 'pending') {
    where += ` AND v.approval_status = 'pending'`;
  }

  const count = await pool.query(`SELECT COUNT(*)::int AS total FROM vehicles v WHERE ${where}`, values);
  values.push(limit, (page - 1) * limit);
  const { rows } = await pool.query(`SELECT v.id, v.vehicle_number, v.owner_name, v.owner_phone, v.alternate_phone, v.driving_license,
    v.registering_authority, v.vehicle_class, v.fuel_type, v.emission_norm, v.vehicle_age, v.hypothecated, v.vehicle_status, v.registration_date,
    v.fitness_valid_until, v.insurance_valid_until, v.tax_valid_until, v.permit_valid_until, v.national_permit_valid_until,
    v.pucc_valid_until, v.lmv_mcmg_valid_until, v.transport_valid_until, v.insurance_policy_no, v.financer, v.unladen_weight,
    v.manufacturer_month_year, v.seat_capacity, v.insurance_company, v.sale_amount, v.present_address, v.permanent_address,
    v.body_type_desc, v.purchase_date, v.tax_valid_until_text, v.maker_desc, v.maker_model, v.vehicle_type, v.color, v.registration_fee_status, v.registration_transaction_id, v.cylinder_count,
    v.wheelbase, v.approval_status, v.assigned_staff_id, sa.full_name AS assigned_staff_name, v.created_at, v.deleted_at,
    v.perione_status, v.perione_verified_at, v.perione_diff, v.last_alert_at,
    (SELECT MAX(sent_at) FROM reminders r WHERE r.vehicle_id = v.id) AS computed_last_alert,
    (SELECT jsonb_object_agg(x.document_key, x.status) FROM (
       SELECT DISTINCT ON (rr.document_key) rr.document_key,
              CASE WHEN rr.status IN ('new','assigned') AND rt.status = 'pending' THEN 'payment_pending' ELSE rr.status END AS status
       FROM renewal_requests rr LEFT JOIN transactions rt ON rt.id = rr.transaction_id
       WHERE rr.vehicle_id = v.id
         -- An unpaid request (no payment linked, not yet picked up) does not block renewing that document.
         AND NOT (rr.status = 'new' AND rr.transaction_id IS NULL)
         AND (rr.status IN ('new','assigned','in_progress') OR rr.updated_at >= NOW() - INTERVAL '15 days')
       ORDER BY rr.document_key, CASE WHEN rr.status IN ('new','assigned','in_progress') THEN 0 ELSE 1 END, rr.updated_at DESC
     ) x) AS active_renewals
    FROM vehicles v LEFT JOIN accounts sa ON sa.id=v.assigned_staff_id WHERE ${where} ORDER BY v.created_at DESC LIMIT $${values.length - 1} OFFSET $${values.length}`, values);
  res.json({ items: rows, total: count.rows[0].total, page, limit });
}));
app.post('/api/vehicles', requireAccount, requireRole('admin', 'staff'), asyncRoute(async (req, res) => {
  const body = req.body || {};
  const plate = String(body.vehicle_number || '').trim().toUpperCase();
  const owner = String(body.owner_name || '').trim();
  if (!/^[A-Z0-9 -]{4,20}$/.test(plate) || !owner || owner.length > 180) return res.status(400).json({ error: 'Enter a valid registration number and owner name.' });
  const fields = ['owner_phone','alternate_phone','driving_license','registering_authority','vehicle_class','fuel_type','emission_norm','vehicle_age','hypothecated','vehicle_status','registration_date','fitness_valid_until','insurance_valid_until','tax_valid_until','permit_valid_until','national_permit_valid_until','pucc_valid_until','lmv_mcmg_valid_until','transport_valid_until','insurance_policy_no','financer','unladen_weight','manufacturer_month_year','seat_capacity','insurance_company','sale_amount','present_address','permanent_address','body_type_desc','purchase_date','tax_valid_until_text','maker_desc','maker_model','vehicle_type','color','cylinder_count','wheelbase','vahan_data'] as const;
  const values: unknown[] = [plate, owner, req.account!.id];
  const columns = ['vehicle_number', 'owner_name', 'created_by', 'approval_status'];
  values.push(req.account!.role === 'admin' ? 'approved' : 'pending');
  for (const key of fields) { columns.push(key); values.push(key==='vahan_data'?(typeof body[key]==='string'?(body[key]||'{}'):JSON.stringify(body[key]||{})):(new Set(['insurance_policy_no','financer','manufacturer_month_year','insurance_company','present_address','permanent_address','body_type_desc','tax_valid_until_text','maker_desc','maker_model','vehicle_type','emission_norm','color']).has(key)?String(body[key]||''):(body[key]===''||body[key]===undefined?null:body[key]))); }
  let assignedStaff=req.account!.role==='staff'?req.account!.id:(body.assigned_staff_id?String(body.assigned_staff_id):null);
  if(assignedStaff){const staff=await pool.query("SELECT id FROM accounts WHERE id=$1 AND role='staff' AND status='active'",[assignedStaff]);if(!staff.rows[0])return res.status(400).json({error:'Choose an active staff member for this vehicle.'});}
  columns.push('assigned_staff_id');values.push(assignedStaff);
  const source=body.data_source==='perione'?'perione':'manual';columns.push('data_source','vahan_checked_at');values.push(source,source==='perione'?new Date():null);
  const placeholders = values.map((_, i) => `$${i + 1}`).join(', ');
  const { rows } = await pool.query(`INSERT INTO vehicles (${columns.join(', ')}) VALUES (${values.map((_,i)=>columns[i]==='vahan_data'?`$${i+1}::jsonb`:`$${i+1}`).join(', ')}) RETURNING id, vehicle_number, owner_name, approval_status`, values);
  await logActivity(req, req.account!.id, 'vehicle_created', `Added vehicle ${plate} (${owner})`);
  verifyInBackground(rows[0].id);
  res.status(201).json({ vehicle: rows[0] });
}));
app.post('/api/customer/vehicles', requireAccount, requireRole('customer'), asyncRoute(async (req,res) => {
  const plate=String(req.body?.vehicle_number||'').trim().toUpperCase();
  if(!/^[A-Z0-9 -]{4,20}$/.test(plate)) return res.status(400).json({error:'Enter a valid vehicle registration number.'});
  const customer=await pool.query('SELECT full_name,phone,id FROM accounts WHERE id=$1',[req.account!.id]);
  const fields=['alternate_phone','driving_license','registering_authority','vehicle_class','fuel_type','emission_norm','vehicle_age','hypothecated','vehicle_status','registration_date','fitness_valid_until','insurance_valid_until','tax_valid_until','permit_valid_until','national_permit_valid_until','pucc_valid_until','lmv_mcmg_valid_until','transport_valid_until','insurance_policy_no','financer','unladen_weight','manufacturer_month_year','seat_capacity','insurance_company','sale_amount','present_address','permanent_address','body_type_desc','purchase_date','tax_valid_until_text','maker_desc','maker_model','vehicle_type','color','cylinder_count','wheelbase','vahan_data'] as const;
  const columns=['customer_id','created_by','vehicle_number','owner_name','owner_phone','approval_status','registration_fee_status'];
  const ownerName=String(req.body?.owner_name||customer.rows[0].full_name).trim(),ownerPhone=String(req.body?.owner_phone||customer.rows[0].phone||'').trim();
  if(ownerName.length<2||ownerName.length>180)return res.status(400).json({error:'Enter a valid registered owner name.'});
  // The driving licence is the customer's own record now (My licence), not something entered per vehicle.
  // Its number and validity are copied onto the vehicle only so existing reminders and admin views keep working.
  const own=(await pool.query("SELECT driving_license, lmv_mcmg_valid_until::text AS lmv, transport_valid_until::text AS trans FROM customer_licences WHERE account_id=$1 AND driving_license<>''",[req.account!.id])).rows[0];
  req.body={...req.body,driving_license:own?.driving_license||null,lmv_mcmg_valid_until:own?.lmv||null,transport_valid_until:own?.trans||null};
  const fee=await registrationFee();
  const values:unknown[]=[customer.rows[0].id,customer.rows[0].id,plate,ownerName,ownerPhone||null,'pending',fee.enabled?'unpaid':'not_required'];
  for(const key of fields){columns.push(key);values.push(key==='vahan_data'?(typeof req.body?.[key]==='string'?(req.body[key]||'{}'):JSON.stringify(req.body?.[key]||{})):(new Set(['insurance_policy_no','financer','manufacturer_month_year','insurance_company','present_address','permanent_address','body_type_desc','tax_valid_until_text','maker_desc','maker_model','vehicle_type','emission_norm','color']).has(key)?String(req.body?.[key]||''):(req.body?.[key]===''||req.body?.[key]===undefined?null:req.body?.[key])));}
  const source=req.body?.data_source==='perione'?'perione':'manual';columns.push('data_source','vahan_checked_at');values.push(source,source==='perione'?new Date():null);
  const {rows}=await pool.query(`INSERT INTO vehicles(${columns.join(',')}) VALUES(${values.map((_,i)=>columns[i]==='vahan_data'?`$${i+1}::jsonb`:`$${i+1}`).join(',')}) RETURNING id,vehicle_number,owner_name,approval_status,registration_fee_status,created_at`,values);
  await logActivity(req, req.account!.id, 'customer_vehicle_submitted', `Submitted vehicle ${plate} for approval`);
  verifyInBackground(rows[0].id);
  res.status(201).json({vehicle:rows[0],registration_fee:fee.enabled?fee.amount:0});
}));
app.patch('/api/vehicles/:id', requireAccount, requireRole('admin','staff'), asyncRoute(async (req,res) => {
  const allowed = ['owner_name','owner_phone','alternate_phone','driving_license','registering_authority','vehicle_class','fuel_type','emission_norm','vehicle_age','hypothecated','vehicle_status','registration_date','fitness_valid_until','insurance_valid_until','tax_valid_until','permit_valid_until','national_permit_valid_until','pucc_valid_until','lmv_mcmg_valid_until','transport_valid_until','insurance_policy_no','financer','unladen_weight','manufacturer_month_year','seat_capacity','insurance_company','sale_amount','present_address','permanent_address','body_type_desc','purchase_date','tax_valid_until_text','maker_desc','maker_model','vehicle_type','color','cylinder_count','wheelbase','vahan_data'];
  const assignments: string[] = [], values: unknown[] = [];
  for (const key of allowed) if (Object.hasOwn(req.body || {}, key)) { values.push(key==='vahan_data'?(typeof req.body[key]==='string'?(req.body[key]||'{}'):JSON.stringify(req.body[key]||{})):(new Set(['insurance_policy_no','financer','manufacturer_month_year','insurance_company','present_address','permanent_address','body_type_desc','tax_valid_until_text','maker_desc','maker_model','vehicle_type','emission_norm','color']).has(key)?String(req.body[key]||''):(req.body[key]===''||req.body[key]===undefined?null:req.body[key]))); assignments.push(`${key}=$${values.length}${key==='vahan_data'?'::jsonb':''}`); }
  if (!assignments.length) return res.status(400).json({error:'No editable vehicle fields were provided.'});
  assignments.push('updated_at=NOW()'); values.push(req.params.id,req.account!.role,req.account!.id);
  const {rows} = await pool.query(`UPDATE vehicles SET ${assignments.join(', ')} WHERE id=$${values.length-2} AND ($${values.length-1}='admin' OR assigned_staff_id=$${values.length}) RETURNING id,vehicle_number,owner_name,approval_status`,values);
  if(!rows[0]) return res.status(404).json({error:'Vehicle not found.'});
  await logActivity(req, req.account!.id, 'vehicle_updated', `Updated vehicle ${rows[0].vehicle_number}`);
  res.json({vehicle:rows[0]});
}));
app.delete('/api/vehicles/:id', requireAccount, requireRole('admin'), asyncRoute(async (req, res) => {
  const { rows } = await pool.query(
    'UPDATE vehicles SET deleted_at = NOW(), updated_at = NOW() WHERE id = $1 AND deleted_at IS NULL RETURNING id, vehicle_number',
    [req.params.id]
  );
  if (!rows[0]) return res.status(404).json({ error: 'Vehicle not found or already deleted.' });
  await logActivity(req, req.account!.id, 'vehicle_deleted', `Soft-deleted vehicle ${rows[0].vehicle_number}`);
  res.json({ ok: true, vehicle: rows[0] });
}));
app.post('/api/vehicles/:id/restore', requireAccount, requireRole('admin'), asyncRoute(async (req, res) => {
  const { rows } = await pool.query(
    'UPDATE vehicles SET deleted_at = NULL, updated_at = NOW() WHERE id = $1 AND deleted_at IS NOT NULL RETURNING id, vehicle_number',
    [req.params.id]
  );
  if (!rows[0]) return res.status(404).json({ error: 'Deleted vehicle not found.' });
  await logActivity(req, req.account!.id, 'vehicle_restored', `Restored vehicle ${rows[0].vehicle_number}`);
  res.json({ ok: true, vehicle: rows[0] });
}));
app.post('/api/vehicles/bulk-assign', requireAccount, requireRole('admin'), asyncRoute(async (req, res) => {
  const staffId = req.body?.staff_id ? String(req.body.staff_id) : null;
  const vehicleIds = Array.isArray(req.body?.vehicle_ids) ? req.body.vehicle_ids.map(Number).filter((n: number) => !isNaN(n)) : [];
  if (!vehicleIds.length) return res.status(400).json({ error: 'Select at least one vehicle to assign.' });
  if (staffId) {
    const staff = await pool.query("SELECT id, full_name FROM accounts WHERE id = $1 AND role = 'staff' AND status = 'active'", [staffId]);
    if (!staff.rows[0]) return res.status(400).json({ error: 'Choose an active staff member.' });
  }
  const { rowCount } = await pool.query(
    'UPDATE vehicles SET assigned_staff_id = $1, updated_at = NOW() WHERE id = ANY($2::bigint[])',
    [staffId, vehicleIds]
  );
  await logActivity(req, req.account!.id, 'vehicles_bulk_assigned', `Assigned ${rowCount} vehicles to staff ID ${staffId || 'None'}`);
  res.json({ ok: true, count: rowCount });
}));
app.patch('/api/vehicles/:id/approval', requireAccount, requireRole('admin'), asyncRoute(async (req,res) => {
  const status=String(req.body?.status||'');
  if(!['approved','rejected'].includes(status)) return res.status(400).json({error:'Choose approved or rejected.'});
  const {rows}=await pool.query('UPDATE vehicles SET approval_status=$1,updated_at=NOW() WHERE id=$2 RETURNING id,vehicle_number,approval_status,customer_id',[status,req.params.id]);
  if(!rows[0]) return res.status(404).json({error:'Vehicle not found.'});
  if(rows[0].customer_id)void notifyCustomer(rows[0].customer_id,status==='approved'?'Vehicle approved':'Vehicle not approved',status==='approved'?`${rows[0].vehicle_number} is approved. Your JMR downloads are ready.`:`${rows[0].vehicle_number} could not be approved. Contact JMR for details.`,{type:'vehicle',vehicle_id:String(rows[0].id)});
  await logActivity(req, req.account!.id, 'vehicle_approval_updated', `${status.toUpperCase()} vehicle ${rows[0].vehicle_number}`);
  res.json({vehicle:rows[0]});
}));

app.get('/api/public/vehicles/status', asyncRoute(async (req, res) => {
  const plate = String(req.query.vehicle || '').trim().toUpperCase().replace(/\s+/g, '');
  if (!plate || !/^[A-Z0-9-]{4,20}$/.test(plate)) {
    return res.status(400).json({ error: 'Enter a valid registration number.' });
  }
  const { rows } = await pool.query(
    `SELECT vehicle_number, registering_authority, vehicle_class, fuel_type, emission_norm, registration_date, vehicle_status,
            fitness_valid_until, insurance_valid_until, tax_valid_until, permit_valid_until,
            national_permit_valid_until, pucc_valid_until, lmv_mcmg_valid_until, transport_valid_until
     FROM vehicles
     WHERE upper(replace(vehicle_number, ' ', '')) = $1 AND approval_status = 'approved' AND deleted_at IS NULL`,
    [plate]
  );
  if (!rows[0]) return res.status(404).json({ error: 'Vehicle not found or not approved.' });

  const docs = [
    { name: 'Insurance', date: rows[0].insurance_valid_until },
    { name: 'Fitness certificate', date: rows[0].fitness_valid_until },
    { name: 'Road tax', date: rows[0].tax_valid_until },
    { name: 'PUC certificate', date: rows[0].pucc_valid_until },
    { name: 'Permit', date: rows[0].permit_valid_until },
    { name: 'National permit', date: rows[0].national_permit_valid_until },
    { name: 'Driving licence validity', date: rows[0].lmv_mcmg_valid_until },
    { name: 'Transport validity', date: rows[0].transport_valid_until },
  ];

  const now = new Date();
  now.setHours(0, 0, 0, 0);

  const compliance = docs.map(d => {
    if (!d.date) return { name: d.name, date: null, status: 'unset', label: 'Not set' };
    const exp = new Date(d.date);
    exp.setHours(0, 0, 0, 0);
    const diff = Math.round((exp.getTime() - now.getTime()) / (1000 * 60 * 60 * 24));
    let status = 'valid';
    let label = 'Valid';
    if (diff < 0) { status = 'expired'; label = 'Expired'; }
    else if (diff <= 1) { status = 'critical'; label = diff === 0 ? 'Expires today' : 'Expires tomorrow'; }
    else if (diff <= 7) { status = 'urgent'; label = `Expires in ${diff} days`; }
    else if (diff <= 30) { status = 'warning'; label = `Expires in ${diff} days`; }
    return { name: d.name, date: d.date, days_left: diff, status, label };
  });

  res.json({
    vehicle: {
      vehicle_number: rows[0].vehicle_number,
      vehicle_class: rows[0].vehicle_class,
      fuel_type: rows[0].fuel_type,
      emission_norm: rows[0].emission_norm,
      registering_authority: rows[0].registering_authority,
      registration_date: rows[0].registration_date,
      vehicle_status: rows[0].vehicle_status,
    },
    compliance,
  });
}));

app.post('/api/vehicles/:id/verify-vahan', requireAccount, requireRole('admin', 'staff'), asyncRoute(async (req, res) => {
  if (!(await canManageVehicle(req, req.params.id))) return res.status(404).json({ error: 'Vehicle not found or not assigned to you.' });
  const result = await verifyVehicleWithVahan(req.params.id as string, req.account!.id);
  await logActivity(req, req.account!.id, 'vehicle_vahan_verified', `Ran Vahan verification for vehicle ID ${req.params.id}: ${result.status}`);
  res.json(result);
}));

app.post('/api/vehicles/:id/accept-vahan', requireAccount, requireRole('admin', 'staff'), asyncRoute(async (req, res) => {
  if (!(await canManageVehicle(req, req.params.id))) return res.status(404).json({ error: 'Vehicle not found or not assigned to you.' });
  const { rows } = await pool.query('SELECT vahan_data, vehicle_number FROM vehicles WHERE id = $1', [req.params.id]);
  const rc = mapRcRecord(rows[0]?.vahan_data);
  if (rc.vehicle_number && !rcMatchesVehicle(rc, rows[0].vehicle_number)) {
    return res.status(409).json({ error: `The stored Vahan record is for ${rc.vehicle_number}, not ${rows[0].vehicle_number}. Run "Verify Vahan" again.` });
  }
  delete rc.vehicle_number; // the registration number is the vehicle's identity and is never overwritten
  const keys = Object.keys(rc);
  if (!keys.length) return res.status(400).json({ error: 'No Vahan data available to accept for this vehicle. Run "Verify Vahan" first.' });
  const sets = keys.map((k, n) => `${k} = $${n + 2}`);
  const updateRes = await pool.query(
    `UPDATE vehicles SET ${[...sets, "perione_status = 'verified'", 'perione_verified_at = NOW()', 'updated_at = NOW()'].join(', ')}
     WHERE id = $1 RETURNING id, vehicle_number, owner_name, perione_status`,
    [req.params.id, ...keys.map(k => rc[k])]);
  await logActivity(req, req.account!.id, 'vehicle_vahan_accepted', `Accepted Vahan values for ${updateRes.rows[0]?.vehicle_number}: ${keys.length} fields`);
  if (updateRes.rows[0]) await autoApproveIfReady(req.params.id as string);
  res.json({ vehicle: updateRes.rows[0], updated_fields: keys });
}));

app.get('/api/vehicles/:id/vahan-raw', requireAccount, requireRole('admin'), asyncRoute(async (req, res) => {
  const { rows } = await pool.query('SELECT id, vehicle_number, vahan_data, vahan_checked_at FROM vehicles WHERE id = $1', [req.params.id]);
  if (!rows[0]) return res.status(404).json({ error: 'Vehicle not found.' });
  res.json({ vehicle_number: rows[0].vehicle_number, vahan_checked_at: rows[0].vahan_checked_at, raw_response: rows[0].vahan_data });
}));

app.get('/api/customers', requireAccount, requireRole('admin', 'staff'), asyncRoute(async (req, res) => {
  const term = `%${String(req.query.search || '').trim().slice(0, 80)}%`;
  const { rows } = await pool.query(`SELECT a.id, a.full_name, a.email, a.phone, a.status, a.created_at,
    COUNT(DISTINCT v.id)::int AS vehicle_count, COUNT(DISTINCT t.id) FILTER (WHERE t.status='success')::int AS successful_payments
    FROM accounts a LEFT JOIN vehicles v ON v.customer_id=a.id LEFT JOIN transactions t ON t.customer_id=a.id
    WHERE a.role='customer' AND (a.full_name ILIKE $1 OR a.email ILIKE $1 OR COALESCE(a.phone,'') ILIKE $1)
      AND ($2='admin' OR EXISTS(SELECT 1 FROM vehicles av WHERE av.customer_id=a.id AND av.assigned_staff_id=$3))
    GROUP BY a.id ORDER BY a.created_at DESC LIMIT 100`, [term,req.account!.role,req.account!.id]);
  res.json({ items: rows });
}));
app.get('/api/customers/export', requireAccount, requireRole('admin'), asyncRoute(async (_req, res) => {
  const { rows } = await pool.query(`
    SELECT a.id, a.full_name, a.email, a.phone, a.status, a.created_at,
           COUNT(DISTINCT v.id)::int AS vehicle_count,
           COUNT(DISTINCT t.id) FILTER (WHERE t.status='success')::int AS successful_payments
    FROM accounts a
    LEFT JOIN vehicles v ON v.customer_id = a.id
    LEFT JOIN transactions t ON t.customer_id = a.id
    WHERE a.role = 'customer'
    GROUP BY a.id ORDER BY a.created_at DESC
  `);
  const headers = ['ID', 'Full Name', 'Email', 'Phone', 'Status', 'Vehicles', 'Payments', 'Registered On'];
  const lines = [headers.join(',')];
  for (const r of rows) {
    lines.push([
      r.id,
      `"${(r.full_name || '').replace(/"/g, '""')}"`,
      `"${(r.email || '').replace(/"/g, '""')}"`,
      `"${r.phone || ''}"`,
      r.status,
      r.vehicle_count,
      r.successful_payments,
      `"${new Date(r.created_at).toISOString()}"`
    ].join(','));
  }
  res.setHeader('Content-Type', 'text/csv');
  res.setHeader('Content-Disposition', 'attachment; filename="customers_export.csv"');
  res.send(lines.join('\n'));
}));
app.get('/api/customers/:id', requireAccount, requireRole('admin', 'staff'), asyncRoute(async (req, res) => {
  const { rows: acc } = await pool.query(
    `SELECT id, full_name, email, phone, status, created_at, terms_accepted_at, whatsapp_opt_in FROM accounts a WHERE id = $1 AND role = 'customer'
       AND ($2 = 'admin' OR EXISTS(SELECT 1 FROM vehicles v WHERE v.customer_id = a.id AND v.assigned_staff_id = $3 AND v.deleted_at IS NULL))`,
    [req.params.id, req.account!.role, req.account!.id]
  );
  if (!acc[0]) return res.status(404).json({ error: 'Customer not found.' });

  const { rows: vehicles } = await pool.query(
    `SELECT v.*, sa.full_name AS assigned_staff_name
     FROM vehicles v LEFT JOIN accounts sa ON sa.id = v.assigned_staff_id
     WHERE v.customer_id = $1 AND v.deleted_at IS NULL AND ($2 = 'admin' OR v.assigned_staff_id = $3) ORDER BY v.created_at DESC`,
    [req.params.id, req.account!.role, req.account!.id]
  );

  const { rows: payments } = await pool.query(
    `SELECT t.id, t.reference, t.amount, t.currency, t.status, t.payment_type, t.method, t.created_at, v.vehicle_number
     FROM transactions t LEFT JOIN vehicles v ON v.id = t.vehicle_id
     WHERE t.customer_id = $1 ORDER BY t.created_at DESC LIMIT 50`,
    [req.params.id]
  );

  const { rows: activity } = await pool.query(
    `SELECT action, description, created_at FROM activity_logs WHERE account_id = $1 ORDER BY created_at DESC LIMIT 30`,
    [req.params.id]
  );

  res.json({
    customer: acc[0],
    vehicles,
    payments,
    activity,
  });
}));
app.post('/api/customers/:id/password', requireAccount, requireRole('admin'), asyncRoute(async (req, res) => {
  const newPassword = String(req.body?.password || '');
  if (newPassword.length < minPasswordLength('customer') || newPassword.length > 200) return res.status(400).json({ error: `Password must be at least ${minPasswordLength('customer')} characters long.` });
  const pwHash = await bcrypt.hash(newPassword, 12);
  const { rowCount } = await pool.query(
    "UPDATE accounts SET password_hash = $1, updated_at = NOW() WHERE id = $2 AND role = 'customer'",
    [pwHash, req.params.id]
  );
  if (!rowCount) return res.status(404).json({ error: 'Customer not found.' });
  await pool.query('DELETE FROM auth_sessions WHERE account_id = $1', [req.params.id]);
  await logActivity(req, req.account!.id, 'customer_password_reset_by_admin', `Reset password for customer ID ${req.params.id}`);
  res.json({ ok: true, message: 'Password updated successfully.' });
}));
app.get('/api/team', requireAccount, requireRole('admin'), asyncRoute(async (_req, res) => {
  const { rows } = await pool.query(`SELECT a.id, a.full_name, a.email, a.phone, a.role, a.status, a.territory, a.last_login_at, a.created_at,
    (SELECT COUNT(*) FROM vehicles v WHERE v.assigned_staff_id=a.id AND v.deleted_at IS NULL)::int AS assigned_vehicles
    FROM accounts a WHERE a.role IN ('admin','staff') ORDER BY a.role, a.full_name`);
  res.json({ items: rows });
}));
app.patch('/api/accounts/:id/status', requireAccount, requireRole('admin'), asyncRoute(async (req,res) => {
  const status=String(req.body?.status||'');
  if(!['active','inactive','blocked'].includes(status)) return res.status(400).json({error:'Choose an available account status.'});
  if(String(req.account!.id)===req.params.id && status!=='active') return res.status(400).json({error:'You cannot deactivate your own account.'});
  const {rows}=await pool.query(`UPDATE accounts SET status=$1,updated_at=NOW() WHERE id=$2 AND role IN ('admin','staff','customer') RETURNING id,full_name,status`,[status,req.params.id]);
  if(!rows[0]) return res.status(404).json({error:'Account not found.'});
  res.json({account:rows[0]});
}));
app.post('/api/team', requireAccount, requireRole('admin'), asyncRoute(async (req, res) => {
  const name = String(req.body?.full_name || '').trim(), email = String(req.body?.email || '').trim().toLowerCase();
  const password = String(req.body?.password || ''), phone = String(req.body?.phone || '').trim();
  if (name.length < 2 || name.length > 180 || !/^\S+@\S+\.\S+$/.test(email) || password.length < 12) return res.status(400).json({ error: 'Provide a name, valid email, and password of at least 12 characters.' });
  const passwordHash = await bcrypt.hash(password, 12);
  const { rows } = await pool.query(`INSERT INTO accounts (full_name,email,phone,password_hash,role) VALUES ($1,$2,$3,$4,'staff') RETURNING id,full_name,email,phone,role,status`, [name,email,phone || null,passwordHash]);
  res.status(201).json({ account: rows[0] });
}));
/** Admin edits a staff member: name, email, mobile, territory, status and (optionally) a new password. */
app.patch('/api/team/:id', requireAccount, requireRole('admin'), asyncRoute(async (req, res) => {
  if (!/^\d+$/.test(String(req.params.id))) return res.status(404).json({ error: 'Staff member not found.' });
  const current = (await pool.query("SELECT id,full_name,email,phone,territory,status FROM accounts WHERE id=$1 AND role='staff'", [req.params.id])).rows[0];
  if (!current) return res.status(404).json({ error: 'Staff member not found.' });
  const name = req.body?.full_name === undefined ? current.full_name : String(req.body.full_name).trim();
  const email = req.body?.email === undefined ? current.email : String(req.body.email).trim().toLowerCase();
  const rawPhone = req.body?.phone === undefined ? (current.phone || '') : String(req.body.phone).trim();
  const territory = req.body?.territory === undefined ? (current.territory || '') : String(req.body.territory).trim();
  const status = req.body?.status === undefined ? current.status : String(req.body.status);
  const password = String(req.body?.password || '');
  if (name.length < 2 || name.length > 180) return res.status(400).json({ error: 'Enter a name of 2 to 180 characters.' });
  if (!/^\S+@\S+\.\S+$/.test(email) || email.length > 254) return res.status(400).json({ error: 'Enter a valid email address.' });
  const local = rawPhone ? normalizeMobile(rawPhone) : '';
  const phone = local ? `+91${local}` : null;
  if (rawPhone && !local) return res.status(400).json({ error: 'Enter a valid 10-digit mobile number.' });
  if (territory.length > 180) return res.status(400).json({ error: 'Territory must be 180 characters or fewer.' });
  if (!['active', 'inactive', 'blocked'].includes(status)) return res.status(400).json({ error: 'Choose an available status.' });
  if (password && (password.length < 12 || password.length > 200)) return res.status(400).json({ error: 'The new password must be at least 12 characters.' });
  try {
    const { rows } = await pool.query(`UPDATE accounts SET full_name=$1,email=$2,phone=$3,territory=$4,status=$5,
      password_hash=COALESCE($6,password_hash),updated_at=NOW() WHERE id=$7 AND role='staff'
      RETURNING id,full_name,email,phone,role,status,territory`,
      [name, email, phone, territory, status, password ? await bcrypt.hash(password, 12) : null, req.params.id]);
    // A new password or a status other than active ends the staff member's open sessions.
    if (password || status !== 'active') await pool.query('DELETE FROM auth_sessions WHERE account_id=$1', [req.params.id]);
    if (status !== 'active') await pool.query("UPDATE renewal_requests SET assigned_staff_id=NULL,status=CASE WHEN status='assigned' THEN 'new' ELSE status END,updated_at=NOW() WHERE assigned_staff_id=$1 AND status IN ('new','assigned','in_progress')", [req.params.id]);
    await logActivity(req, req.account!.id, 'staff_updated', `Updated staff member ${rows[0].full_name}${password ? ' (password reset)' : ''}`);
    res.json({ account: rows[0] });
  } catch (error: any) {
    if (error?.code === '23505') return res.status(409).json({ error: 'Another account already uses this email address.' });
    throw error;
  }
}));

/** Admin deletes a staff member. Their vehicles and open renewal requests become unassigned; history keeps the records. */
app.delete('/api/team/:id', requireAccount, requireRole('admin'), asyncRoute(async (req, res) => {
  if (!/^\d+$/.test(String(req.params.id))) return res.status(404).json({ error: 'Staff member not found.' });
  if (String(req.account!.id) === req.params.id) return res.status(400).json({ error: 'You cannot delete your own account.' });
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    const staff = (await client.query("SELECT id,full_name FROM accounts WHERE id=$1 AND role='staff' FOR UPDATE", [req.params.id])).rows[0];
    if (!staff) { await client.query('ROLLBACK'); return res.status(404).json({ error: 'Staff member not found.' }); }
    const vehicles = await client.query('UPDATE vehicles SET assigned_staff_id=NULL,updated_at=NOW() WHERE assigned_staff_id=$1', [staff.id]);
    await client.query("UPDATE renewal_requests SET assigned_staff_id=NULL,status=CASE WHEN status='assigned' THEN 'new' ELSE status END,updated_at=NOW() WHERE assigned_staff_id=$1", [staff.id]);
    await client.query('DELETE FROM accounts WHERE id=$1', [staff.id]);
    await client.query('COMMIT');
    await logActivity(req, req.account!.id, 'staff_deleted', `Deleted staff member ${staff.full_name}; ${vehicles.rowCount} vehicle(s) unassigned`);
    res.json({ deleted: true, unassigned_vehicles: vehicles.rowCount });
  } catch (error) {
    await client.query('ROLLBACK').catch(() => undefined);
    throw error;
  } finally {
    client.release();
  }
}));

/** Admin alert number: gets a WhatsApp (or SMS) when a customer submits a manual payment. */
app.get('/api/settings/admin-alerts', requireAccount, requireRole('admin'), asyncRoute(async (_req, res) => res.json(await adminAlertSettings())));
app.patch('/api/settings/admin-alerts', requireAccount, requireRole('admin'), asyncRoute(async (req, res) => {
  const rawPhone = String(req.body?.phone || '').trim(), template = String(req.body?.template || '').trim();
  const local = rawPhone ? normalizeMobile(rawPhone) : '';
  const phone = local ? `+91${local}` : '';
  if (rawPhone && !local) return res.status(400).json({ error: 'Enter a valid 10-digit mobile number.' });
  if (template && !/^[A-Za-z0-9_-]{2,100}$/.test(template)) return res.status(400).json({ error: 'Enter a valid approved WhatsApp template name.' });
  for (const [key, value] of [['admin_alert_phone', phone], ['admin_alert_template', template]] as const) {
    await pool.query(`INSERT INTO settings(key,value,updated_by) VALUES($1,$2::jsonb,$3) ON CONFLICT(key) DO UPDATE SET value=EXCLUDED.value,updated_by=EXCLUDED.updated_by,updated_at=NOW()`, [key, JSON.stringify(value), req.account!.id]);
  }
  await logActivity(req, req.account!.id, 'settings_updated', 'Updated the admin payment alert number');
  res.json(await adminAlertSettings());
}));

type AlertDocument = { key: string; name: string; expires_on: string; days_left: number; band: string; template: string };

/** The vehicle's dated documents, most urgent first, each with the WhatsApp template its urgency picks. */
async function vehicleAlertOptions(vehicleId: string) {
  const vehicle = (await pool.query(`SELECT v.*,a.whatsapp_opt_in FROM vehicles v LEFT JOIN accounts a ON a.id=v.customer_id WHERE v.id=$1 AND v.deleted_at IS NULL`, [vehicleId])).rows[0];
  if (!vehicle) return null;
  const { templateMap } = await getAlertSettings();
  const today = istNow().date;
  const documents: AlertDocument[] = [];
  for (const [name, key] of MONITORED_DOCUMENTS) {
    const value = vehicle[key];
    if (!value) continue;
    const expires = value instanceof Date ? `${value.getFullYear()}-${String(value.getMonth() + 1).padStart(2, '0')}-${String(value.getDate()).padStart(2, '0')}` : String(value).slice(0, 10);
    const days = Math.round((Date.parse(`${expires}T00:00:00Z`) - Date.parse(`${today}T00:00:00Z`)) / 86_400_000);
    documents.push({ key, name, expires_on: expires, days_left: days, band: alertBand(days), template: pickTemplateForThreshold(days, templateMap) });
  }
  documents.sort((a, b) => a.days_left - b.days_left);
  const channels = (await pool.query("SELECT channel FROM notification_channels WHERE enabled=true AND channel IN ('whatsapp','sms') ORDER BY channel DESC")).rows.map(r => String(r.channel));
  return { vehicle, documents, channels };
}

app.get('/api/vehicles/:id/alert-options', requireAccount, requireRole('admin', 'staff'), asyncRoute(async (req: AuthRequest, res) => {
  if (!(await canManageVehicle(req, req.params.id))) return res.status(404).json({ error: 'Vehicle not found.' });
  const options = await vehicleAlertOptions(String(req.params.id));
  if (!options) return res.status(404).json({ error: 'Vehicle not found.' });
  const { vehicle, documents, channels } = options;
  res.json({
    vehicle_number: vehicle.vehicle_number, owner_name: vehicle.owner_name || '',
    phones: { primary: vehicle.owner_phone || '', alternate: vehicle.alternate_phone || '' },
    whatsapp_opt_in: vehicle.whatsapp_opt_in !== false, channels, documents,
  });
}));

/** Sends one expiry alert for a vehicle now. The WhatsApp template follows the document's urgency. */
app.post('/api/vehicles/:id/send-alert', requireAccount, requireRole('admin', 'staff'), asyncRoute(async (req: AuthRequest, res) => {
  if (!(await canManageVehicle(req, req.params.id))) return res.status(404).json({ error: 'Vehicle not found.' });
  const options = await vehicleAlertOptions(String(req.params.id));
  if (!options) return res.status(404).json({ error: 'Vehicle not found.' });
  const { vehicle, documents, channels } = options;
  const channel = String(req.body?.channel || 'whatsapp'), which = String(req.body?.phone || 'primary');
  if (!['whatsapp', 'sms'].includes(channel)) return res.status(400).json({ error: 'Choose WhatsApp or SMS.' });
  if (!channels.includes(channel)) return res.status(409).json({ error: `${channel === 'sms' ? 'SMS' : 'WhatsApp'} is not switched on. Set it up under Settings > Messaging.` });
  if (!['primary', 'alternate', 'other'].includes(which)) return res.status(400).json({ error: 'Choose the primary, alternate or another number.' });
  // "other": any 10-digit Indian mobile typed by staff (a driver, fleet manager, family member).
  const other = String(req.body?.other_phone || '').replace(/\D/g, '').replace(/^91(?=\d{10}$)/, '');
  if (which === 'other' && !/^[6-9]\d{9}$/.test(other)) return res.status(400).json({ error: 'Enter a valid 10-digit mobile number.' });
  const destination = String(which === 'other' ? other : which === 'alternate' ? vehicle.alternate_phone || '' : vehicle.owner_phone || '').trim();
  if (!destination) return res.status(400).json({ error: `This vehicle has no ${which} mobile number.` });
  const doc = documents.find(d => d.key === String(req.body?.document_key || '')) || (req.body?.document_key ? null : documents[0]);
  if (!doc) return res.status(400).json({ error: documents.length ? 'Choose one of the vehicle\'s documents.' : 'This vehicle has no document dates to alert about.' });
  const body = (await pool.query("SELECT body FROM message_templates WHERE enabled=true AND channel=$1 AND template_key LIKE '%expiry%' ORDER BY id LIMIT 1", [channel])).rows[0]?.body
    || 'Dear {{owner_name}}, {{document}} for {{vehicle_number}} expires on {{expires_on}}. Please renew promptly.';
  const owner = vehicle.owner_name || 'Vehicle Owner';
  const message = String(body).replaceAll('{{owner_name}}', owner).replaceAll('{{vehicle_number}}', vehicle.vehicle_number)
    .replaceAll('{{document}}', doc.name).replaceAll('{{expires_on}}', displayDate(doc.expires_on));
  const result = await deliverAndLog(channel as 'whatsapp' | 'sms', destination, message, {
    template: channel === 'whatsapp' ? doc.template : undefined,
    params: channel === 'whatsapp' ? [vehicle.vehicle_number, `${doc.name} (${doc.days_left < 0 ? 'expired' : 'expires'} ${displayDate(doc.expires_on)})`] : [],
    sentBy: req.account!.id,
  });
  if (!result.sent) return res.status(424).json({ error: `The alert could not be sent: ${result.error}` });
  await pool.query('UPDATE vehicles SET last_alert_at=NOW() WHERE id=$1', [vehicle.id]);
  if (req.account!.role === 'staff') await creditStaffAlert(req.account!.id, channel);
  await logActivity(req, req.account!.id, 'alert_sent', `Sent ${doc.name} alert for ${vehicle.vehicle_number} by ${channel} to the ${which} number`);
  res.json({ sent: true, channel, destination, document: doc.name, template: channel === 'whatsapp' ? doc.template : null, message });
}));

/** Dashboard: alerts sent in the last 30 days, top staff this month, and the latest alerts. Staff see only their own. */
app.get('/api/dashboard/alerts', requireAccount, requireRole('admin', 'staff'), asyncRoute(async (req: AuthRequest, res) => {
  const admin = req.account!.role === 'admin';
  const scope = admin ? 'TRUE' : 'm.sent_by=$1';
  const values = admin ? [] : [req.account!.id];
  const counts = (await pool.query(`SELECT
      COUNT(*) FILTER(WHERE m.status='sent')::int AS sent,
      COUNT(*) FILTER(WHERE m.status='failed')::int AS failed,
      COUNT(*) FILTER(WHERE m.status='sent' AND m.channel='whatsapp')::int AS whatsapp,
      COUNT(*) FILTER(WHERE m.status='sent' AND m.channel='sms')::int AS sms,
      COUNT(*) FILTER(WHERE m.status='sent' AND m.channel='email')::int AS email
    FROM message_logs m WHERE m.created_at>=NOW()-interval '30 days' AND ${scope}`, values)).rows[0];
  const recent = (await pool.query(`SELECT m.id,m.channel,m.destination,m.message,m.status,COALESCE(m.sent_at,m.created_at) AS at,s.full_name AS sent_by_name
    FROM message_logs m LEFT JOIN accounts s ON s.id=m.sent_by WHERE ${scope} ORDER BY m.created_at DESC LIMIT 6`, values)).rows;
  const topStaff = admin ? (await pool.query(`SELECT a.id,a.full_name,
      (SELECT COUNT(*) FROM vehicles v WHERE v.assigned_staff_id=a.id AND v.deleted_at IS NULL AND v.created_at>=date_trunc('month',CURRENT_DATE))::int AS vehicles_added,
      ((SELECT COUNT(*) FROM message_logs m WHERE m.sent_by=a.id AND m.status='sent' AND m.created_at>=date_trunc('month',CURRENT_DATE))
        + COALESCE((SELECT whatsapp_sent+sms_sent FROM staff_monthly_performance p WHERE p.staff_id=a.id AND p.month=EXTRACT(MONTH FROM CURRENT_DATE) AND p.year=EXTRACT(YEAR FROM CURRENT_DATE)),0))::int AS alerts_sent,
      (SELECT COUNT(*) FROM renewal_requests r WHERE r.assigned_staff_id=a.id AND r.status='completed' AND r.updated_at>=date_trunc('month',CURRENT_DATE))::int AS renewals_completed
    FROM accounts a WHERE a.role='staff' AND a.status='active'
    ORDER BY vehicles_added DESC, alerts_sent DESC, a.full_name LIMIT 5`)).rows : [];
  res.json({ last_30_days: counts, recent, top_staff: topStaff });
}));

/** Public compliance status PDF for an approved vehicle (no owner or contact details). */
app.get('/api/public/vehicles/:number/compliance.pdf', asyncRoute(async (req, res) => {
  const number = String(req.params.number || '').trim().toUpperCase().replace(/\s+/g, '');
  if (!/^[A-Z0-9-]{4,20}$/.test(number)) return res.status(400).json({ error: 'Enter a valid vehicle registration number.' });
  const { rows } = await pool.query(`SELECT vehicle_number,registering_authority,vehicle_class,fuel_type,vehicle_status,
      fitness_valid_until,insurance_valid_until,tax_valid_until,tax_valid_until_text,permit_valid_until,national_permit_valid_until,pucc_valid_until
    FROM vehicles WHERE upper(replace(vehicle_number,' ',''))=$1 AND approval_status='approved' AND deleted_at IS NULL`, [number]);
  if (!rows[0]) return res.status(404).json({ error: 'Vehicle was not found or is not yet approved.' });
  const { branding, logo } = await loadBranding();
  const pdf = await buildCompliancePdf(rows[0], branding, logo, branding.site_url || fallbackSiteUrl());
  res.setHeader('Content-Type', 'application/pdf');
  res.setHeader('Content-Disposition', `attachment; filename="${number}-compliance-status.pdf"`);
  res.setHeader('Cache-Control', 'no-store');
  res.send(pdf);
}));
app.get('/api/payments', requireAccount, requireRole('admin'), asyncRoute(async (req, res) => {
  const status = String(req.query.status || ''), values: unknown[] = [];
  let where = 'TRUE';
  if (['pending','success','failed','rejected','refunded'].includes(status)) { values.push(status); where = `t.status=$1`; }
  const { rows } = await pool.query(`SELECT t.id,t.reference,t.payment_type,t.amount,t.currency,t.status,t.method,t.manual_utr,t.manual_proof_url,(t.manual_proof_data IS NOT NULL) AS has_proof,t.created_at,
    a.full_name AS customer_name,a.email AS customer_email,v.vehicle_number
    FROM transactions t LEFT JOIN accounts a ON a.id=t.customer_id LEFT JOIN vehicles v ON v.id=t.vehicle_id
    WHERE ${where} ORDER BY t.created_at DESC LIMIT 100`, values);
  res.json({ items: rows });
}));
app.get('/api/legal', asyncRoute(async (_req,res)=>{
  const {rows}=await pool.query("SELECT key,value FROM settings WHERE key IN ('terms_conditions','privacy_policy','refund_policy')");
  res.json(Object.fromEntries(rows.map(row=>[row.key,row.value])));
}));
app.get('/api/settings/legal', requireAccount, requireRole('admin'), asyncRoute(async (_req,res)=>{
  const {rows}=await pool.query("SELECT key,value FROM settings WHERE key IN ('terms_conditions','privacy_policy','refund_policy')");
  res.json(Object.fromEntries(rows.map(row=>[row.key,row.value])));
}));
app.patch('/api/settings/legal', requireAccount, requireRole('admin'), asyncRoute(async(req,res)=>{
  const keys=['terms_conditions','privacy_policy','refund_policy'] as const;
  const payload:Record<string,string>={};
  for(const key of keys){const value=String(req.body?.[key]||'');if(value.length>30000)return res.status(400).json({error:'Policy text is too long.'});payload[key]=value.trim();}
  for(const key of keys) await pool.query(`INSERT INTO settings(key,value,updated_by) VALUES($1,$2::jsonb,$3)
    ON CONFLICT(key) DO UPDATE SET value=EXCLUDED.value,updated_by=EXCLUDED.updated_by,updated_at=NOW()`,[key,JSON.stringify(payload[key]),req.account!.id]);
  res.json(payload);
}));
// Support contacts shown to customers in the app (Home → Help, Profile → Help & support). Set by the admin.
const SUPPORT_CONTACT_KEYS=['phone','whatsapp_number','whatsapp_group_url','whatsapp_channel_url','email','hours','address','share_link'] as const;
type SupportContacts=Record<typeof SUPPORT_CONTACT_KEYS[number],string>;
async function loadSupportContacts():Promise<SupportContacts>{
  const row=(await pool.query("SELECT value FROM settings WHERE key='support_contacts'")).rows[0];
  const v=row?.value&&typeof row.value==='object'?row.value:{};
  return Object.fromEntries(SUPPORT_CONTACT_KEYS.map(k=>[k,typeof v[k]==='string'?v[k]:''])) as SupportContacts;
}
app.get('/api/public/support-contacts', asyncRoute(async (_req,res)=>{
  res.setHeader('Cache-Control','no-store');
  const {branding}=await loadBranding();
  res.json({...await loadSupportContacts(),site_url:branding.site_url||fallbackSiteUrl()});
}));
app.get('/api/settings/support-contacts', requireAccount, requireRole('admin'), asyncRoute(async (_req,res)=>{res.json(await loadSupportContacts());}));
app.patch('/api/settings/support-contacts', requireAccount, requireRole('admin'), asyncRoute(async(req,res)=>{
  const b=req.body||{},clean=(k:string,max:number)=>String(b[k]??'').trim().slice(0,max);
  const digits=(k:string)=>clean(k,20).replace(/[^\d+]/g,'');
  const out:SupportContacts={phone:digits('phone'),whatsapp_number:digits('whatsapp_number'),whatsapp_group_url:clean('whatsapp_group_url',300),
    whatsapp_channel_url:clean('whatsapp_channel_url',300),email:clean('email',120),hours:clean('hours',120),address:clean('address',300),share_link:clean('share_link',300)};
  for(const k of ['phone','whatsapp_number'] as const){const n=out[k].replace(/\D/g,'');if(out[k]&&(n.length<10||n.length>13))return res.status(400).json({error:`Enter the ${k==='phone'?'contact number':'WhatsApp number'} with 10 digits, or with the country code (for example 919876543210).`});}
  if(out.whatsapp_group_url&&!/^https:\/\/chat\.whatsapp\.com\/[A-Za-z0-9]+/.test(out.whatsapp_group_url))return res.status(400).json({error:'The WhatsApp group link should look like https://chat.whatsapp.com/AbCdEf123.'});
  if(out.whatsapp_channel_url&&!/^https:\/\/(www\.)?whatsapp\.com\/channel\/[A-Za-z0-9]+/.test(out.whatsapp_channel_url))return res.status(400).json({error:'The WhatsApp channel link should look like https://whatsapp.com/channel/AbCdEf123.'});
  if(out.share_link&&!/^https:\/\/\S+$/.test(out.share_link))return res.status(400).json({error:'The app link should be a full https:// address, for example your Play Store page.'});
  if(out.email&&!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(out.email))return res.status(400).json({error:'Enter a valid support email address.'});
  await pool.query(`INSERT INTO settings(key,value,updated_by) VALUES('support_contacts',$1::jsonb,$2)
    ON CONFLICT(key) DO UPDATE SET value=EXCLUDED.value,updated_by=EXCLUDED.updated_by,updated_at=NOW()`,[JSON.stringify(out),req.account!.id]);
  res.json(out);
}));
export const DEFAULT_RENEWAL_FEES: Record<string, number> = {
  'Insurance': 500,
  'Fitness certificate': 1000,
  'Road tax': 500,
  'PUC certificate': 100,
  'Permit': 1500,
  'National permit': 2500,
  'Transport certificate': 500,
  'LMV / MC / MG': 500,
};

async function getRenewalFees(): Promise<Record<string, number>> {
  const row = (await pool.query("SELECT value FROM settings WHERE key='document_renewal_fees'")).rows[0];
  if (!row?.value || typeof row.value !== 'object') return { ...DEFAULT_RENEWAL_FEES };
  return { ...DEFAULT_RENEWAL_FEES, ...row.value };
}

async function getDocumentDownloadFees(): Promise<{ rc_download_fee: number; dl_download_fee: number }> {
  const { rows } = await pool.query("SELECT key,value FROM settings WHERE key IN ('rc_download_fee','dl_download_fee')");
  const map = Object.fromEntries(rows.map(r => [r.key, r.value]));
  return {
    rc_download_fee: Math.max(0, Number(map.rc_download_fee ?? 25)),
    dl_download_fee: Math.max(0, Number(map.dl_download_fee ?? 25)),
  };
}

async function resolvePaymentFee(purpose: string | undefined, renewalDocKey: string | undefined, docKeys?: string[]): Promise<number> {
  if (purpose === 'rc_download') {
    return (await getDocumentDownloadFees()).rc_download_fee;
  }
  if (purpose === 'dl_download' || purpose === 'my_licence_download') {
    return (await getDocumentDownloadFees()).dl_download_fee;
  }
  if (purpose === 'registration') {
    const regFee = (await pool.query("SELECT value FROM settings WHERE key='vehicle_registration_fee'")).rows[0]?.value;
    return Number(regFee ?? 50);
  }
  const fees = await getRenewalFees();
  if (Array.isArray(docKeys) && docKeys.length > 0) {
    let sum = 0;
    for (const k of docKeys) {
      sum += Number(fees[k] ?? 500);
    }
    return sum;
  }
  if (renewalDocKey) {
    if (fees[renewalDocKey] !== undefined) return Number(fees[renewalDocKey]);
  }
  const defaultFee = (await pool.query("SELECT value FROM settings WHERE key='vehicle_registration_fee'")).rows[0]?.value;
  return Number(defaultFee ?? 50);
}

app.get('/api/settings/payment-info', asyncRoute(async (req, res)=>{
  const {rows}=await pool.query("SELECT key,value FROM settings WHERE key IN ('vehicle_registration_fee','payment_instructions','manual_payments_enabled','document_renewal_fees','rc_download_fee','dl_download_fee')");
  const values=Object.fromEntries(rows.map(row=>[row.key,row.value]));
  const gateway=await pool.query("SELECT enabled,gateway_provider FROM integration_configs WHERE service_key='payment_gateway'");
  const renewalFees = { ...DEFAULT_RENEWAL_FEES, ...(typeof values.document_renewal_fees === 'object' && values.document_renewal_fees ? values.document_renewal_fees : {}) };
  const doc = String(req.query.document || '');
  const docsParam = req.query.documents ? String(req.query.documents).split(',').map(s=>s.trim()).filter(Boolean) : undefined;
  const purpose = String(req.query.purpose || '');
  const applicableFee = await resolvePaymentFee(purpose || undefined, doc || undefined, docsParam);
  res.json({
    registration_fee:(await registrationFee()).enabled?(await registrationFee()).amount:0,
    fee: applicableFee,
    base_fee: Number(values.vehicle_registration_fee??50),
    rc_download_fee: Math.max(0, Number(values.rc_download_fee ?? 25)),
    dl_download_fee: Math.max(0, Number(values.dl_download_fee ?? 25)),
    renewal_fees: renewalFees,
    instructions:values.payment_instructions??{},
    manual_enabled:values.manual_payments_enabled!==false,
    gateway:{enabled:Boolean(gateway.rows[0]?.enabled),provider:gateway.rows[0]?.gateway_provider}
  });
}));
app.get('/api/settings/payment-info/admin', requireAccount, requireRole('admin'), asyncRoute(async (_req,res)=>{
  const {rows}=await pool.query("SELECT key,value FROM settings WHERE key IN ('vehicle_registration_fee','payment_instructions','manual_payments_enabled','document_renewal_fees','rc_download_fee','dl_download_fee')");
  const values=Object.fromEntries(rows.map(row=>[row.key,row.value]));
  const renewalFees = { ...DEFAULT_RENEWAL_FEES, ...(typeof values.document_renewal_fees === 'object' && values.document_renewal_fees ? values.document_renewal_fees : {}) };
  res.json({
    fee:Number(values.vehicle_registration_fee??50),
    rc_download_fee: Math.max(0, Number(values.rc_download_fee ?? 25)),
    dl_download_fee: Math.max(0, Number(values.dl_download_fee ?? 25)),
    renewal_fees: renewalFees,
    instructions:values.payment_instructions??{},
    registration_fee_enabled:(await pool.query("SELECT value FROM settings WHERE key='registration_fee_enabled'")).rows[0]?.value!==false,
    manual_payments_enabled:values.manual_payments_enabled!==false
  });
}));
app.patch('/api/settings/payment-info', requireAccount, requireRole('admin'), asyncRoute(async(req,res)=>{
  const fee=Number(req.body?.fee), input=req.body?.instructions||{};
  if(!Number.isFinite(fee)||fee<0||fee>1000000) return res.status(400).json({error:'Enter a valid registration fee.'});
  const instructions={payee_name:String(input.payee_name||'').trim().slice(0,120),upi_id:String(input.upi_id||'').trim().slice(0,120),bank_name:String(input.bank_name||'').trim().slice(0,120),account_number:String(input.account_number||'').trim().slice(0,40),ifsc:String(input.ifsc||'').trim().toUpperCase().slice(0,20)};
  await pool.query(`INSERT INTO settings(key,value,updated_by) VALUES('vehicle_registration_fee',$1::jsonb,$2)
    ON CONFLICT(key) DO UPDATE SET value=EXCLUDED.value,updated_by=EXCLUDED.updated_by,updated_at=NOW()`,[JSON.stringify(fee),req.account!.id]);
  await pool.query(`INSERT INTO settings(key,value,updated_by) VALUES('payment_instructions',$1::jsonb,$2)
    ON CONFLICT(key) DO UPDATE SET value=EXCLUDED.value,updated_by=EXCLUDED.updated_by,updated_at=NOW()`,[JSON.stringify(instructions),req.account!.id]);
  if (typeof req.body?.registration_fee_enabled === 'boolean') {
    await pool.query("INSERT INTO settings(key,value,updated_by) VALUES('registration_fee_enabled',$1::jsonb,$2) ON CONFLICT(key) DO UPDATE SET value=EXCLUDED.value,updated_by=EXCLUDED.updated_by,updated_at=NOW()", [JSON.stringify(req.body.registration_fee_enabled), req.account!.id]);
  }
  if (typeof req.body?.manual_payments_enabled === 'boolean') {
    await pool.query("INSERT INTO settings(key,value,updated_by) VALUES('manual_payments_enabled',$1::jsonb,$2) ON CONFLICT(key) DO UPDATE SET value=EXCLUDED.value,updated_by=EXCLUDED.updated_by,updated_at=NOW()", [JSON.stringify(req.body.manual_payments_enabled), req.account!.id]);
  }
  if (req.body?.renewal_fees && typeof req.body.renewal_fees === 'object') {
    const cleanFees: Record<string, number> = {};
    for (const [k, v] of Object.entries(req.body.renewal_fees)) {
      const num = Number(v);
      if (Number.isFinite(num) && num >= 0) cleanFees[k] = Math.round(num);
    }
    await pool.query("INSERT INTO settings(key,value,updated_by) VALUES('document_renewal_fees',$1::jsonb,$2) ON CONFLICT(key) DO UPDATE SET value=EXCLUDED.value,updated_by=EXCLUDED.updated_by,updated_at=NOW()", [JSON.stringify(cleanFees), req.account!.id]);
  }
  if (req.body?.rc_download_fee !== undefined) {
    const rcFee = Number(req.body.rc_download_fee);
    if (!Number.isFinite(rcFee) || rcFee < 0 || rcFee > 100000) return res.status(400).json({ error: 'Enter a valid RC download fee.' });
    await pool.query("INSERT INTO settings(key,value,updated_by) VALUES('rc_download_fee',$1::jsonb,$2) ON CONFLICT(key) DO UPDATE SET value=EXCLUDED.value,updated_by=EXCLUDED.updated_by,updated_at=NOW()", [JSON.stringify(Math.round(rcFee)), req.account!.id]);
  }
  if (req.body?.dl_download_fee !== undefined) {
    const dlFee = Number(req.body.dl_download_fee);
    if (!Number.isFinite(dlFee) || dlFee < 0 || dlFee > 100000) return res.status(400).json({ error: 'Enter a valid DL download fee.' });
    await pool.query("INSERT INTO settings(key,value,updated_by) VALUES('dl_download_fee',$1::jsonb,$2) ON CONFLICT(key) DO UPDATE SET value=EXCLUDED.value,updated_by=EXCLUDED.updated_by,updated_at=NOW()", [JSON.stringify(Math.round(dlFee)), req.account!.id]);
  }
  res.json({fee,instructions});
}));
// ---- Online payments through hosted payment links (works on web, Android and iOS).
async function loadGateway(): Promise<GatewayConfig | null> {
  const config = (await pool.query("SELECT * FROM integration_configs WHERE service_key='payment_gateway' AND enabled=true")).rows[0];
  if (!config) return null;
  let secrets: Record<string, string>;
  try { secrets = JSON.parse(decryptIntegrationSecret(config.gateway_secrets_ciphertext)); } catch { return null; }
  const provider = config.gateway_provider === 'cashfree' ? 'cashfree' : 'razorpay';
  const secret = secrets[provider === 'razorpay' ? 'razorpay_key_secret' : 'cashfree_app_secret'];
  if (!secret || !config.gateway_public_key) return null;
  return { provider, environment: config.gateway_environment === 'live' ? 'live' : 'sandbox', publicKey: String(config.gateway_public_key), secret, apiVersion: String(config.gateway_api_version || '') };
}
async function gatewayForTransaction(tx: any): Promise<GatewayConfig | null> {
  const current = await loadGateway();
  if (current && current.provider === tx.gateway) return current;
  return null;
}
/** Asks the provider for the link's state and records it. Returns the transaction status. */
async function refreshLinkPayment(tx: any): Promise<string> {
  if (tx.status !== 'pending' || tx.payment_type !== 'online' || !tx.provider_order_id) return tx.status;
  const gateway = await gatewayForTransaction(tx);
  if (!gateway) throw new Error('Online payments are not configured, so the payment status cannot be checked.');
  const result = await fetchPaymentLinkStatus(gateway, tx.provider_order_id);
  if (result.state === 'pending') return 'pending';
  const status = result.state === 'paid' ? 'success' : 'failed';
  const { rows } = await pool.query(`UPDATE transactions SET status=$1,provider_payment_id=COALESCE($2,provider_payment_id),method=COALESCE($3,method),updated_at=NOW()
    WHERE id=$4 AND status='pending' RETURNING customer_id,reference`, [status, result.paymentId || null, result.method || null, tx.id]);
  if (rows[0] && status === 'success') await onPaymentConfirmed(tx.id);
  if (rows[0]?.customer_id && status === 'success') void notifyCustomer(rows[0].customer_id, 'Payment received', `Payment ${rows[0].reference} is confirmed. Thank you.`, { type: 'payment' });
  return status;
}
/** Registration fee for customer-added vehicles: amount and whether it is switched on (Settings > Business). */
async function registrationFee(): Promise<{ enabled: boolean; amount: number }> {
  const { rows } = await pool.query("SELECT key, value FROM settings WHERE key IN ('registration_fee_enabled','vehicle_registration_fee')");
  const v = Object.fromEntries(rows.map(r => [r.key, r.value]));
  const amount = Number(v.vehicle_registration_fee ?? 50);
  const enabled = v.registration_fee_enabled !== false && v.registration_fee_enabled !== 'false' && Number.isFinite(amount) && amount > 0;
  return { enabled, amount };
}

/**
 * Runs once when a payment is confirmed (online link, Razorpay/Cashfree checkout, or an admin approving UTR proof):
 * a registration payment marks the vehicle's fee paid (and auto-approves it if it already matched Vahan and that
 * setting is on); a renewal payment moves its renewal request to "in progress".
 */
async function onPaymentConfirmed(transactionId: string | number) {
  const tx = (await pool.query('SELECT id, reference, customer_id, vehicle_id, metadata FROM transactions WHERE id = $1', [transactionId])).rows[0];
  if (!tx) return;
  // Claim the confirmation email once, even if two requests confirm the same payment at the same time.
  const claimed = await pool.query(`UPDATE transactions SET metadata = metadata || '{"confirmation_emailed": true}'::jsonb WHERE id = $1 AND NOT (metadata ? 'confirmation_emailed') RETURNING id`, [tx.id]);
  if (claimed.rows[0]) void sendPaymentEmail(tx.id, 'success');
  const meta = tx.metadata || {};
  if (meta.purpose === 'registration' && tx.vehicle_id) {
    const { rows } = await pool.query(
      `UPDATE vehicles SET registration_fee_status = 'paid', registration_transaction_id = $1, updated_at = NOW()
       WHERE id = $2 AND registration_fee_status = 'unpaid' RETURNING id, vehicle_number, customer_id, perione_status, approval_status`,
      [tx.id, tx.vehicle_id]);
    // Fee settled: approve now if the vehicle already matched Vahan.
    if (rows[0]) await autoApproveIfReady(rows[0].id);
  }
  if (meta.purpose === 'rc_download' && meta.generated_rc_id) {
    await pool.query(
      `UPDATE generated_rcs SET paid = TRUE, transaction_id = $1, updated_at = NOW() WHERE id = $2`,
      [tx.id, meta.generated_rc_id]
    );
  }
  if (meta.purpose === 'my_licence_download' && tx.customer_id) {
    await pool.query(`UPDATE customer_licences SET dl_paid = TRUE, updated_at = NOW() WHERE account_id = $1`, [tx.customer_id]);
  }
  if ((meta.purpose === 'rc_download' || meta.purpose === 'dl_download') && tx.vehicle_id && tx.customer_id) {
    const docKind = meta.purpose === 'dl_download' ? 'dl' : 'rc';
    await pool.query(
      `INSERT INTO document_download_payments(customer_id, vehicle_id, doc_kind, transaction_id)
       VALUES($1, $2, $3, $4) ON CONFLICT(customer_id, vehicle_id, doc_kind) DO UPDATE SET transaction_id = EXCLUDED.transaction_id, paid_at = NOW()`,
      [tx.customer_id, tx.vehicle_id, docKind, tx.id]
    );
  }
  if (meta.purpose === 'wallet_topup' && tx.customer_id) {
    const client = await pool.connect();
    try {
      await client.query('BEGIN');
      const amt = Number(meta.amount ?? 0) || Number((await client.query('SELECT amount FROM transactions WHERE id=$1', [tx.id])).rows[0]?.amount ?? 0);
      if (amt > 0) {
        const updated = (await client.query(
          `UPDATE accounts SET wallet_balance = wallet_balance + $1 WHERE id = $2 RETURNING wallet_balance`,
          [amt, tx.customer_id]
        )).rows[0];
        if (updated) {
          await client.query(
            `INSERT INTO wallet_transactions(customer_id, type, amount, balance_after, description, reference, transaction_id)
             VALUES($1, 'credit', $2, $3, 'Wallet top-up', $4, $5)`,
            [tx.customer_id, amt, updated.wallet_balance, tx.reference, tx.id]
          );
        }
      }
      await client.query('COMMIT');
    } catch (err) {
      await client.query('ROLLBACK');
      throw err;
    } finally {
      client.release();
    }
  }
  if (meta.purpose === 'public_doc' && meta.order_ref) {
    await pool.query(
      `UPDATE public_document_orders SET paid = TRUE, updated_at = NOW() WHERE order_ref = $1`,
      [meta.order_ref]
    );
  }
  await upsertRenewalRequestsForPayment(tx.id, 'paid');
}

/** Documents a customer can renew, keyed by the name stored on renewal requests, with the vehicle column holding its expiry. */
const RENEWAL_DOCUMENT_COLUMNS: Record<string, string> = {
  'Insurance': 'insurance_valid_until',
  'Fitness certificate': 'fitness_valid_until',
  'Road tax': 'tax_valid_until',
  'PUC certificate': 'pucc_valid_until',
  'Permit': 'permit_valid_until',
  'National permit': 'national_permit_valid_until',
  'Transport certificate': 'transport_valid_until',
  'LMV / MC / MG': 'lmv_mcmg_valid_until',
};
/** SQL expression giving the current expiry date on vehicle alias `v` for request alias `r`'s document. */
const RENEWAL_EXPIRY_SQL = `CASE r.document_key ${Object.entries(RENEWAL_DOCUMENT_COLUMNS).map(([k, c]) => `WHEN '${k.replace(/'/g, "''")}' THEN v.${c}`).join(' ')} END`;

/** The renewal documents a payment covers (multi-document checkout or a single renewal request). */
function paymentDocuments(meta: any): string[] {
  const docs = Array.isArray(meta?.documents) ? meta.documents.map((d: unknown) => String(d).trim()).filter(Boolean) : [];
  if (docs.length === 0 && meta?.document) docs.push(String(meta.document));
  return [...new Set<string>(docs)];
}

/**
 * Creates or updates one renewal request per document a payment covers, linked to the payment.
 * 'submitted': a manual (UTR) payment awaiting admin review — request is created as "new".
 * 'paid': payment confirmed — request moves to "in progress" so the team can start.
 */
async function upsertRenewalRequestsForPayment(transactionId: string | number, stage: 'submitted' | 'paid') {
  const tx = (await pool.query(
    `SELECT t.id, t.reference, t.vehicle_id, t.metadata, COALESCE(t.customer_id, v.customer_id) AS customer_id, v.assigned_staff_id, v.vehicle_number
     FROM transactions t JOIN vehicles v ON v.id = t.vehicle_id WHERE t.id = $1`, [transactionId])).rows[0];
  if (!tx || !tx.customer_id) return;
  const docs = paymentDocuments(tx.metadata);
  if (docs.length === 0) return;
  const note = stage === 'paid' ? `Payment confirmed (${tx.reference})` : `Awaiting payment verification (${tx.reference})`;
  const status = stage === 'paid' ? 'in_progress' : 'new';
  for (const doc of docs) {
    try {
      await pool.query(
        `INSERT INTO renewal_requests(vehicle_id, customer_id, document_key, assigned_staff_id, status, staff_note, transaction_id)
         VALUES($1, $2, $3, $4, $5, $6, $7)
         ON CONFLICT (vehicle_id, document_key) WHERE status IN ('new','assigned','in_progress')
         DO UPDATE SET transaction_id = EXCLUDED.transaction_id,
           status = CASE WHEN $5 = 'in_progress' THEN 'in_progress' ELSE renewal_requests.status END,
           staff_note = CASE WHEN position($6 in renewal_requests.staff_note) > 0 THEN renewal_requests.staff_note
                             ELSE COALESCE(NULLIF(renewal_requests.staff_note, '') || ' · ', '') || $6 END,
           updated_at = NOW()`,
        [tx.vehicle_id, tx.customer_id, doc, tx.assigned_staff_id, status, note, tx.id]);
    } catch (error) {
      console.error(`Renewal request for ${doc} on payment ${tx.reference} failed:`, error);
    }
  }
  if (stage === 'paid') {
    void notifyCustomer(tx.customer_id, 'Renewal in process', `Payment received. ${docs.join(', ')} renewal for ${tx.vehicle_number} is now being processed by our team.`, { type: 'renewal', vehicle_id: String(tx.vehicle_id) });
  }
}

/** C-book / front photos still needed before these documents can be renewed (PUC: both, road tax: C-book). */
async function uploadsMissingFor(vehicleId: string | number, docs: string[]): Promise<UploadKind[]> {
  if (!docs.some(d => RENEWAL_UPLOADS[d])) return [];
  const { rows } = await pool.query('SELECT kind, status FROM vehicle_uploads WHERE vehicle_id = $1', [vehicleId]);
  return missingUploads(docs, rows);
}
/** Documents on this vehicle that already have an open renewal with a payment made or awaiting review. */
async function documentsAlreadyInRenewal(vehicleId: string | number, docs: string[]): Promise<string[]> {
  if (docs.length === 0) return [];
  const { rows } = await pool.query(
    `SELECT DISTINCT r.document_key FROM renewal_requests r
     LEFT JOIN transactions t ON t.id = r.transaction_id
     WHERE r.vehicle_id = $1 AND r.document_key = ANY($2::text[]) AND r.status IN ('new','assigned','in_progress')
       AND (r.status = 'in_progress' OR t.status IN ('pending','success') AND (t.payment_type = 'manual' OR t.status = 'success'))`,
    [vehicleId, docs]);
  return rows.map((r: any) => String(r.document_key));
}

/** True when a message channel is switched on in Settings > Messaging. */
async function channelEnabled(channel: 'sms' | 'whatsapp' | 'email') {
  return Boolean((await pool.query('SELECT 1 FROM notification_channels WHERE channel=$1 AND enabled=true', [channel])).rows[0]);
}

/** Sends one message and records the outcome in message_logs. Never throws; returns whether it was sent. */
async function deliverAndLog(channel: 'sms' | 'whatsapp' | 'email', destination: string, message: string, opts: { template?: string; params?: string[]; subject?: string; sentBy?: string | number | null; auth?: boolean } = {}) {
  try {
    const r = await sendNotification(channel, destination, message, opts.template, opts.params || [], opts.subject, { auth: opts.auth === true });
    await pool.query("INSERT INTO message_logs(channel,destination,message,status,provider_reference,provider_response,sent_at,sent_by) VALUES($1,$2,$3,'sent',$4,$5,NOW(),$6)",
      [channel, destination, message, r.providerReference, r.responseText, opts.sentBy ?? null]);
    return { sent: true as const, error: '', providerReference: r.providerReference };
  } catch (error) {
    const text = error instanceof Error ? error.message : String(error);
    await pool.query("INSERT INTO message_logs(channel,destination,message,status,provider_response,sent_by) VALUES($1,$2,$3,'failed',$4,$5)",
      [channel, destination, message, text.slice(0, 1000), opts.sentBy ?? null]).catch(() => undefined);
    return { sent: false as const, error: text, providerReference: '' };
  }
}

const rupees = (value: unknown) => `Rs ${Number(value || 0).toLocaleString('en-IN', { minimumFractionDigits: 0, maximumFractionDigits: 2 })}`;

/**
 * Emails the customer about a payment: online payment received, manual payment approved, or manual payment rejected.
 * Skipped quietly when email is not switched on or the customer has no email address.
 */
async function sendPaymentEmail(transactionId: string | number, outcome: 'success' | 'rejected', reason = '') {
  try {
    if (!(await channelEnabled('email'))) return;
    const { rows } = await pool.query(`SELECT t.reference,t.amount,t.payment_type,t.manual_utr,t.metadata,t.created_at,a.full_name,a.email,v.vehicle_number
      FROM transactions t JOIN accounts a ON a.id=t.customer_id LEFT JOIN vehicles v ON v.id=t.vehicle_id WHERE t.id=$1`, [transactionId]);
    const t = rows[0];
    if (!t?.email) return;
    const { branding } = await loadBranding();
    const business = branding.business_name || 'Lalitha JMR Transport Services';
    const meta = t.metadata || {};
    const what = meta.purpose === 'registration' ? `vehicle registration fee${t.vehicle_number ? ` for ${t.vehicle_number}` : ''}`
      : meta.purpose === 'wallet_topup' ? 'JMR wallet top-up'
      : meta.purpose === 'public_doc' ? `Public ${String(meta.doc_kind || 'RC').toUpperCase()} download${meta.identifier ? ` (${meta.identifier})` : ''}`
      : meta.purpose === 'rc_download' ? `RC PDF download${meta.vehicle_number || t.vehicle_number ? ` for ${meta.vehicle_number || t.vehicle_number}` : ''}`
      : meta.purpose === 'dl_download' ? `DL PDF download${t.vehicle_number ? ` for ${t.vehicle_number}` : ''}`
      : meta.document ? `${meta.document} renewal${t.vehicle_number ? ` for ${t.vehicle_number}` : ''}`
      : `JMR service fee${t.vehicle_number ? ` for ${t.vehicle_number}` : ''}`;
    const lines = [`Payment reference: ${t.reference}`, `Amount: ${rupees(t.amount)}`, ...(t.vehicle_number ? [`Vehicle: ${t.vehicle_number}`] : []), ...(t.manual_utr ? [`UTR / transaction ID: ${t.manual_utr}`] : [])];
    let subject: string, body: string;
    if (outcome === 'success') {
      const manual = t.payment_type === 'manual';
      subject = manual ? 'Payment approved' : 'Payment successful';
      body = [`Dear ${t.full_name},`, '',
        manual ? `We have checked your payment proof and approved your payment for the ${what}.` : `We have received your online payment for the ${what}.`,
        '', ...lines, '',
        meta.purpose === 'registration' ? 'Your vehicle will appear in your account once our team approves it. You will get a notification when it is ready.' : 'You can download the receipt from Payments in the JMR app.',
        '', `Thank you,`, business].join('\n');
    } else {
      subject = 'Payment not accepted: action required';
      body = [`Dear ${t.full_name},`, '', `We could not accept your payment proof for the ${what}.`, '', ...lines, `Reason: ${reason || 'Not given'}`, '',
        'Please check the details and submit the payment again from Payments in the JMR app, or reply to this email if you need help.',
        '', 'Thank you,', business].join('\n');
    }
    await deliverAndLog('email', t.email, body, { subject });
  } catch (error) {
    console.error('Payment email failed:', error);
  }
}

/** Admin alert setting: the number that gets a WhatsApp (or SMS) when a customer submits a manual payment. */
async function adminAlertSettings(): Promise<{ phone: string; template: string }> {
  const { rows } = await pool.query("SELECT key,value FROM settings WHERE key IN ('admin_alert_phone','admin_alert_template')");
  const v = Object.fromEntries(rows.map(r => [r.key, r.value]));
  return { phone: typeof v.admin_alert_phone === 'string' ? v.admin_alert_phone : '', template: typeof v.admin_alert_template === 'string' ? v.admin_alert_template : '' };
}

/** Tells the admin on WhatsApp (falling back to SMS) that a manual payment is waiting for review. Never throws. */
async function alertAdminOfManualPayment(transactionId: string | number) {
  try {
    const { phone, template } = await adminAlertSettings();
    if (!phone) return;
    const { rows } = await pool.query(`SELECT t.reference,t.amount,t.manual_utr,a.full_name,v.vehicle_number,v.owner_name
      FROM transactions t JOIN accounts a ON a.id=t.customer_id LEFT JOIN vehicles v ON v.id=t.vehicle_id WHERE t.id=$1`, [transactionId]);
    const t = rows[0];
    if (!t) return;
    const name = t.owner_name || t.full_name;
    const message = `Lalitha JMR: New manual payment of ${rupees(t.amount)} submitted by ${name} for vehicle ${t.vehicle_number || '-'} (UTR: ${t.manual_utr}). Please review it in the admin portal.`;
    const params = [name, t.vehicle_number || '-', t.manual_utr || '-', rupees(t.amount)];
    if (await channelEnabled('whatsapp')) {
      const r = await deliverAndLog('whatsapp', phone, message, { template: template || undefined, params: template ? params : [] });
      if (r.sent) return;
    }
    if (await channelEnabled('sms')) await deliverAndLog('sms', phone, message);
  } catch (error) {
    console.error('Admin payment alert failed:', error);
  }
}

/** The customer's open renewal request for this vehicle, null when none was given, or false when the id is not theirs. */
async function customerRenewalFor(rawId: unknown, customerId: string | number, vehicleId: string | number): Promise<{ id: string; document_key: string } | null | false> {
  if (rawId == null || rawId === '') return null;
  const id = String(rawId);
  if (!/^\d+$/.test(id)) return false;
  const row = (await pool.query(`SELECT id,document_key FROM renewal_requests WHERE id=$1 AND customer_id=$2 AND vehicle_id=$3`, [id, customerId, vehicleId])).rows[0];
  return row || false;
}
app.post('/api/customer/payments/link', requireAccount, requireRole('customer'), asyncRoute(async (req, res) => {
  const purpose = String(req.body?.purpose || '');
  const generatedRcId = String(req.body?.generated_rc_id || '');
  const isDocDownload = purpose === 'rc_download' || purpose === 'dl_download';
  let vehicle: any = null;
  let generatedRc: any = null;
  if (purpose === 'rc_download' && /^\d+$/.test(generatedRcId)) {
    generatedRc = (await pool.query('SELECT id, vehicle_number, vehicle_id, paid FROM generated_rcs WHERE id=$1 AND customer_id=$2', [generatedRcId, req.account!.id])).rows[0];
    if (!generatedRc) return res.status(404).json({ error: 'Generated RC record not found.' });
    if (generatedRc.paid) return res.status(409).json({ error: 'This RC download is already paid.' });
  } else {
    const vehicleId = String(req.body?.vehicle_id || '');
    if (!/^\d+$/.test(vehicleId)) return res.status(400).json({ error: 'Choose a vehicle for this payment.' });
    vehicle = (await pool.query('SELECT id,vehicle_number FROM vehicles WHERE id=$1 AND customer_id=$2 AND deleted_at IS NULL', [vehicleId, req.account!.id])).rows[0];
    if (!vehicle) return res.status(404).json({ error: 'Vehicle not found in your account.' });
  }
  const vehicleId = vehicle ? String(vehicle.id) : (generatedRc?.vehicle_id ? String(generatedRc.vehicle_id) : null);
  const vehicleNumber = vehicle?.vehicle_number || generatedRc?.vehicle_number || '';
  const renewal = vehicle ? await customerRenewalFor(req.body?.renewal_request_id, req.account!.id, vehicle.id) : null;
  if (renewal === false) return res.status(404).json({ error: 'Renewal request not found for this vehicle.' });
  const forRegistration = purpose === 'registration';
  if (forRegistration && vehicle && !(await pool.query("SELECT 1 FROM vehicles WHERE id=$1 AND registration_fee_status='unpaid'", [vehicle.id])).rows[0]) {
    return res.status(409).json({ error: 'The registration fee for this vehicle is already paid.' });
  }
  const gateway = await loadGateway();
  if (!gateway) return res.status(503).json({ error: 'Online payments are not available right now. Pay by UPI or bank transfer and upload the screenshot.' });
  const docKeys: string[] = [...new Set<string>(Array.isArray(req.body?.documents) ? req.body.documents.map((d: any) => String(d).trim()).filter(Boolean) : [])];
  if (docKeys.some((d) => !(d in RENEWAL_DOCUMENT_COLUMNS))) return res.status(400).json({ error: 'Choose valid documents to renew.' });
  if (vehicle && !isDocDownload) {
    const busy = await documentsAlreadyInRenewal(vehicle.id, docKeys.length > 0 ? docKeys : renewal ? [renewal.document_key] : []);
    if (busy.length > 0) return res.status(409).json({ error: `${busy.join(', ')} renewal is already being processed for this vehicle.`, documents: busy });
    const needUploads = await uploadsMissingFor(vehicle.id, docKeys.length > 0 ? docKeys : renewal ? [renewal.document_key] : []);
    if (needUploads.length > 0) return res.status(409).json({ error: `Upload the ${needUploads.map(k => UPLOAD_LABELS[k]).join(' and ')} for this vehicle first. Our team checks them before renewing.`, missing_uploads: needUploads });
  }
  const fee = await resolvePaymentFee(purpose || undefined, renewal ? renewal.document_key : undefined, docKeys.length > 0 ? docKeys : undefined);
  if (!Number.isFinite(fee) || fee <= 0) return res.status(400).json({ error: 'The online payment amount is not valid.' });
  const customer = (await pool.query('SELECT full_name,email,phone FROM accounts WHERE id=$1', [req.account!.id])).rows[0];
  const reference = `JMR${Date.now().toString(36).toUpperCase()}${randomBytes(3).toString('hex').toUpperCase()}`;
  const docSummary = docKeys.length > 0 ? docKeys.join(', ') : renewal ? renewal.document_key : '';
  const metaObj = {
    flow: 'payment_link',
    gateway_environment: gateway.environment,
    ...(purpose ? { purpose } : {}),
    ...(generatedRc ? { generated_rc_id: String(generatedRc.id), vehicle_number: vehicleNumber } : {}),
    ...(renewal ? { renewal_request_id: String(renewal.id), document: renewal.document_key } : {}),
    ...(docKeys.length > 0 ? { documents: docKeys } : {})
  };
  const tx = (await pool.query(`INSERT INTO transactions(customer_id,vehicle_id,reference,gateway,payment_type,amount,currency,status,metadata)
    VALUES($1,$2,$3,$4,'online',$5,'INR','pending',$6::jsonb) RETURNING id`, [req.account!.id, vehicleId, reference, gateway.provider, fee, JSON.stringify(metaObj)])).rows[0];
  const apiOrigin = (process.env.PUBLIC_SITE_URL || `${req.protocol}://${req.get('host')}`).replace(/\/+$/, '');
  const linkPurpose = forRegistration
    ? `JMR vehicle registration fee for ${vehicleNumber}`
    : purpose === 'rc_download'
      ? `JMR RC PDF download for ${vehicleNumber}`
      : purpose === 'dl_download'
        ? `JMR DL PDF download for ${vehicleNumber}`
        : docSummary
          ? `JMR ${docSummary} renewal service for ${vehicleNumber}`
          : `JMR service fee for ${vehicleNumber}`;
  try {
    const link = await createPaymentLink(gateway, {
      reference, amount: fee, purpose: linkPurpose,
      customer: { name: String(customer.full_name), email: String(customer.email), phone: String(customer.phone || '') },
      returnUrl: `${apiOrigin}/api/payments/return?ref=${encodeURIComponent(reference)}`,
    });
    await pool.query('UPDATE transactions SET provider_order_id=$1,checkout_url=$2,updated_at=NOW() WHERE id=$3', [link.id, link.url, tx.id]);
    res.status(201).json({ transaction_id: tx.id, reference, amount: fee, url: link.url, provider: gateway.provider });
  } catch (error) {
    await pool.query("UPDATE transactions SET status='failed',updated_at=NOW() WHERE id=$1", [tx.id]);
    res.status(424).json({ error: error instanceof Error ? error.message : 'The payment could not be started.' });
  }
}));
app.post('/api/customer/payments/:id/refresh', requireAccount, requireRole('customer'), asyncRoute(async (req, res) => {
  const tx = (await pool.query('SELECT * FROM transactions WHERE id=$1 AND customer_id=$2', [req.params.id, req.account!.id])).rows[0];
  if (!tx) return res.status(404).json({ error: 'Payment not found.' });
  try { res.json({ status: await refreshLinkPayment(tx) }); } catch (error) { res.status(424).json({ error: error instanceof Error ? error.message : 'Status check failed.' }); }
}));
app.post('/api/payments/:id/refresh', requireAccount, requireRole('admin'), asyncRoute(async (req, res) => {
  const tx = (await pool.query('SELECT * FROM transactions WHERE id=$1', [req.params.id])).rows[0];
  if (!tx) return res.status(404).json({ error: 'Payment not found.' });
  try { res.json({ status: await refreshLinkPayment(tx) }); } catch (error) { res.status(424).json({ error: error instanceof Error ? error.message : 'Status check failed.' }); }
}));
// The provider sends the customer here after paying. Check the status, then tell them to return to JMR.
app.get('/api/payments/return', asyncRoute(async (req, res) => {
  const ref = String(req.query.ref || '').slice(0, 60);
  let status = 'pending';
  const tx = (await pool.query('SELECT * FROM transactions WHERE reference=$1', [ref])).rows[0];
  if (tx) { try { status = await refreshLinkPayment(tx); } catch { status = tx.status; } }
  const site = String(process.env.PUBLIC_SITE_URL || '').replace(/\/+$/, '');
  const [title, message] = status === 'success' ? ['Payment received', 'Thank you. Your payment is confirmed.']
    : status === 'failed' ? ['Payment not completed', 'The payment did not go through. You can try again from the JMR app.']
    : ['Payment being confirmed', 'We are waiting for the bank to confirm. This usually takes under a minute.'];
  res.setHeader('Content-Type', 'text/html; charset=utf-8');
  res.setHeader('Content-Security-Policy', "default-src 'none'; style-src 'unsafe-inline'");
  res.send(`<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>${title}</title>
<style>body{font-family:system-ui,sans-serif;background:#f6f7fb;color:#1f2937;display:grid;place-items:center;min-height:100vh;margin:0}main{background:#fff;border:1px solid #eaecf0;border-radius:16px;padding:32px;max-width:420px;text-align:center}h1{font-size:22px;color:#2a4b8d}a{display:inline-block;margin-top:16px;background:#2a4b8d;color:#fff;padding:12px 20px;border-radius:10px;text-decoration:none}</style></head>
<body><main><h1>${title}</h1><p>${message}</p><p>Reference: ${ref.replace(/[^A-Za-z0-9]/g, '')}</p><p>Go back to the JMR app to see your payment.</p>${site ? `<a href="${site}">Open JMR</a>` : ''}</main></body></html>`);
}));
app.post('/api/customer/payments/online', requireAccount, requireRole('customer'), asyncRoute(async(req,res)=>{
  const vehicleId=String(req.body?.vehicle_id||'');
  if(!/^\d+$/.test(vehicleId))return res.status(400).json({error:'Choose a vehicle for this payment.'});
  const vehicle=await pool.query('SELECT id,vehicle_number FROM vehicles WHERE id=$1 AND customer_id=$2 AND deleted_at IS NULL',[vehicleId,req.account!.id]);
  if(!vehicle.rows[0])return res.status(404).json({error:'Vehicle not found in your account.'});
  const configResult=await pool.query("SELECT * FROM integration_configs WHERE service_key='payment_gateway' AND enabled=true");
  const config=configResult.rows[0];if(!config)return res.status(503).json({error:'Online payments are not configured yet.'});
  let secrets:Record<string,string>;try{secrets=JSON.parse(decryptIntegrationSecret(config.gateway_secrets_ciphertext));}catch{return res.status(503).json({error:'Gateway credentials could not be read. Contact an administrator.'});}
  const provider=String(config.gateway_provider), publicKey=String(config.gateway_public_key), environment=String(config.gateway_environment);
  const secret=secrets[provider==='razorpay'?'razorpay_key_secret':'cashfree_app_secret'];
  if(!secret||!publicKey)return res.status(503).json({error:'Gateway credentials are incomplete.'});
  const feeResult=await pool.query("SELECT value FROM settings WHERE key='vehicle_registration_fee'");
  const fee=Number(feeResult.rows[0]?.value??50);if(!Number.isFinite(fee)||fee<=0)return res.status(400).json({error:'The online payment amount is not valid.'});
  const reference=`JMR-${randomBytes(12).toString('hex').toUpperCase()}`;
  const customerResult=await pool.query('SELECT full_name,email,phone FROM accounts WHERE id=$1',[req.account!.id]);
  const customer=customerResult.rows[0];
  const cashfreePhone=String(customer.phone||'').replace(/\D/g,'').slice(-10);
  if(provider==='cashfree'&&cashfreePhone.length!==10)return res.status(400).json({error:'Add a valid 10-digit mobile number to your profile before using Cashfree checkout.'});
  const meta={gateway_environment:environment,gateway_public_key:publicKey,gateway_api_version:config.gateway_api_version||'2026-01-01'};
  const inserted=await pool.query(`INSERT INTO transactions(customer_id,vehicle_id,reference,gateway,payment_type,amount,currency,status,metadata)
    VALUES($1,$2,$3,$4,'online',$5,'INR','pending',$6::jsonb) RETURNING id,reference,amount`,[req.account!.id,vehicleId,reference,provider,fee,JSON.stringify(meta)]);
  const tx=inserted.rows[0];
  try{
    let response:globalThis.Response, result:any;
    if(provider==='razorpay'){
      const auth=Buffer.from(`${publicKey}:${secret}`).toString('base64');
      response=await fetch('https://api.razorpay.com/v1/orders',{method:'POST',headers:{Authorization:`Basic ${auth}`,'Content-Type':'application/json'},body:JSON.stringify({amount:Math.round(fee*100),currency:'INR',receipt:reference}),signal:AbortSignal.timeout(15000)});
      result=await response.json();if(!response.ok||!result.id)throw new Error('Razorpay could not create an order. Check the gateway configuration.');
      await pool.query('UPDATE transactions SET provider_order_id=$1,updated_at=NOW() WHERE id=$2',[result.id,tx.id]);
      return res.status(201).json({provider,environment,transaction_id:tx.id,order_id:result.id,key_id:publicKey,amount:result.amount,currency:'INR'});
    }
    const base=environment==='live'?'https://api.cashfree.com/pg':'https://sandbox.cashfree.com/pg';
    const origin=String(req.headers.origin||process.env.CLIENT_ORIGIN||'http://127.0.0.1:5173');
    let localOrigin=false;try{const parsedOrigin=new URL(origin);localOrigin=process.env.NODE_ENV!=='production'&&parsedOrigin.protocol==='http:'&&['127.0.0.1','localhost'].includes(parsedOrigin.hostname);}catch{}
    const allowed=new Set([process.env.CLIENT_ORIGIN||'http://127.0.0.1:5173','http://127.0.0.1:5173','http://localhost:5173']);
    const returnOrigin=allowed.has(origin)||localOrigin?origin:(process.env.CLIENT_ORIGIN||'http://127.0.0.1:5173');
    response=await fetch(`${base}/orders`,{method:'POST',headers:{'Content-Type':'application/json','x-api-version':String(config.gateway_api_version||'2026-01-01'),'x-client-id':publicKey,'x-client-secret':secret,'x-idempotency-key':randomUUID()},body:JSON.stringify({order_id:reference,order_amount:fee,order_currency:'INR',customer_details:{customer_id:String(req.account!.id),customer_name:customer.full_name,customer_email:customer.email,customer_phone:cashfreePhone},order_meta:{return_url:`${returnOrigin}/?payment_return=${tx.id}`}}),signal:AbortSignal.timeout(15000)});
    result=await response.json();if(!response.ok||!result.payment_session_id)throw new Error('Cashfree could not create an order. Check the gateway configuration.');
    await pool.query('UPDATE transactions SET provider_order_id=$1,updated_at=NOW() WHERE id=$2',[result.order_id||reference,tx.id]);
    return res.status(201).json({provider,environment,transaction_id:tx.id,payment_session_id:result.payment_session_id,order_id:result.order_id||reference});
  }catch(error){await pool.query("UPDATE transactions SET status='failed',updated_at=NOW() WHERE id=$1",[tx.id]);throw error;}
}));
app.post('/api/customer/payments/:id/verify', requireAccount, requireRole('customer'), asyncRoute(async(req,res)=>{
  const found=await pool.query(`SELECT id,customer_id,amount,status,gateway,provider_order_id,metadata FROM transactions WHERE id=$1 AND customer_id=$2 AND payment_type='online'`,[req.params.id,req.account!.id]);
  const tx=found.rows[0];if(!tx)return res.status(404).json({error:'Online payment was not found.'});
  if(tx.status==='success')return res.json({status:'success'});
  const configResult=await pool.query("SELECT gateway_secrets_ciphertext,gateway_api_version FROM integration_configs WHERE service_key='payment_gateway'");
  let secrets:Record<string,string>;try{secrets=JSON.parse(decryptIntegrationSecret(configResult.rows[0]?.gateway_secrets_ciphertext||''));}catch{return res.status(503).json({error:'Gateway verification credentials are unavailable.'});}
  const metadata=tx.metadata||{}, secret=secrets[tx.gateway==='razorpay'?'razorpay_key_secret':'cashfree_app_secret'];if(!secret)return res.status(503).json({error:'Gateway verification credentials are unavailable.'});
  if(tx.gateway==='razorpay'){
    const paymentId=String(req.body?.razorpay_payment_id||''), orderId=String(req.body?.razorpay_order_id||''), signature=String(req.body?.razorpay_signature||'');
    if(!paymentId||orderId!==tx.provider_order_id)return res.status(400).json({error:'Payment response does not match this order.'});
    const expected=createHmac('sha256',secret).update(`${tx.provider_order_id}|${paymentId}`).digest('hex');
    if(!secretEqualHex(expected,signature))return res.status(400).json({error:'Payment signature could not be verified.'});
    const publicKey=String(metadata.gateway_public_key||'');
    const paymentResponse=await fetch(`https://api.razorpay.com/v1/payments/${encodeURIComponent(paymentId)}`,{headers:{Authorization:`Basic ${Buffer.from(`${publicKey}:${secret}`).toString('base64')}`},signal:AbortSignal.timeout(15000)});
    const payment:any=await paymentResponse.json();
    if(!paymentResponse.ok)return res.status(424).json({error:'Razorpay payment status could not be checked.'});
    if(payment.order_id!==tx.provider_order_id||Number(payment.amount)!==Math.round(Number(tx.amount)*100)||payment.currency!=='INR')return res.status(400).json({error:'Verified payment details do not match this registration fee.'});
    if(payment.status!=='captured')return res.json({status:'pending'});
    await pool.query("UPDATE transactions SET status='success',provider_payment_id=$1,method='razorpay',updated_at=NOW() WHERE id=$2 AND status='pending'",[paymentId,tx.id]);
    await onPaymentConfirmed(tx.id);
    return res.json({status:'success'});
  }
  const environment=metadata.gateway_environment==='live'?'live':'sandbox', base=environment==='live'?'https://api.cashfree.com/pg':'https://sandbox.cashfree.com/pg';
  const statusResponse=await fetch(`${base}/orders/${encodeURIComponent(tx.provider_order_id)}`,{headers:{'x-api-version':String(metadata.gateway_api_version||configResult.rows[0]?.gateway_api_version||'2026-01-01'),'x-client-id':String(metadata.gateway_public_key||''),'x-client-secret':secret},signal:AbortSignal.timeout(15000)});
  const statusData:any=await statusResponse.json();if(!statusResponse.ok)return res.status(424).json({error:'Cashfree payment status could not be checked.'});
  if(statusData.order_status==='PAID'&&Number(statusData.order_amount)===Number(tx.amount)&&statusData.order_currency==='INR'){
    const paymentsResponse=await fetch(`${base}/orders/${encodeURIComponent(tx.provider_order_id)}/payments`,{headers:{'x-api-version':String(metadata.gateway_api_version||configResult.rows[0]?.gateway_api_version||'2026-01-01'),'x-client-id':String(metadata.gateway_public_key||''),'x-client-secret':secret},signal:AbortSignal.timeout(15000)});
    const paymentsData:any=await paymentsResponse.json();if(!paymentsResponse.ok)return res.status(424).json({error:'Cashfree payment details could not be checked.'});
    const paidPayment=(Array.isArray(paymentsData)?paymentsData:[]).find(payment=>payment.payment_status==='SUCCESS'&&Number(payment.payment_amount)===Number(tx.amount)&&payment.payment_currency==='INR');
    if(!paidPayment)return res.json({status:'pending'});
    await pool.query("UPDATE transactions SET status='success',provider_payment_id=$1,method='cashfree',updated_at=NOW() WHERE id=$2 AND status='pending'",[paidPayment.cf_payment_id,tx.id]);
    await onPaymentConfirmed(tx.id);return res.json({status:'success'});
  }
  return res.json({status:statusData.order_status==='ACTIVE'?'pending':'failed'});
}));
app.post('/api/customer/payments/manual', requireAccount, requireRole('customer'), asyncRoute(async(req,res)=>{
  const purpose=String(req.body?.purpose||''), generatedRcId=String(req.body?.generated_rc_id||'');
  const vehicleIdInput=String(req.body?.vehicle_id||''), utr=String(req.body?.utr||'').trim(), paidOn=String(req.body?.paid_on||'');
  const dataUrl=String(req.body?.proof_data_url||'').trim();
  const isGeneratedRc = purpose === 'rc_download' && /^\d+$/.test(generatedRcId);
  if((!isGeneratedRc && !/^\d+$/.test(vehicleIdInput))||utr.length<5||utr.length>50||!/^[A-Za-z0-9 -]+$/.test(utr)||!/^\d{4}-\d{2}-\d{2}$/.test(paidOn)) return res.status(400).json({error:'Enter a vehicle, payment reference (UTR), and valid payment date.'});
  const paidDate=new Date(`${paidOn}T00:00:00Z`);
  if(Number.isNaN(paidDate.getTime())||paidDate.toISOString().slice(0,10)!==paidOn) return res.status(400).json({error:'Enter a real payment date.'});
  let vehicleRow: any = null;
  let generatedRc: any = null;
  if (isGeneratedRc) {
    generatedRc = (await pool.query('SELECT id, vehicle_number, vehicle_id FROM generated_rcs WHERE id=$1 AND customer_id=$2', [generatedRcId, req.account!.id])).rows[0];
    if (!generatedRc) return res.status(404).json({ error: 'Generated RC record not found.' });
  } else {
    const vehicle=await pool.query('SELECT id,vehicle_number FROM vehicles WHERE id=$1 AND customer_id=$2 AND deleted_at IS NULL',[vehicleIdInput,req.account!.id]);
    if(!vehicle.rows[0]) return res.status(404).json({error:'Vehicle not found in your account.'});
    vehicleRow = vehicle.rows[0];
  }
  const vehicleId = vehicleRow ? String(vehicleRow.id) : (generatedRc?.vehicle_id ? String(generatedRc.vehicle_id) : null);
  const vehicleNumber = vehicleRow?.vehicle_number || generatedRc?.vehicle_number || '';
  const renewal=vehicleRow ? await customerRenewalFor(req.body?.renewal_request_id,req.account!.id,vehicleId!) : null;
  if(renewal===false) return res.status(404).json({error:'Renewal request not found for this vehicle.'});
  const forRegistration=purpose==='registration';
  if(forRegistration&&vehicleRow&&!(await pool.query("SELECT 1 FROM vehicles WHERE id=$1 AND registration_fee_status='unpaid'",[vehicleId])).rows[0]) return res.status(409).json({error:'The registration fee for this vehicle is already paid.'});
  const instructionsResult=await pool.query("SELECT value FROM settings WHERE key='payment_instructions'");
  const instructions=instructionsResult.rows[0]?.value||{};
  if(!instructions.upi_id&&!instructions.account_number) return res.status(403).json({error:'Manual payment details have not been configured yet.'});
  
  let proof: Buffer | null = null, type: string | null = null;
  if (dataUrl) {
    const match=dataUrl.match(/^data:(image\/(?:png|jpeg|webp));base64,([A-Za-z0-9+/=]+)$/);
    if(match&&dataUrl.length<=5_600_000) {
      const p=Buffer.from(match[2],'base64'), t=match[1];
      const valid=t==='image/png'?p.subarray(0,8).equals(Buffer.from([137,80,78,71,13,10,26,10])):t==='image/jpeg'?p[0]===255&&p[1]===216&&p[2]===255:p.subarray(0,4).toString()==='RIFF'&&p.subarray(8,12).toString()==='WEBP';
      if(valid&&p.length<=4*1024*1024) { proof=p; type=t; }
    }
  }

  const isDocDownload = purpose === 'rc_download' || purpose === 'dl_download';
  const docKeys: string[] = [...new Set<string>(Array.isArray(req.body?.documents) ? req.body.documents.map((d: any) => String(d).trim()).filter(Boolean) : [])];
  if (docKeys.some((d) => !(d in RENEWAL_DOCUMENT_COLUMNS))) return res.status(400).json({ error: 'Choose valid documents to renew.' });
  if (vehicleRow && !isDocDownload) {
    const busy = await documentsAlreadyInRenewal(vehicleId!, docKeys.length > 0 ? docKeys : renewal ? [renewal.document_key] : []);
    if (busy.length > 0) return res.status(409).json({ error: `${busy.join(', ')} renewal is already being processed for this vehicle.`, documents: busy });
    const needUploads = await uploadsMissingFor(vehicleId!, docKeys.length > 0 ? docKeys : renewal ? [renewal.document_key] : []);
    if (needUploads.length > 0) return res.status(409).json({ error: `Upload the ${needUploads.map(k => UPLOAD_LABELS[k]).join(' and ')} for this vehicle first. Our team checks them before renewing.`, missing_uploads: needUploads });
  }
  const fee = await resolvePaymentFee(purpose || undefined, renewal ? renewal.document_key : undefined, docKeys.length > 0 ? docKeys : undefined);
  const reference=`JMR-${Date.now()}-${randomBytes(3).toString('hex').toUpperCase()}`;
  const metadata={
    vehicle_number:vehicleNumber,
    ...(purpose?{purpose}:{}),
    ...(generatedRc?{generated_rc_id:String(generatedRc.id)}:{}),
    ...(renewal?{renewal_request_id:String(renewal.id),document:renewal.document_key}:{}),
    ...(docKeys.length > 0 ? { documents: docKeys } : {})
  };
  const {rows}=await pool.query(`INSERT INTO transactions(customer_id,vehicle_id,reference,payment_type,amount,currency,status,method,manual_utr,manual_paid_on,manual_proof_data,manual_proof_type,metadata)
    VALUES($1,$2,$3,'manual',$4,'INR','pending','bank_transfer',$5,$6,$7,$8,$9::jsonb) RETURNING id,reference,amount,status,created_at`,[req.account!.id,vehicleId,reference,fee,utr,paidOn,proof,type,JSON.stringify(metadata)]);
  await upsertRenewalRequestsForPayment(rows[0].id, 'submitted');
  void alertAdminOfManualPayment(rows[0].id);
  res.status(201).json({transaction:rows[0]});
}));
app.get('/api/payments/:id/proof', requireAccount, requireRole('admin'), asyncRoute(async(req,res)=>{
  const {rows}=await pool.query('SELECT manual_proof_data,manual_proof_type FROM transactions WHERE id=$1',[req.params.id]);
  if(!rows[0]?.manual_proof_data) return res.status(404).json({error:'Payment proof not found.'});
  res.setHeader('Content-Type',rows[0].manual_proof_type);
  res.setHeader('Content-Disposition','inline; filename="payment-proof"');
  res.setHeader('X-Content-Type-Options','nosniff');
  res.setHeader('Cache-Control','no-store');
  res.send(rows[0].manual_proof_data);
}));
app.patch('/api/payments/:id/review', requireAccount, requireRole('admin'), asyncRoute(async (req, res) => {
  const action = String(req.body?.action || ''), reason = String(req.body?.reason || '').trim();
  if (!['approve','reject'].includes(action) || (action === 'reject' && !reason)) return res.status(400).json({ error: 'Choose approve or provide a rejection reason.' });
  const { rows } = await pool.query(`UPDATE transactions SET status=$1, reviewed_by=$2, reviewed_at=NOW(), rejection_reason=$3, updated_at=NOW()
    WHERE id=$4 AND payment_type='manual' AND status='pending' RETURNING id,status,customer_id,reference,metadata,vehicle_id`, [action === 'approve' ? 'success' : 'rejected', req.account!.id, action === 'reject' ? reason : null, req.params.id]);
  if (!rows[0]) return res.status(404).json({ error: 'Pending manual payment not found.' });

  if (action === 'approve') await onPaymentConfirmed(rows[0].id);
  else {
    void sendPaymentEmail(rows[0].id, 'rejected', reason);
    // The renewal was waiting on this payment: close it so the customer can pay again.
    await pool.query(`UPDATE renewal_requests SET status='declined', staff_note=COALESCE(NULLIF(staff_note,'')||' · ','')||$2, updated_at=NOW()
      WHERE transaction_id=$1 AND status IN ('new','assigned')`, [rows[0].id, `Payment rejected: ${reason}`]);
  }

  if (rows[0].customer_id) void notifyCustomer(rows[0].customer_id, action === 'approve' ? 'Payment received' : 'Payment not accepted', action === 'approve' ? `Payment ${rows[0].reference} is confirmed. Thank you.` : `Payment ${rows[0].reference} was not accepted: ${reason}`, { type: 'payment' });
  await logActivity(req, req.account!.id, 'payment_reviewed', `${action.toUpperCase()} manual payment ${rows[0].reference}`);
  res.json({ transaction: rows[0] });
}));

app.get('/api/transactions/export', requireAccount, requireRole('admin'), asyncRoute(async (_req, res) => {
  const { rows } = await pool.query(`
    SELECT t.id, t.reference, t.payment_type, t.amount, t.currency, t.status, t.method, t.manual_utr,
           t.created_at, a.full_name AS customer_name, a.email AS customer_email, a.phone AS customer_phone,
           v.vehicle_number, t.metadata->>'document' AS document
    FROM transactions t
    LEFT JOIN accounts a ON a.id = t.customer_id
    LEFT JOIN vehicles v ON v.id = t.vehicle_id
    ORDER BY t.created_at DESC
  `);
  const headers = ['ID', 'Reference', 'Type', 'Amount', 'Currency', 'Status', 'Method', 'UTR', 'Customer', 'Phone', 'Email', 'Vehicle', 'Document', 'Date'];
  const lines = [headers.join(',')];
  for (const r of rows) {
    lines.push([
      r.id,
      `"${r.reference}"`,
      r.payment_type,
      r.amount,
      r.currency,
      r.status,
      `"${r.method || ''}"`,
      `"${r.manual_utr || ''}"`,
      `"${(r.customer_name || '').replace(/"/g, '""')}"`,
      `"${r.customer_phone || ''}"`,
      `"${r.customer_email || ''}"`,
      `"${r.vehicle_number || ''}"`,
      `"${r.document || ''}"`,
      `"${new Date(r.created_at).toISOString()}"`
    ].join(','));
  }
  res.setHeader('Content-Type', 'text/csv');
  res.setHeader('Content-Disposition', 'attachment; filename="transactions_export.csv"');
  res.send(lines.join('\n'));
}));

app.get('/api/transactions/:id', requireAccount, asyncRoute(async (req, res) => {
  const { rows } = await pool.query(`
    SELECT t.*, a.full_name AS customer_name, a.email AS customer_email, a.phone AS customer_phone,
           v.vehicle_number, v.owner_name, rr.document_key AS renewal_document
    FROM transactions t
    LEFT JOIN accounts a ON a.id = t.customer_id
    LEFT JOIN vehicles v ON v.id = t.vehicle_id
    LEFT JOIN renewal_requests rr ON rr.id = (t.metadata->>'renewal_request_id')::bigint
    WHERE t.id = $1 AND ($2 = 'admin' OR ($2 = 'staff' AND v.assigned_staff_id = $3) OR ($2 = 'customer' AND t.customer_id = $3))
  `, [req.params.id, req.account!.role, req.account!.id]);
  if (!rows[0]) return res.status(404).json({ error: 'Transaction not found.' });
  res.json({ transaction: rows[0] });
}));

/** Builds the JMR receipt PDF for a transaction the account may see, or null. */
async function buildReceipt(transactionId: string, role: Account['role'], accountId: string): Promise<{ pdf: Buffer; name: string } | null> {
  const { rows } = await pool.query(`
    SELECT t.*, a.full_name AS customer_name, a.email AS customer_email, a.phone AS customer_phone,
           v.vehicle_number, v.owner_name, rr.document_key AS renewal_document
    FROM transactions t
    LEFT JOIN accounts a ON a.id = t.customer_id
    LEFT JOIN vehicles v ON v.id = t.vehicle_id
    LEFT JOIN renewal_requests rr ON rr.id = (t.metadata->>'renewal_request_id')::bigint
    WHERE t.id = $1 AND ($2 = 'admin' OR ($2 = 'staff' AND v.assigned_staff_id = $3) OR ($2 = 'customer' AND t.customer_id = $3))
  `, [transactionId, role, accountId]);
  if (!rows[0]) return null;
  const tx = rows[0];
  const pdfBuffer = await generateReceiptPdf({
    transactionId: tx.reference || `TX-${tx.id}`,
    amount: tx.amount,
    currency: tx.currency || 'INR',
    status: tx.status,
    paymentMethod: tx.method || (tx.payment_type === 'manual' ? 'UPI / Bank Transfer' : 'Online Gateway'),
    paymentType: tx.payment_type,
    createdAt: tx.created_at,
    customerName: tx.customer_name,
    customerPhone: tx.customer_phone,
    customerEmail: tx.customer_email,
    vehicleNumber: tx.vehicle_number,
    documentKey: tx.renewal_document || tx.metadata?.document || (tx.metadata?.purpose === 'registration' ? 'Vehicle registration fee' : undefined),
    utr: tx.manual_utr,
  });
  return { pdf: pdfBuffer, name: `Receipt_${tx.reference || tx.id}.pdf` };
}
app.get('/api/transactions/:id/receipt.pdf', requireAccount, asyncRoute(async (req, res) => {
  const receipt = await buildReceipt(String(req.params.id), req.account!.role, String(req.account!.id));
  if (!receipt) return res.status(404).json({ error: 'Transaction not found.' });
  res.setHeader('Content-Type', 'application/pdf');
  res.setHeader('Content-Disposition', `attachment; filename="${receipt.name}"`);
  res.send(receipt.pdf);
}));

app.get('/api/activity-logs', requireAccount, requireRole('admin'), asyncRoute(async (req, res) => {
  const page = Math.max(1, Number(req.query.page) || 1), limit = Math.min(100, Math.max(1, Number(req.query.limit) || 30));
  const offset = (page - 1) * limit;
  const action = String(req.query.action || '').trim();
  const values: any[] = [];
  let where = 'TRUE';
  if (action) {
    values.push(action);
    where += ` AND al.action = $${values.length}`;
  }
  const count = await pool.query(`SELECT COUNT(*)::int AS total FROM activity_logs al WHERE ${where}`, values);
  values.push(limit, offset);
  const { rows } = await pool.query(`
    SELECT al.id, al.action, al.description, al.ip_address::text, al.user_agent, al.created_at,
           a.full_name AS user_name, a.role AS user_role, a.email AS user_email
    FROM activity_logs al
    LEFT JOIN accounts a ON a.id = al.account_id
    WHERE ${where}
    ORDER BY al.created_at DESC
    LIMIT $${values.length - 1} OFFSET $${values.length}
  `, values);
  res.json({ items: rows, total: count.rows[0].total, page, limit });
}));
app.get('/api/reminders', requireAccount, requireRole('admin','staff'), asyncRoute(async (req, res) => {
  const { rows } = await pool.query(`SELECT v.id AS vehicle_id,v.vehicle_number,v.owner_name,v.owner_phone,d.document_key,d.expires_on,
    (d.expires_on-CURRENT_DATE)::int AS days_left
    FROM vehicles v CROSS JOIN LATERAL (VALUES
      ('Insurance',v.insurance_valid_until),('Fitness certificate',v.fitness_valid_until),('Road tax',v.tax_valid_until),
      ('PUC certificate',v.pucc_valid_until),('Permit',v.permit_valid_until),('National permit',v.national_permit_valid_until),
      ('Transport certificate',v.transport_valid_until)) d(document_key,expires_on)
    WHERE v.deleted_at IS NULL AND d.expires_on BETWEEN CURRENT_DATE-30 AND CURRENT_DATE+60 AND ($1='admin' OR v.assigned_staff_id=$2) ORDER BY d.expires_on ASC LIMIT 250`,[req.account!.role,req.account!.id]);
  res.json({ items: rows });
}));
/** Adds expiry reminders (30 days ahead, or already expired within 30 days) and live promotions to a customer's inbox, once each. */
async function syncCustomerInbox(accountId:string|number){
  await pool.query(`INSERT INTO customer_notifications(account_id,kind,title,body,data,dedupe_key)
    SELECT $1,'reminder',
      CASE WHEN d.expires_on<CURRENT_DATE THEN d.label||' expired' ELSE d.label||' renewal reminder' END,
      CASE WHEN d.expires_on<CURRENT_DATE THEN d.label||' for '||v.vehicle_number||' expired on '||to_char(d.expires_on,'DD Mon YYYY')||'. Renew it now.'
           ELSE 'Your '||d.label||' for '||v.vehicle_number||' expires in '||(d.expires_on-CURRENT_DATE)||' day'||CASE WHEN d.expires_on-CURRENT_DATE=1 THEN '' ELSE 's' END||' ('||to_char(d.expires_on,'DD Mon YYYY')||').' END,
      jsonb_build_object('type','reminder','vehicle_id',v.id::text,'document',d.label),
      'expiry:'||v.id||':'||d.label||':'||d.expires_on||':'||CASE WHEN d.expires_on<CURRENT_DATE THEN 'expired' ELSE 'due' END
    FROM vehicles v CROSS JOIN LATERAL (VALUES
      ('Insurance',v.insurance_valid_until),('Fitness certificate',v.fitness_valid_until),('Road tax',v.tax_valid_until),
      ('PUC certificate',v.pucc_valid_until),('Permit',v.permit_valid_until),('National permit',v.national_permit_valid_until)) d(label,expires_on)
    WHERE v.customer_id=$1 AND v.deleted_at IS NULL AND d.expires_on BETWEEN CURRENT_DATE-30 AND CURRENT_DATE+30
    ON CONFLICT (account_id,dedupe_key) WHERE dedupe_key IS NOT NULL DO NOTHING`,[accountId]);
  await pool.query(`INSERT INTO customer_notifications(account_id,kind,title,body,data,dedupe_key)
    SELECT $1,'promotion',p.title,'Tap to see the offer.',jsonb_build_object('type','promotion','promotion_id',p.id::text,'url',p.target_url),'promotion:'||p.id
    FROM promotions p WHERE p.status IN ('active','scheduled') AND (p.starts_at IS NULL OR p.starts_at<=NOW()) AND (p.ends_at IS NULL OR p.ends_at>NOW())
    ON CONFLICT (account_id,dedupe_key) WHERE dedupe_key IS NOT NULL DO NOTHING`,[accountId]);
}
app.get('/api/customer/notifications', requireAccount, requireRole('customer'), asyncRoute(async(req,res)=>{
  await syncCustomerInbox(req.account!.id);
  const {rows}=await pool.query(`SELECT id,kind,title,body,data,read_at,created_at FROM customer_notifications WHERE account_id=$1 ORDER BY created_at DESC,id DESC LIMIT 100`,[req.account!.id]);
  res.json({items:rows,unread:rows.filter(r=>!r.read_at).length});
}));
app.post('/api/customer/notifications/read', requireAccount, requireRole('customer'), asyncRoute(async(req,res)=>{
  const id=req.body?.id==null?null:String(req.body.id);
  if(id!==null&&!/^\d+$/.test(id)) return res.status(400).json({error:'Invalid notification.'});
  await pool.query(`UPDATE customer_notifications SET read_at=NOW() WHERE account_id=$1 AND read_at IS NULL AND ($2::bigint IS NULL OR id=$2)`,[req.account!.id,id]);
  res.json({ok:true});
}));
app.get('/api/customer/overview', requireAccount, requireRole('customer'), asyncRoute(async(req,res)=>{
  await syncCustomerInbox(req.account!.id);
  const {rows}=await pool.query(`SELECT
    (SELECT COUNT(*)::int FROM vehicles WHERE customer_id=$1 AND deleted_at IS NULL) AS vehicles,
    (SELECT COUNT(*)::int FROM vehicles v WHERE v.customer_id=$1 AND v.deleted_at IS NULL AND
      ((v.insurance_valid_until BETWEEN CURRENT_DATE AND CURRENT_DATE+30) OR (v.fitness_valid_until BETWEEN CURRENT_DATE AND CURRENT_DATE+30) OR
       (v.tax_valid_until BETWEEN CURRENT_DATE AND CURRENT_DATE+30) OR (v.pucc_valid_until BETWEEN CURRENT_DATE AND CURRENT_DATE+30))) AS expiring_soon,
    (SELECT COUNT(*)::int FROM vehicles v WHERE v.customer_id=$1 AND v.deleted_at IS NULL AND
      (v.insurance_valid_until<CURRENT_DATE OR v.fitness_valid_until<CURRENT_DATE OR v.tax_valid_until<CURRENT_DATE OR v.pucc_valid_until<CURRENT_DATE
       OR v.permit_valid_until<CURRENT_DATE OR v.national_permit_valid_until<CURRENT_DATE)) AS expired,
    (SELECT COUNT(*)::int FROM transactions WHERE customer_id=$1 AND status='pending') AS pending_payments,
    (SELECT COALESCE(SUM(amount),0)::numeric(12,2) FROM transactions WHERE customer_id=$1 AND status='pending') AS pending_amount,
    (SELECT COALESCE(SUM(amount),0)::numeric(12,2) FROM transactions WHERE customer_id=$1 AND status='success') AS total_paid,
    (SELECT COUNT(*)::int FROM challans c JOIN vehicles v ON v.id=c.vehicle_id WHERE v.customer_id=$1 AND v.deleted_at IS NULL AND c.status='open' AND c.data_source='perione') AS open_challans,
    (SELECT COALESCE(SUM(c.amount),0)::numeric(12,2) FROM challans c JOIN vehicles v ON v.id=c.vehicle_id WHERE v.customer_id=$1 AND v.deleted_at IS NULL AND c.status='open' AND c.data_source='perione') AS challan_amount,
    (SELECT COUNT(*)::int FROM customer_notifications WHERE account_id=$1 AND read_at IS NULL) AS unread_notifications`,[req.account!.id]);
  res.json(rows[0]);
}));
app.get('/api/customer/payments', requireAccount, requireRole('customer'), asyncRoute(async(req,res)=>{
  const {rows}=await pool.query(`SELECT t.id,t.reference,t.payment_type,t.amount,t.currency,t.status,t.method,t.rejection_reason,t.created_at,
    v.vehicle_number,t.vehicle_id,t.metadata->>'document' AS document,t.metadata->>'purpose' AS purpose
    FROM transactions t LEFT JOIN vehicles v ON v.id=t.vehicle_id WHERE t.customer_id=$1 ORDER BY t.created_at DESC LIMIT 100`,[req.account!.id]);
  res.json({items:rows});
}));
app.get('/api/messages', requireAccount, requireRole('admin','staff'), asyncRoute(async (req, res) => {
  const channel = String(req.query.channel || '');
  const values: unknown[] = [];
  let where = 'TRUE';
  if (['sms','whatsapp','email'].includes(channel)) { values.push(channel); where = `channel=$1`; }
  const { rows } = await pool.query(`SELECT id,channel,destination,message,status,provider_reference,provider_response,sent_at,created_at
    FROM message_logs WHERE ${where} ORDER BY created_at DESC LIMIT 100`, values);
  res.json({ items: rows });
}));

// Scope modules: staff operations, compliance records, campaigns and notifications.
app.get('/api/team/performance', requireAccount, requireRole('admin','staff'), asyncRoute(async(req,res)=>{
  const staffId=req.account!.role==='staff'?req.account!.id:String(req.query.staff_id||'');
  const values:unknown[]=[];let filter="a.role='staff'";if(staffId){values.push(staffId);filter+=` AND a.id=$${values.length}`;}
  const {rows}=await pool.query(`SELECT a.id,a.full_name,a.email,a.territory,
    COUNT(DISTINCT v.id)::int AS assigned_vehicles,
    COUNT(DISTINCT v.id) FILTER(WHERE v.created_at>=date_trunc('month',CURRENT_DATE))::int AS vehicles_added,
    COUNT(DISTINCT m.id) FILTER(WHERE m.created_at>=date_trunc('month',CURRENT_DATE))::int AS messages_sent,
    (COUNT(DISTINCT r.id) FILTER(WHERE r.status='queued')+COUNT(DISTINCT rr.id) FILTER(WHERE rr.status IN ('new','assigned','in_progress')))::int AS pending_followups,
    (COUNT(DISTINCT r.id) FILTER(WHERE r.status='sent' AND r.sent_at>=date_trunc('month',CURRENT_DATE))+COUNT(DISTINCT rr.id) FILTER(WHERE rr.status='completed' AND rr.updated_at>=date_trunc('month',CURRENT_DATE)))::int AS completed_renewals
    FROM accounts a LEFT JOIN vehicles v ON v.assigned_staff_id=a.id LEFT JOIN message_logs m ON m.sent_by=a.id
    LEFT JOIN reminders r ON r.vehicle_id=v.id LEFT JOIN renewal_requests rr ON rr.assigned_staff_id=a.id WHERE ${filter} GROUP BY a.id ORDER BY vehicles_added DESC,a.full_name`,values);
  res.json({items:rows});
}));
app.patch('/api/accounts/:id/territory',requireAccount,requireRole('admin'),asyncRoute(async(req,res)=>{
  const territory=String(req.body?.territory||'').trim();if(territory.length>180)return res.status(400).json({error:'Territory must be 180 characters or fewer.'});
  const {rows}=await pool.query("UPDATE accounts SET territory=$1,updated_at=NOW() WHERE id=$2 AND role='staff' RETURNING id,territory",[territory,req.params.id]);
  if(!rows[0])return res.status(404).json({error:'Staff account not found.'});res.json({account:rows[0]});
}));
app.patch('/api/vehicles/:id/assignment',requireAccount,requireRole('admin'),asyncRoute(async(req,res)=>{
  const staffId=req.body?.staff_id?String(req.body.staff_id):null;
  if(staffId){const staff=await pool.query("SELECT id FROM accounts WHERE id=$1 AND role='staff' AND status='active'",[staffId]);if(!staff.rows[0])return res.status(400).json({error:'Choose an active staff member.'});}
  const {rows}=await pool.query('UPDATE vehicles SET assigned_staff_id=$1,updated_at=NOW() WHERE id=$2 RETURNING id,vehicle_number,assigned_staff_id',[staffId,req.params.id]);if(!rows[0])return res.status(404).json({error:'Vehicle not found.'});res.json({vehicle:rows[0]});
}));
app.get('/api/vehicles/:id/documents',requireAccount,asyncRoute(async(req,res)=>{
  const owns=await pool.query(`SELECT id FROM vehicles WHERE id=$1 AND ($2='admin' OR ($2='staff' AND assigned_staff_id=$3) OR ($2='customer' AND customer_id=$3))`,[req.params.id,req.account!.role,req.account!.id]);if(!owns.rows[0])return res.status(404).json({error:'Vehicle not found.'});
  const {rows}=await pool.query('SELECT d.id,d.document_type,d.file_name,d.mime_type,d.uploaded_by,d.created_at,(d.uploaded_by=$2) AS mine,a.role AS uploader_role FROM vehicle_documents d LEFT JOIN accounts a ON a.id=d.uploaded_by WHERE d.vehicle_id=$1 ORDER BY d.created_at DESC',[req.params.id,req.account!.id]);res.json({items:rows,types:kDocumentTypes});
}));
const kDocumentTypes = ['RC copy', 'Insurance policy', 'Fitness certificate', 'PUC certificate', 'Road tax receipt', 'Permit', 'National permit', 'Driving licence', 'Payment receipt', 'Other'];
/** Upload a scanned copy (PDF or photo, up to 5 MB) to a vehicle: admins any vehicle, staff assigned ones, customers their own. */
app.post('/api/vehicles/:id/documents', requireAccount, asyncRoute(async (req, res) => {
  const owns = await pool.query(`SELECT id, vehicle_number, customer_id FROM vehicles WHERE id=$1 AND deleted_at IS NULL AND ($2='admin' OR ($2='staff' AND assigned_staff_id=$3) OR ($2='customer' AND customer_id=$3))`, [req.params.id, req.account!.role, req.account!.id]);
  const vehicle = owns.rows[0];
  if (!vehicle) return res.status(404).json({ error: 'Vehicle not found.' });
  const type = String(req.body?.document_type || '');
  if (!kDocumentTypes.includes(type)) return res.status(400).json({ error: 'Choose what kind of document this is.' });
  const dataUrl = String(req.body?.data_url || '');
  const match = dataUrl.match(/^data:(application\/pdf|image\/png|image\/jpeg|image\/webp);base64,([A-Za-z0-9+/=]+)$/);
  if (!match || dataUrl.length > 7_000_000) return res.status(400).json({ error: 'Upload a PDF, JPG, PNG or WebP file smaller than 5 MB.' });
  const data = Buffer.from(match[2], 'base64'), mime = match[1];
  // Check the file really is what it says it is.
  const ok = mime === 'application/pdf' ? data.subarray(0, 5).toString('latin1') === '%PDF-'
    : mime === 'image/png' ? data.subarray(0, 8).equals(Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]))
    : mime === 'image/jpeg' ? data[0] === 0xff && data[1] === 0xd8 && data[2] === 0xff
    : data.subarray(0, 4).toString('latin1') === 'RIFF' && data.subarray(8, 12).toString('latin1') === 'WEBP';
  if (!ok || data.length > 5 * 1024 * 1024) return res.status(400).json({ error: 'That file is not a valid PDF or image, or it is larger than 5 MB.' });
  const ext = { 'application/pdf': 'pdf', 'image/png': 'png', 'image/jpeg': 'jpg', 'image/webp': 'webp' }[mime];
  const given = String(req.body?.file_name || '').replace(/[^A-Za-z0-9 ._-]/g, '').trim().slice(0, 80);
  const fileName = given || `${vehicle.vehicle_number}-${type.replace(/\s+/g, '-').toLowerCase()}.${ext}`;
  const { rows } = await pool.query(
    'INSERT INTO vehicle_documents(vehicle_id, document_type, file_name, mime_type, file_data, uploaded_by) VALUES($1,$2,$3,$4,$5,$6) RETURNING id, document_type, file_name, mime_type, created_at',
    [vehicle.id, type, fileName, mime, data, req.account!.id]);
  await logActivity(req, req.account!.id, 'vehicle_document_uploaded', `${type} uploaded for ${vehicle.vehicle_number}`);
  // Let the owner know when the JMR team adds a document to their vehicle.
  if (req.account!.role !== 'customer' && vehicle.customer_id) {
    void notifyCustomer(vehicle.customer_id, 'New document added', `${type} for ${vehicle.vehicle_number} is now in your Documents.`, { type: 'vehicle', vehicle_id: String(vehicle.id) });
  }
  res.status(201).json({ item: rows[0] });
}));
app.delete('/api/vehicle-documents/:id', requireAccount, asyncRoute(async (req, res) => {
  const { rows } = await pool.query(
    `DELETE FROM vehicle_documents d USING vehicles v WHERE d.id=$1 AND v.id=d.vehicle_id
       AND ($2='admin' OR ($2='staff' AND v.assigned_staff_id=$3) OR ($2='customer' AND v.customer_id=$3 AND d.uploaded_by=$3))
     RETURNING d.id, d.document_type, v.vehicle_number`, [req.params.id, req.account!.role, req.account!.id]);
  if (!rows[0]) return res.status(404).json({ error: 'Document not found, or you can only delete documents you uploaded.' });
  await logActivity(req, req.account!.id, 'vehicle_document_deleted', `${rows[0].document_type} deleted for ${rows[0].vehicle_number}`);
  res.json({ ok: true });
}));
app.get('/api/vehicle-documents/:id/download',requireAccount,asyncRoute(async(req,res)=>{
  const {rows}=await pool.query(`SELECT d.file_name,d.mime_type,d.file_data FROM vehicle_documents d JOIN vehicles v ON v.id=d.vehicle_id WHERE d.id=$1 AND ($2='admin' OR ($2='staff' AND v.assigned_staff_id=$3) OR ($2='customer' AND v.customer_id=$3))`,[req.params.id,req.account!.role,req.account!.id]);if(!rows[0])return res.status(404).json({error:'Document not found.'});
  res.setHeader('Content-Type',rows[0].mime_type);res.setHeader('Content-Disposition',`inline; filename="${String(rows[0].file_name).replace(/["\\\r\n]/g,'_')}"`);res.send(rows[0].file_data);
}));
// JMR-branded vehicle summary (see vehicle-summary.ts). It is a customer download, not an official RC/DL.
const fallbackSiteUrl=()=>{const origin=String(process.env.PUBLIC_SITE_URL||process.env.CLIENT_ORIGIN||'');return /localhost|127\.0\.0\.1/.test(origin)?'':origin;};
/** Download names map to the JMR templates: card = RC Card, licence = Licence Card. */
const kindTemplate: Record<'card' | 'licence', TemplateKey> = { card: 'rc', licence: 'dl' };
async function sendVehicleSummary(res: Response, vehicle: any, kind: 'card' | 'licence' = 'card', role: Account['role'] = 'admin') {
  const key = kindTemplate[kind];
  const { templates, images } = await loadTemplates();
  const t = templates[key];
  if (role === 'customer' && !t.enabled) return res.status(404).json({ error: `${t.name} is not available right now.` });
  if (key === 'dl' && !String(vehicle.driving_license || '').trim()) return res.status(404).json({ error: 'No driving licence number is saved for this vehicle.' });
  const { branding, logo } = await loadBranding();
  const pdf = await buildTemplatePdf(key, vehicle, branding, t, images[key], logo, branding.site_url || fallbackSiteUrl());
  const file = `${String(key === 'dl' ? vehicle.driving_license : vehicle.vehicle_number).replace(/[^A-Z0-9-]/gi, '_')}-${t.name.replace(/[^A-Za-z0-9]+/g, '-')}.pdf`;
  res.setHeader('Content-Type', 'application/pdf');
  res.setHeader('Content-Disposition', `attachment; filename="${file}"`);
  res.send(pdf);
}

const summaryKinds={'card.pdf':'card','licence.pdf':'licence'} as const;
// Short-lived, single-use download links. The Flutter apps open these in the device browser,
// which does not carry the app's session cookie.
// ---- Customer "Get RC" (lookup by vehicle number, store in generated_rcs, pay ₹25 to download) and per-vehicle RC/DL payment status.
app.get('/api/customer/generated-rcs', requireAccount, requireRole('customer'), asyncRoute(async (req, res) => {
  const { rows } = await pool.query(
    `SELECT id, vehicle_number, vehicle_id, paid, created_at, updated_at,
       rc_data->>'owner_name' AS owner_name,
       rc_data->>'maker_model' AS maker_model,
       rc_data->>'registration_date' AS registration_date,
       rc_data->>'registering_authority' AS registering_authority
     FROM generated_rcs WHERE customer_id=$1 ORDER BY updated_at DESC`,
    [req.account!.id]
  );
  const { rc_download_fee } = await getDocumentDownloadFees();
  res.json({ items: rows, rc_download_fee });
}));

app.post('/api/customer/generated-rcs', requireAccount, requireRole('customer'), asyncRoute(async (req, res) => {
  const vehicleNumber = String(req.body?.vehicle_number || '').trim().toUpperCase().replace(/\s+/g, '');
  if (!/^[A-Z0-9-]{4,20}$/.test(vehicleNumber)) return res.status(400).json({ error: 'Enter a valid vehicle registration number.' });

  // Prefer the customer's own approved/stored vehicle record if present, else fetch via PeriOne Vahan.
  const existing = (await pool.query(
    'SELECT * FROM vehicles WHERE customer_id=$1 AND UPPER(REPLACE(vehicle_number, \' \', \'\'))=$2 AND deleted_at IS NULL LIMIT 1',
    [req.account!.id, vehicleNumber]
  )).rows[0];

  let rcData: Record<string, any>;
  let linkedVehicleId: string | null = existing ? String(existing.id) : null;
  if (existing && (existing.chassis_number || existing.engine_number || existing.owner_name)) {
    rcData = { ...existing, vehicle_number: existing.vehicle_number || vehicleNumber };
  } else {
    let result: { raw: any; mapped: Record<string, any> };
    try {
      result = await callPeriOneApi('vehicledetailsbynumber', vehicleNumber);
    } catch (error: any) {
      const message = String(error?.message || '');
      if (/switched off|not configured/i.test(message)) return res.status(503).json({ error: 'Vehicle lookup is not set up yet. Ask an administrator to turn on PeriOne.' });
      return res.status(424).json({ error: `Vahan lookup failed: ${message.replace(/^PeriOne could not complete the lookup: /, '')}` });
    }
    const raw = result.raw;
    const mapped: Record<string, any> = { ...result.mapped, ...mapRcRecord(raw) };
    for (const [key, value] of Object.entries(mapped)) if (typeof value === 'string' && /^\*+$/.test(value.trim())) delete mapped[key];
    if (!mapped.vehicle_number) return res.status(404).json({ error: `Vahan returned no RC details for ${vehicleNumber}.` });
    const pickRaw = (...keys: string[]) => { const rc = locateRcRecord(raw) || {}; for (const key of keys) { const v = rc[key]; if (v !== undefined && v !== null && String(v).trim() !== '' && !/^\*+$/.test(String(v).trim())) return v; } return undefined; };
    if (!mapped.owner_name) mapped.owner_name = pickRaw('rcOwnerName', 'rcOwner', 'owner_name', 'ownerName') || '';
    rcData = mapped;
  }

  const { rows } = await pool.query(
    `INSERT INTO generated_rcs(customer_id, vehicle_number, vehicle_id, rc_data)
     VALUES($1, $2, $3, $4::jsonb)
     ON CONFLICT(customer_id, vehicle_number) DO UPDATE
       SET vehicle_id = COALESCE(EXCLUDED.vehicle_id, generated_rcs.vehicle_id),
           rc_data = EXCLUDED.rc_data,
           updated_at = NOW()
     RETURNING id, vehicle_number, vehicle_id, paid, created_at, updated_at,
       rc_data->>'owner_name' AS owner_name,
       rc_data->>'maker_model' AS maker_model,
       rc_data->>'registration_date' AS registration_date,
       rc_data->>'registering_authority' AS registering_authority`,
    [req.account!.id, vehicleNumber, linkedVehicleId, JSON.stringify(rcData)]
  );
  res.status(201).json({ item: rows[0] });
}));

app.get('/api/admin/transactions-audit', requireAccount, requireRole('admin'), asyncRoute(async (req, res) => {
  const filter = String(req.query.filter || 'all');
  const statusFilter = String(req.query.status || 'all');

  const txRows = (filter === 'all' || filter === 'transactions')
    ? (await pool.query(
        `SELECT t.id, t.reference, t.amount, t.status, t.payment_type, t.gateway, t.method, t.created_at,
           t.metadata->>'purpose' AS purpose,
           t.metadata->>'document' AS document,
           COALESCE(v.vehicle_number, t.metadata->>'vehicle_number', '') AS vehicle_number,
           COALESCE(a.full_name, '') AS customer_name,
           COALESCE(a.phone, '') AS customer_phone
         FROM transactions t
         LEFT JOIN accounts a ON a.id = t.customer_id
         LEFT JOIN vehicles v ON v.id = t.vehicle_id
         ORDER BY t.created_at DESC
         LIMIT 300`
      )).rows.map(r => ({
        source: 'app',
        reference: r.reference,
        customer: r.customer_name || 'Customer',
        phone: r.customer_phone || '',
        identifier: r.vehicle_number || '-',
        detail: r.purpose || r.document || r.payment_type || 'Payment',
        method: [r.payment_type, r.gateway, r.method].filter(Boolean).join(' / '),
        amount: Number(r.amount),
        status: r.status,
        created_at: r.created_at,
      }))
    : [];

  const walletRows = (filter === 'all' || filter === 'wallet')
    ? (await pool.query(
        `SELECT w.id, w.type, w.amount, w.balance_after, w.description, w.reference, w.created_at,
           COALESCE(a.full_name, '') AS customer_name,
           COALESCE(a.phone, '') AS customer_phone
         FROM wallet_transactions w
         LEFT JOIN accounts a ON a.id = w.customer_id
         ORDER BY w.created_at DESC
         LIMIT 300`
      )).rows.map(r => ({
        source: r.type === 'credit' ? 'wallet_credit' : 'wallet_debit',
        reference: r.reference || `WTX-${r.id}`,
        customer: r.customer_name || 'Customer',
        phone: r.customer_phone || '',
        identifier: `Bal: ₹${Number(r.balance_after).toFixed(2)}`,
        detail: r.description,
        method: r.type === 'credit' ? 'Wallet Credit' : 'Wallet Debit',
        amount: Number(r.amount),
        status: 'success',
        created_at: r.created_at,
      }))
    : [];

  const publicRows = (filter === 'all' || filter === 'public')
    ? (await pool.query(
        `SELECT id, order_ref, doc_kind, identifier, amount, paid, created_at,
           COALESCE(doc_data->>'owner_name', doc_data->>'holder_name', 'Public User') AS holder_name
         FROM public_document_orders
         ORDER BY created_at DESC
         LIMIT 300`
      )).rows.map(r => ({
        source: 'public',
        reference: r.order_ref,
        customer: r.holder_name || 'Public User',
        phone: '',
        identifier: r.identifier,
        detail: `Public ${String(r.doc_kind).toUpperCase()} Download`,
        method: 'Online Link',
        amount: Number(r.amount),
        status: r.paid ? 'success' : 'pending',
        created_at: r.created_at,
      }))
    : [];

  let items = [...txRows, ...walletRows, ...publicRows].sort(
    (a, b) => new Date(b.created_at).getTime() - new Date(a.created_at).getTime()
  );
  if (statusFilter !== 'all') {
    items = items.filter(x => x.status === statusFilter);
  }

  const summaryRes = await pool.query(`
    SELECT
      COALESCE((SELECT SUM(amount) FROM transactions WHERE status='success'), 0) AS app_success_total,
      COALESCE((SELECT COUNT(*) FROM transactions WHERE status='pending'), 0) AS app_pending_count,
      COALESCE((SELECT SUM(amount) FROM wallet_transactions WHERE type='credit'), 0) AS wallet_credits,
      COALESCE((SELECT SUM(amount) FROM wallet_transactions WHERE type='debit'), 0) AS wallet_debits,
      COALESCE((SELECT SUM(amount) FROM public_document_orders WHERE paid=TRUE), 0) AS public_paid_total
  `);
  const s = summaryRes.rows[0] || {};
  res.json({
    summary: {
      app_success_total: Number(s.app_success_total ?? 0),
      app_pending_count: Number(s.app_pending_count ?? 0),
      wallet_credits: Number(s.wallet_credits ?? 0),
      wallet_debits: Number(s.wallet_debits ?? 0),
      public_paid_total: Number(s.public_paid_total ?? 0),
    },
    items: items.slice(0, 400),
  });
}));

app.get('/api/admin/generated-rcs', requireAccount, requireRole('admin'), asyncRoute(async (_req, res) => {
  const { rows } = await pool.query(
    `SELECT g.id, g.customer_id, g.vehicle_number, g.vehicle_id, g.paid, g.created_at, g.updated_at,
       g.rc_data->>'owner_name' AS owner_name,
       g.rc_data->>'maker_model' AS maker_model,
       g.rc_data->>'registering_authority' AS registering_authority,
       a.full_name AS customer_name,
       a.phone AS customer_phone
     FROM generated_rcs g
     LEFT JOIN accounts a ON a.id = g.customer_id
     ORDER BY g.updated_at DESC
     LIMIT 200`
  );
  res.json({ items: rows });
}));

app.get('/api/customer/vehicles/:id/download-status', requireAccount, requireRole('customer'), asyncRoute(async (req, res) => {
  const vehicleId = String(req.params.id || '');
  if (!/^\d+$/.test(vehicleId)) return res.status(400).json({ error: 'Invalid vehicle.' });
  const { rows } = await pool.query(
    'SELECT doc_kind FROM document_download_payments WHERE customer_id=$1 AND vehicle_id=$2',
    [req.account!.id, vehicleId]
  );
  const paidKinds = new Set(rows.map(r => String(r.doc_kind)));
  const fees = await getDocumentDownloadFees();
  res.json({
    rc_paid: fees.rc_download_fee <= 0 || paidKinds.has('rc'),
    dl_paid: fees.dl_download_fee <= 0 || paidKinds.has('dl'),
    rc_fee: fees.rc_download_fee,
    dl_fee: fees.dl_download_fee,
  });
}));

// ---- Customer Wallet (balance, top-up via payment link, pay from wallet)
app.get('/api/customer/wallet', requireAccount, requireRole('customer'), asyncRoute(async (req, res) => {
  const balRow = (await pool.query('SELECT wallet_balance FROM accounts WHERE id=$1', [req.account!.id])).rows[0];
  const { rows } = await pool.query(
    `SELECT id, type, amount, balance_after, description, reference, created_at
     FROM wallet_transactions WHERE customer_id=$1 ORDER BY created_at DESC LIMIT 100`,
    [req.account!.id]
  );
  res.json({ balance: Number(balRow?.wallet_balance ?? 0), transactions: rows });
}));

app.post('/api/customer/wallet/topup', requireAccount, requireRole('customer'), asyncRoute(async (req, res) => {
  const amount = Math.round(Number(req.body?.amount ?? 0));
  if (!Number.isFinite(amount) || amount < 10 || amount > 50000) {
    return res.status(400).json({ error: 'Enter a top-up amount between ₹10 and ₹50,000.' });
  }
  const gateway = await loadGateway();
  if (!gateway) return res.status(503).json({ error: 'Online payments are not available right now.' });
  const customer = (await pool.query('SELECT full_name, email, phone FROM accounts WHERE id=$1', [req.account!.id])).rows[0];
  const reference = `JMRW${Date.now().toString(36).toUpperCase()}${randomBytes(3).toString('hex').toUpperCase()}`;
  const metaObj = { flow: 'payment_link', gateway_environment: gateway.environment, purpose: 'wallet_topup', amount };
  const tx = (await pool.query(
    `INSERT INTO transactions(customer_id, reference, gateway, payment_type, amount, currency, status, metadata)
     VALUES($1, $2, $3, 'online', $4, 'INR', 'pending', $5::jsonb) RETURNING id`,
    [req.account!.id, reference, gateway.provider, amount, JSON.stringify(metaObj)]
  )).rows[0];
  const apiOrigin = (process.env.PUBLIC_SITE_URL || `${req.protocol}://${req.get('host')}`).replace(/\/+$/, '');
  try {
    const link = await createPaymentLink(gateway, {
      reference,
      amount,
      purpose: `JMR Wallet Top-up (${rupees(amount)})`,
      customer: { name: String(customer.full_name), email: String(customer.email), phone: String(customer.phone || '') },
      returnUrl: `${apiOrigin}/api/payments/return?ref=${encodeURIComponent(reference)}`,
    });
    await pool.query('UPDATE transactions SET provider_order_id=$1, checkout_url=$2, updated_at=NOW() WHERE id=$3', [link.id, link.url, tx.id]);
    res.status(201).json({ transaction_id: tx.id, reference, amount, url: link.url, provider: gateway.provider });
  } catch (error) {
    await pool.query("UPDATE transactions SET status='failed', updated_at=NOW() WHERE id=$1", [tx.id]);
    res.status(424).json({ error: error instanceof Error ? error.message : 'Wallet top-up could not be started.' });
  }
}));

app.post('/api/customer/wallet/topup-manual', requireAccount, requireRole('customer'), asyncRoute(async (req, res) => {
  const amount = Math.round(Number(req.body?.amount ?? 0));
  const utr = String(req.body?.utr || '').trim();
  const paidOn = String(req.body?.paid_on || new Date().toISOString().slice(0, 10));
  if (!Number.isFinite(amount) || amount < 10 || amount > 50000) {
    return res.status(400).json({ error: 'Enter a top-up amount between ₹10 and ₹50,000.' });
  }
  if (utr.length < 5 || utr.length > 50 || !/^[A-Za-z0-9 -]+$/.test(utr)) {
    return res.status(400).json({ error: 'Enter a valid payment reference (UTR / transaction ID).' });
  }
  const instructions = (await pool.query("SELECT value FROM settings WHERE key='payment_instructions'")).rows[0]?.value || {};
  if (!instructions.upi_id && !instructions.account_number) {
    return res.status(403).json({ error: 'Manual payment details have not been configured yet.' });
  }
  const reference = `JMRWM${Date.now().toString(36).toUpperCase()}${randomBytes(3).toString('hex').toUpperCase()}`;
  const metadata = { purpose: 'wallet_topup', amount };
  const { rows } = await pool.query(
    `INSERT INTO transactions(customer_id, reference, payment_type, amount, currency, status, method, manual_utr, manual_paid_on, metadata)
     VALUES($1, $2, 'manual', $3, 'INR', 'pending', 'bank_transfer', $4, $5, $6::jsonb)
     RETURNING id, reference, amount, status, created_at`,
    [req.account!.id, reference, amount, utr, paidOn, JSON.stringify(metadata)]
  );
  void alertAdminOfManualPayment(rows[0].id);
  res.status(201).json({ transaction: rows[0] });
}));

app.post('/api/customer/wallet/pay', requireAccount, requireRole('customer'), asyncRoute(async (req, res) => {
  const purpose = String(req.body?.purpose || '');
  const generatedRcId = String(req.body?.generated_rc_id || '');
  const vehicleIdInput = String(req.body?.vehicle_id || '');
  const docKeys: string[] = [...new Set<string>(Array.isArray(req.body?.documents) ? req.body.documents.map((d: any) => String(d).trim()).filter(Boolean) : [])];
  if (docKeys.some((d) => !(d in RENEWAL_DOCUMENT_COLUMNS))) return res.status(400).json({ error: 'Choose valid documents to renew.' });

  let vehicleId: string | null = null;
  let vehicleNumber = '';
  let generatedRc: any = null;
  let renewal: any = null;

  if (purpose === 'my_licence_download') {
    const lic = (await pool.query("SELECT driving_license, dl_paid FROM customer_licences WHERE account_id=$1 AND driving_license<>''", [req.account!.id])).rows[0];
    if (!lic) return res.status(404).json({ error: 'Add your driving licence first.' });
    if (lic.dl_paid) return res.status(409).json({ error: 'Your Driving Licence download is already paid.' });
    vehicleNumber = lic.driving_license;
  } else if (purpose === 'rc_download' && /^\d+$/.test(generatedRcId)) {
    generatedRc = (await pool.query('SELECT id, vehicle_number, vehicle_id, paid FROM generated_rcs WHERE id=$1 AND customer_id=$2', [generatedRcId, req.account!.id])).rows[0];
    if (!generatedRc) return res.status(404).json({ error: 'Generated RC record not found.' });
    if (generatedRc.paid) return res.status(409).json({ error: 'This RC download is already paid.' });
    vehicleId = generatedRc.vehicle_id ? String(generatedRc.vehicle_id) : null;
    vehicleNumber = generatedRc.vehicle_number;
  } else {
    if (!/^\d+$/.test(vehicleIdInput)) return res.status(400).json({ error: 'Choose a vehicle for this payment.' });
    const v = (await pool.query('SELECT id, vehicle_number FROM vehicles WHERE id=$1 AND customer_id=$2 AND deleted_at IS NULL', [vehicleIdInput, req.account!.id])).rows[0];
    if (!v) return res.status(404).json({ error: 'Vehicle not found in your account.' });
    vehicleId = String(v.id);
    vehicleNumber = v.vehicle_number;
    renewal = await customerRenewalFor(req.body?.renewal_request_id, req.account!.id, v.id);
    if (renewal === false) return res.status(404).json({ error: 'Renewal request not found for this vehicle.' });
    const isDocDownload = purpose === 'rc_download' || purpose === 'dl_download';
    if (!isDocDownload && purpose !== 'registration') {
      const busy = await documentsAlreadyInRenewal(v.id, docKeys.length > 0 ? docKeys : renewal ? [renewal.document_key] : []);
      if (busy.length > 0) return res.status(409).json({ error: `${busy.join(', ')} renewal is already being processed for this vehicle.`, documents: busy });
      const needUploads = await uploadsMissingFor(v.id, docKeys.length > 0 ? docKeys : renewal ? [renewal.document_key] : []);
      if (needUploads.length > 0) return res.status(409).json({ error: `Upload the ${needUploads.map(k => UPLOAD_LABELS[k]).join(' and ')} for this vehicle first.`, missing_uploads: needUploads });
    }
  }
  const fee = await resolvePaymentFee(purpose || undefined, renewal ? renewal.document_key : undefined, docKeys.length > 0 ? docKeys : undefined);
  if (!Number.isFinite(fee) || fee <= 0) return res.status(400).json({ error: 'No fee required for this item.' });

  const reference = `JMRWP${Date.now().toString(36).toUpperCase()}${randomBytes(3).toString('hex').toUpperCase()}`;
  const metaObj = {
    flow: 'wallet',
    ...(purpose ? { purpose } : {}),
    ...(generatedRc ? { generated_rc_id: String(generatedRc.id), vehicle_number: vehicleNumber } : {}),
    ...(renewal ? { renewal_request_id: String(renewal.id), document: renewal.document_key } : {}),
    ...(docKeys.length > 0 ? { documents: docKeys } : {}),
  };
  const desc = purpose === 'rc_download'
    ? `RC PDF download (${vehicleNumber})`
    : purpose === 'dl_download' || purpose === 'my_licence_download'
      ? `DL PDF download (${vehicleNumber})`
      : purpose === 'registration'
        ? `Vehicle registration fee (${vehicleNumber})`
        : docKeys.length > 0
          ? `${docKeys.join(', ')} renewal (${vehicleNumber})`
          : renewal
            ? `${renewal.document_key} renewal (${vehicleNumber})`
            : `JMR service (${vehicleNumber})`;

  const client = await pool.connect();
  let txId: number;
  let newBalance: number;
  try {
    await client.query('BEGIN');
    const debited = (await client.query(
      `UPDATE accounts SET wallet_balance = wallet_balance - $1 WHERE id = $2 AND wallet_balance >= $1 RETURNING wallet_balance`,
      [fee, req.account!.id]
    )).rows[0];
    if (!debited) {
      await client.query('ROLLBACK');
      return res.status(402).json({ error: `Insufficient wallet balance. Top up at least ₹${fee} to pay from wallet.` });
    }
    newBalance = Number(debited.wallet_balance);
    const tx = (await client.query(
      `INSERT INTO transactions(customer_id, vehicle_id, reference, gateway, payment_type, amount, currency, status, method, metadata)
       VALUES($1, $2, $3, 'wallet', 'online', $4, 'INR', 'success', 'wallet', $5::jsonb) RETURNING id`,
      [req.account!.id, vehicleId, reference, fee, JSON.stringify(metaObj)]
    )).rows[0];
    txId = tx.id;
    await client.query(
      `INSERT INTO wallet_transactions(customer_id, type, amount, balance_after, description, reference, transaction_id)
       VALUES($1, 'debit', $2, $3, $4, $5, $6)`,
      [req.account!.id, fee, newBalance, desc, reference, txId]
    );
    await client.query('COMMIT');
  } catch (err) {
    await client.query('ROLLBACK');
    throw err;
  } finally {
    client.release();
  }
  await onPaymentConfirmed(txId);
  res.status(201).json({ status: 'success', transaction_id: txId, reference, amount: fee, balance: newBalance });
}));

// ---- Public RC & DL Download Orders (no login required)
app.get('/api/public/doc-orders/fees', asyncRoute(async (_req, res) => {
  res.json(await getDocumentDownloadFees());
}));

app.post('/api/public/doc-orders/rc', asyncRoute(async (req, res) => {
  const vehicleNumber = String(req.body?.vehicle_number || '').trim().toUpperCase().replace(/\s+/g, '');
  if (!/^[A-Z0-9-]{4,20}$/.test(vehicleNumber)) return res.status(400).json({ error: 'Enter a valid vehicle registration number.' });
  const phone = String(req.body?.phone || '').trim().slice(0, 20);
  const email = String(req.body?.email || '').trim().slice(0, 120);

  let rcData: Record<string, any> = {};
  const approved = (await pool.query(
    `SELECT * FROM vehicles WHERE UPPER(REPLACE(vehicle_number, ' ', ''))=$1 AND approval_status='approved' AND deleted_at IS NULL LIMIT 1`,
    [vehicleNumber]
  )).rows[0];
  if (approved && (approved.chassis_number || approved.engine_number || approved.owner_name)) {
    rcData = { ...approved, vehicle_number: approved.vehicle_number || vehicleNumber };
  } else {
    let result: { raw: any; mapped: Record<string, any> };
    try {
      result = await callPeriOneApi('vehicledetailsbynumber', vehicleNumber);
    } catch (error: any) {
      const message = String(error?.message || '');
      if (/switched off|not configured/i.test(message)) return res.status(503).json({ error: 'Vehicle lookup is not set up yet.' });
      return res.status(424).json({ error: `Vahan lookup failed: ${message.replace(/^PeriOne could not complete the lookup: /, '')}` });
    }
    const raw = result.raw;
    const mapped: Record<string, any> = { ...result.mapped, ...mapRcRecord(raw) };
    for (const [key, value] of Object.entries(mapped)) if (typeof value === 'string' && /^\*+$/.test(value.trim())) delete mapped[key];
    if (!mapped.vehicle_number) return res.status(404).json({ error: `No RC details found for ${vehicleNumber}.` });
    const pickRaw = (...keys: string[]) => { const rc = locateRcRecord(raw) || {}; for (const key of keys) { const v = rc[key]; if (v !== undefined && v !== null && String(v).trim() !== '' && !/^\*+$/.test(String(v).trim())) return v; } return undefined; };
    if (!mapped.owner_name) mapped.owner_name = pickRaw('rcOwnerName', 'rcOwner', 'owner_name', 'ownerName') || '';
    rcData = mapped;
  }

  const { rc_download_fee } = await getDocumentDownloadFees();
  const orderRef = `PUBRC${Date.now().toString(36).toUpperCase()}${randomBytes(3).toString('hex').toUpperCase()}`;
  let paid = rc_download_fee <= 0;
  let providerOrderId: string | null = null;
  let checkoutUrl: string | null = null;
  if (!paid) {
    const gateway = await loadGateway();
    if (gateway) {
      const apiOrigin = (process.env.PUBLIC_SITE_URL || `${req.protocol}://${req.get('host')}`).replace(/\/+$/, '');
      try {
        const link = await createPaymentLink(gateway, {
          reference: orderRef,
          amount: rc_download_fee,
          purpose: `JMR Public RC PDF (${vehicleNumber})`,
          customer: { name: String(rcData.owner_name || 'JMR Customer'), email: email || 'support@ljmr.in', phone: phone || '9999999999' },
          returnUrl: `${apiOrigin}/api/public/doc-orders/return?ref=${encodeURIComponent(orderRef)}`,
        });
        providerOrderId = link.id;
        checkoutUrl = link.url;
      } catch {
        // Fallback to manual payment if gateway call fails
      }
    }
  }

  await pool.query(
    `INSERT INTO public_document_orders(order_ref, doc_kind, identifier, doc_data, amount, paid, provider_order_id, checkout_url)
     VALUES($1, 'rc', $2, $3::jsonb, $4, $5, $6, $7)`,
    [orderRef, vehicleNumber, JSON.stringify(rcData), rc_download_fee, paid, providerOrderId, checkoutUrl]
  );
  res.status(201).json({
    order_ref: orderRef,
    doc_kind: 'rc',
    identifier: vehicleNumber,
    owner_name: rcData.owner_name || '',
    maker_model: rcData.maker_model || '',
    amount: rc_download_fee,
    paid,
    checkout_url: checkoutUrl,
    download_url: paid ? `/api/public/doc-orders/${orderRef}/download` : null,
  });
}));

app.post('/api/public/doc-orders/dl', asyncRoute(async (req, res) => {
  const dlNo = String(req.body?.driving_license || '').trim().toUpperCase();
  if (dlNo.length < 6) return res.status(400).json({ error: 'Enter a valid driving licence number.' });
  const dob = normalizeDateStr(String(req.body?.date_of_birth || '').trim());
  if (!dob) return res.status(400).json({ error: 'Enter the date of birth, for example 26-02-1993.' });
  const phone = String(req.body?.phone || '').trim().slice(0, 20);
  const email = String(req.body?.email || '').trim().slice(0, 120);

  let m: Record<string, any>;
  try {
    const result = await callPeriOneApi('vahan_dl', dlNo, { dob });
    m = result.mapped;
    if (!m.driving_license) return res.status(404).json({ error: `No driving licence details found for ${dlNo}.` });
  } catch (err: any) {
    return res.status(424).json({ error: err?.message || 'Driving licence lookup failed.' });
  }

  const dlData: DlTemplateData = {
    driving_license: String(m.driving_license || dlNo),
    owner_name: String(m.holder_name || m.owner_name || 'LICENCE HOLDER'),
    dob,
    father_name: m.father_husband_name ? String(m.father_husband_name) : undefined,
    first_issue_date: m.licence_issue_date ? String(m.licence_issue_date) : undefined,
    lmv_mcmg_valid_until: m.lmv_mcmg_valid_until ? String(m.lmv_mcmg_valid_until) : undefined,
    transport_valid_until: m.transport_valid_until ? String(m.transport_valid_until) : undefined,
    present_address: m.present_address ? String(m.present_address) : undefined,
    blood_group: m.blood_group ? String(m.blood_group) : undefined,
    registering_authority: m.registering_authority ? String(m.registering_authority) : undefined,
  };

  const { dl_download_fee } = await getDocumentDownloadFees();
  const orderRef = `PUBDL${Date.now().toString(36).toUpperCase()}${randomBytes(3).toString('hex').toUpperCase()}`;
  let paid = dl_download_fee <= 0;
  let providerOrderId: string | null = null;
  let checkoutUrl: string | null = null;
  if (!paid) {
    const gateway = await loadGateway();
    if (gateway) {
      const apiOrigin = (process.env.PUBLIC_SITE_URL || `${req.protocol}://${req.get('host')}`).replace(/\/+$/, '');
      try {
        const link = await createPaymentLink(gateway, {
          reference: orderRef,
          amount: dl_download_fee,
          purpose: `JMR Public DL PDF (${dlData.driving_license})`,
          customer: { name: dlData.owner_name, email: email || 'support@ljmr.in', phone: phone || '9999999999' },
          returnUrl: `${apiOrigin}/api/public/doc-orders/return?ref=${encodeURIComponent(orderRef)}`,
        });
        providerOrderId = link.id;
        checkoutUrl = link.url;
      } catch {
        // Fallback to manual payment if gateway call fails
      }
    }
  }

  await pool.query(
    `INSERT INTO public_document_orders(order_ref, doc_kind, identifier, dob, doc_data, amount, paid, provider_order_id, checkout_url)
     VALUES($1, 'dl', $2, $3, $4::jsonb, $5, $6, $7, $8)`,
    [orderRef, dlData.driving_license, dob, JSON.stringify(dlData), dl_download_fee, paid, providerOrderId, checkoutUrl]
  );
  res.status(201).json({
    order_ref: orderRef,
    doc_kind: 'dl',
    identifier: dlData.driving_license,
    holder_name: dlData.owner_name,
    amount: dl_download_fee,
    paid,
    checkout_url: checkoutUrl,
    download_url: paid ? `/api/public/doc-orders/${orderRef}/download` : null,
  });
}));

async function refreshPublicDocOrder(orderRef: string) {
  const row = (await pool.query('SELECT * FROM public_document_orders WHERE order_ref=$1', [orderRef])).rows[0];
  if (!row) return null;
  if (!row.paid && row.provider_order_id) {
    const gateway = await loadGateway();
    if (gateway) {
      try {
        const status = await fetchPaymentLinkStatus(gateway, String(row.provider_order_id));
        if (status.state === 'paid') {
          await pool.query('UPDATE public_document_orders SET paid=TRUE, updated_at=NOW() WHERE id=$1', [row.id]);
          row.paid = true;
        }
      } catch {
        // leave pending
      }
    }
  }
  return row;
}

app.get('/api/public/doc-orders/return', asyncRoute(async (req, res) => {
  const ref = String(req.query.ref || '').slice(0, 60);
  const row = ref ? await refreshPublicDocOrder(ref) : null;
  const paid = Boolean(row?.paid);
  res.setHeader('Content-Type', 'text/html; charset=utf-8');
  res.send(`<!doctype html><html><body style="font-family:sans-serif;text-align:center;padding:48px">
    <h2>${paid ? 'Payment Confirmed!' : 'Payment Pending'}</h2>
    <p>${paid ? 'Return to the JMR page to download your document.' : 'We are confirming your payment. Return to the JMR page and check status.'}</p>
  </body></html>`);
}));

app.post('/api/public/doc-orders/:ref/manual', asyncRoute(async (req, res) => {
  const ref = String(req.params.ref || '');
  const utr = String(req.body?.utr || '').trim();
  const paidOn = String(req.body?.paid_on || new Date().toISOString().slice(0, 10));
  if (utr.length < 5 || utr.length > 50 || !/^[A-Za-z0-9 -]+$/.test(utr)) {
    return res.status(400).json({ error: 'Enter a valid payment reference (UTR / transaction ID).' });
  }
  const order = (await pool.query('SELECT * FROM public_document_orders WHERE order_ref=$1', [ref])).rows[0];
  if (!order) return res.status(404).json({ error: 'Order not found.' });
  if (order.paid) return res.status(409).json({ error: 'This order is already paid.' });
  const instructions = (await pool.query("SELECT value FROM settings WHERE key='payment_instructions'")).rows[0]?.value || {};
  if (!instructions.upi_id && !instructions.account_number) {
    return res.status(403).json({ error: 'Manual payment details have not been configured yet.' });
  }
  const txRef = `PUBM${Date.now().toString(36).toUpperCase()}${randomBytes(3).toString('hex').toUpperCase()}`;
  const metadata = { purpose: 'public_doc', order_ref: order.order_ref, doc_kind: order.doc_kind, identifier: order.identifier };
  await pool.query(
    `INSERT INTO transactions(reference, payment_type, amount, currency, status, method, manual_utr, manual_paid_on, metadata)
     VALUES($1, 'manual', $2, 'INR', 'pending', 'bank_transfer', $3, $4, $5::jsonb)`,
    [txRef, order.amount, utr, paidOn, JSON.stringify(metadata)]
  );
  res.status(201).json({ ok: true, reference: txRef, message: 'UTR submitted. Once verified by our team, click Check Payment Status to download.' });
}));

app.get('/api/public/doc-orders/:ref/status', asyncRoute(async (req, res) => {
  const row = await refreshPublicDocOrder(String(req.params.ref || ''));
  if (!row) return res.status(404).json({ error: 'Order not found.' });
  res.json({
    order_ref: row.order_ref,
    doc_kind: row.doc_kind,
    identifier: row.identifier,
    amount: Number(row.amount),
    paid: Boolean(row.paid),
    checkout_url: row.checkout_url,
    download_url: row.paid ? `/api/public/doc-orders/${row.order_ref}/download` : null,
  });
}));

app.get('/api/public/doc-orders/:ref/download', asyncRoute(async (req, res) => {
  const row = await refreshPublicDocOrder(String(req.params.ref || ''));
  if (!row) return res.status(404).send('Order not found.');
  if (!row.paid) return res.status(402).send('Payment required before downloading this document.');
  const { branding, logo } = await loadBranding();
  const logoBase64 = logo ? `data:${logo.mime};base64,${logo.data.toString('base64')}` : undefined;
  const site = branding.site_url || fallbackSiteUrl();
  const html = row.doc_kind === 'dl'
    ? await buildDlFullHtml(row.doc_data as DlTemplateData, site)
    : await buildRcFullHtml(row.doc_data as RcTemplateData, site, logoBase64);
  res.setHeader('Content-Type', 'text/html; charset=utf-8');
  res.send(html);
}));

const downloadLinks=new Map<string,{accountId:string;role:Account['role'];vehicleId:string;kind:'card'|'licence'|'rc_html'|'dl_html'|'generated_rc'|'file'|'receipt'|'my_licence';customerId?:string;documentId?:string;transactionId?:string;generatedRcId?:string;expires:number}>();
const vehicleForAccount=(vehicleId:string,accountId:string,role:Account['role'])=>pool.query(`SELECT v.* FROM vehicles v WHERE v.id=$1 AND ($2='admin' OR ($2='staff' AND v.assigned_staff_id=$3) OR ($2='customer' AND v.customer_id=$3 AND v.approval_status='approved'))`,[vehicleId,role,accountId]);
app.post('/api/download-links',requireAccount,asyncRoute(async(req,res)=>{
  const kind=String(req.body?.kind||''),vehicleId=String(req.body?.vehicle_id||'');
  if(kind==='my_licence'){
    // The JMR Licence Card from the customer's own licence (admin / staff pass customer_id).
    const customerId=req.account!.role==='customer'?String(req.account!.id):String(req.body?.customer_id||'');
    if(req.account!.role!=='customer'&&!(await canSeeCustomer(req,customerId)))return res.status(404).json({error:'Customer not found.'});
    const row=(await pool.query("SELECT driving_license, dl_paid FROM customer_licences WHERE account_id=$1 AND driving_license<>''",[customerId])).rows[0];
    if(!row)return res.status(404).json({error:'Add your driving licence first (Profile > My driving licence).'});
    if(req.account!.role==='customer'){
      const {dl_download_fee}=await getDocumentDownloadFees();
      if(dl_download_fee>0&&!row.dl_paid){
        return res.status(402).json({error:`Pay ₹${dl_download_fee} from your wallet to download your Driving Licence PDF.`,payment_required:true,purpose:'my_licence_download',amount:dl_download_fee});
      }
    }
    const token=randomBytes(24).toString('base64url');
    downloadLinks.set(token,{accountId:String(req.account!.id),role:req.account!.role,vehicleId:'',kind,customerId,expires:Date.now()+120_000});
    return res.status(201).json({path:`/api/downloads/${token}`,expires_in:120});
  }
  if(kind==='file'||kind==='receipt'){
    const id=String(req.body?.[kind==='file'?'document_id':'transaction_id']||'');
    if(!/^\d+$/.test(id))return res.status(400).json({error:'Choose a document to download.'});
    const allowed=kind==='file'
      ?(await pool.query(`SELECT d.id FROM vehicle_documents d JOIN vehicles v ON v.id=d.vehicle_id WHERE d.id=$1 AND ($2='admin' OR ($2='staff' AND v.assigned_staff_id=$3) OR ($2='customer' AND v.customer_id=$3))`,[id,req.account!.role,req.account!.id])).rows[0]
      :await buildReceipt(id,req.account!.role,String(req.account!.id));
    if(!allowed)return res.status(404).json({error:'Document not found.'});
    const token=randomBytes(24).toString('base64url');
    downloadLinks.set(token,{accountId:String(req.account!.id),role:req.account!.role,vehicleId:'',kind,...(kind==='file'?{documentId:id}:{transactionId:id}),expires:Date.now()+120_000});
    return res.status(201).json({path:`/api/downloads/${token}`,expires_in:120});
  }
  if(kind==='generated_rc'){
    const generatedRcId=String(req.body?.generated_rc_id||'');
    if(!/^\d+$/.test(generatedRcId))return res.status(400).json({error:'Choose a generated RC to download.'});
    const row=req.account!.role==='admin'
      ?(await pool.query('SELECT id, paid FROM generated_rcs WHERE id=$1',[generatedRcId])).rows[0]
      :(await pool.query('SELECT id, paid FROM generated_rcs WHERE id=$1 AND customer_id=$2',[generatedRcId,req.account!.id])).rows[0];
    if(!row)return res.status(404).json({error:'Generated RC not found.'});
    const {rc_download_fee}=await getDocumentDownloadFees();
    if(req.account!.role==='customer'&&rc_download_fee>0&&!row.paid){
      return res.status(402).json({error:`Pay ₹${rc_download_fee} to download this RC PDF.`,payment_required:true,purpose:'rc_download',amount:rc_download_fee});
    }
    const token=randomBytes(24).toString('base64url');
    downloadLinks.set(token,{accountId:String(req.account!.id),role:req.account!.role,vehicleId:'',kind:'generated_rc',generatedRcId,expires:Date.now()+120_000});
    return res.status(201).json({path:`/api/downloads/${token}`,expires_in:120});
  }
  if(!['card','licence','rc_html','dl_html'].includes(kind)||!/^\d+$/.test(vehicleId))return res.status(400).json({error:'Choose a vehicle and a document to download.'});
  const {rows}=await vehicleForAccount(vehicleId,String(req.account!.id),req.account!.role);if(!rows[0])return res.status(404).json({error:'Approved vehicle not found.'});
  if((kind==='licence'||kind==='dl_html')&&!String(rows[0].driving_license||'').trim())return res.status(404).json({error:'No driving licence number is saved for this vehicle record.'});
  if(req.account!.role==='customer'&&(kind==='rc_html'||kind==='card'||kind==='dl_html'||kind==='licence')){
    const docKind=(kind==='dl_html'||kind==='licence')?'dl':'rc';
    const fees=await getDocumentDownloadFees();
    const fee=docKind==='dl'?fees.dl_download_fee:fees.rc_download_fee;
    if(fee>0){
      const paidRow=(await pool.query('SELECT 1 FROM document_download_payments WHERE customer_id=$1 AND vehicle_id=$2 AND doc_kind=$3',[req.account!.id,vehicleId,docKind])).rows[0];
      if(!paidRow){
        return res.status(402).json({error:`Pay ₹${fee} to download this ${docKind.toUpperCase()} document.`,payment_required:true,purpose:docKind==='dl'?'dl_download':'rc_download',amount:fee});
      }
    }
  }
  const now=Date.now();for(const [key,link] of downloadLinks)if(link.expires<now)downloadLinks.delete(key);
  const token=randomBytes(24).toString('base64url');downloadLinks.set(token,{accountId:String(req.account!.id),role:req.account!.role,vehicleId,kind:kind as 'card'|'licence'|'rc_html'|'dl_html',expires:now+120_000});
  res.status(201).json({path:`/api/downloads/${token}`,expires_in:120});
}));
app.get('/api/downloads/:token',asyncRoute(async(req,res)=>{
  const token=String(req.params.token),link=downloadLinks.get(token);downloadLinks.delete(token);
  if(!link||link.expires<Date.now())return res.status(410).send('This download link has expired. Go back to the app and try again.');
  if(link.kind==='file'){
    const {rows}=await pool.query(`SELECT d.file_name,d.mime_type,d.file_data FROM vehicle_documents d JOIN vehicles v ON v.id=d.vehicle_id WHERE d.id=$1 AND ($2='admin' OR ($2='staff' AND v.assigned_staff_id=$3) OR ($2='customer' AND v.customer_id=$3))`,[link.documentId,link.role,link.accountId]);
    if(!rows[0])return res.status(404).send('Document not found.');
    res.setHeader('Content-Type',rows[0].mime_type);res.setHeader('Content-Disposition',`inline; filename="${String(rows[0].file_name).replace(/["\\\r\n]/g,'_')}"`);return res.send(rows[0].file_data);
  }
  if(link.kind==='my_licence')return sendLicenceCard(res,String(link.customerId),link.role);
  if(link.kind==='generated_rc'){
    const row=link.role==='admin'
      ?(await pool.query('SELECT rc_data FROM generated_rcs WHERE id=$1',[link.generatedRcId])).rows[0]
      :(await pool.query('SELECT rc_data FROM generated_rcs WHERE id=$1 AND customer_id=$2',[link.generatedRcId,link.accountId])).rows[0];
    if(!row)return res.status(404).send('Generated RC not found.');
    const { branding, logo } = await loadBranding();
    const logoBase64 = logo ? `data:${logo.mime};base64,${logo.data.toString('base64')}` : undefined;
    const site = branding.site_url || fallbackSiteUrl();
    const html = await buildRcFullHtml(row.rc_data as RcTemplateData, site, logoBase64);
    res.setHeader('Content-Type', 'text/html; charset=utf-8');
    return res.send(html);
  }
  if(link.kind==='receipt'){
    const receipt=await buildReceipt(String(link.transactionId),link.role,link.accountId);
    if(!receipt)return res.status(404).send('Receipt not found.');
    res.setHeader('Content-Type','application/pdf');res.setHeader('Content-Disposition',`inline; filename="${receipt.name}"`);return res.send(receipt.pdf);
  }
  const {rows}=await vehicleForAccount(link.vehicleId,link.accountId,link.role);if(!rows[0])return res.status(404).send('Vehicle not found.');
  if(link.kind==='rc_html'){
    const { branding, logo } = await loadBranding();
    const logoBase64 = logo ? `data:${logo.mime};base64,${logo.data.toString('base64')}` : undefined;
    const site = branding.site_url || fallbackSiteUrl();
    const html = await buildRcFullHtml(rows[0] as RcTemplateData, site, logoBase64);
    res.setHeader('Content-Type', 'text/html; charset=utf-8');
    return res.send(html);
  }
  if(link.kind==='dl_html'){
    const { branding } = await loadBranding();
    const site = branding.site_url || fallbackSiteUrl();
    const dlData = await getDlDataForVehicle(rows[0]);
    const html = await buildDlFullHtml(dlData, site);
    res.setHeader('Content-Type', 'text/html; charset=utf-8');
    return res.send(html);
  }
  await sendVehicleSummary(res,rows[0],link.kind as 'card'|'licence',link.role);
}));
app.get(Object.keys(summaryKinds).map(file=>`/api/customer/vehicles/:id/documents/${file}`),requireAccount,requireRole('customer'),asyncRoute(async(req,res)=>{
  const kind=summaryKinds[req.path.split('/').pop() as keyof typeof summaryKinds];if(!kind)return res.status(404).json({error:'Document not found.'});
  const {rows}=await pool.query(`SELECT v.* FROM vehicles v WHERE v.id=$1 AND v.customer_id=$2 AND v.approval_status='approved'`,[req.params.id,req.account!.id]);if(!rows[0])return res.status(404).json({error:'Approved vehicle not found.'});await sendVehicleSummary(res,rows[0],kind,'customer');
}));
app.get(Object.keys(summaryKinds).map(file=>`/api/vehicles/:id/${file}`),requireAccount,requireRole('admin','staff'),asyncRoute(async(req,res)=>{
  const kind=summaryKinds[req.path.split('/').pop() as keyof typeof summaryKinds];if(!kind)return res.status(404).json({error:'Document not found.'});
  const {rows}=await pool.query(`SELECT v.* FROM vehicles v WHERE v.id=$1 AND ($2='admin' OR v.assigned_staff_id=$3)`,[req.params.id,req.account!.role,req.account!.id]);if(!rows[0])return res.status(404).json({error:'Vehicle not found.'});await sendVehicleSummary(res,rows[0],kind);
}));
async function getDlDataForVehicle(vehicle: any): Promise<DlTemplateData> {
  let photoBase64: string | undefined;
  let signatureBase64: string | undefined;
  let dob: string | undefined = vehicle.owner_dob || vehicle.date_of_birth || vehicle.dob;
  let ownerName: string = vehicle.owner_name || vehicle.customer_name || '';

  if (vehicle.customer_id) {
    const { rows: licRows } = await pool.query(
      `SELECT l.*, a.full_name, a.date_of_birth::text AS account_dob, a.phone AS account_phone
       FROM customer_licences l
       JOIN accounts a ON a.id=l.account_id
       WHERE l.account_id=$1`,
      [vehicle.customer_id]
    );
    if (licRows[0]) {
      const l = licRows[0];
      if (l.photo_data) photoBase64 = `data:image/jpeg;base64,${l.photo_data.toString('base64')}`;
      if (l.signature_data) signatureBase64 = `data:image/png;base64,${l.signature_data.toString('base64')}`;
      if (!dob && l.date_of_birth) dob = l.date_of_birth;
      if (!dob && l.account_dob) dob = l.account_dob;
      if (!ownerName) ownerName = l.holder_name || l.full_name;
    }
  }

  return {
    ...vehicle,
    owner_name: ownerName || vehicle.owner_name,
    dob,
    photo_base64: photoBase64,
    signature_base64: signatureBase64,
  } as DlTemplateData;
}
/** Which templates a signed-in user can download, for the app's download buttons. */
app.get('/api/document-templates', requireAccount, asyncRoute(async (req, res) => {
  const items = [
    { key: 'rc_html', kind: 'rc_html', name: 'RC Card (Govt. Format)', enabled: true },
    { key: 'dl_html', kind: 'dl_html', name: 'DL Card (Govt. Format)', enabled: true },
  ];
  res.json({ items });
}));
app.get('/api/settings/document-templates', requireAccount, requireRole('admin'), asyncRoute(async (_req, res) => {
  const { templates, images } = await loadTemplates();
  res.json({
    notice: FIXED_NOTICE,
    items: TEMPLATE_KEYS.map(key => ({
      key, ...templates[key], has_logo: Boolean(images[key].logo), has_signature: Boolean(images[key].signature),
      field_options: TEMPLATE_FIELDS[key].map(f => ({ key: f, label: FIELD_CATALOGUE[f] })),
    })),
  });
}));
app.patch('/api/settings/document-templates/:key', requireAccount, requireRole('admin'), asyncRoute(async (req, res) => {
  const key = String(req.params.key) as TemplateKey;
  if (!TEMPLATE_KEYS.includes(key)) return res.status(404).json({ error: 'Template not found.' });
  const body = req.body || {};
  const { templates } = await loadTemplates();
  const next = sanitizeTemplate(key, { ...templates[key], ...body });
  const all = Object.fromEntries(TEMPLATE_KEYS.map(k => [k, k === key ? next : templates[k]]));
  const upsert = (k: string, value: unknown) => pool.query(`INSERT INTO settings(key,value,updated_by) VALUES($1,$2::jsonb,$3)
    ON CONFLICT(key) DO UPDATE SET value=EXCLUDED.value,updated_by=EXCLUDED.updated_by,updated_at=NOW()`, [k, JSON.stringify(value), req.account!.id]);
  // Images: a template's own logo (else the shared branding logo) and, for the certificate, a signature.
  for (const [field, name, allowed] of [['logo', `${key}_logo`, true], ['signature', 'certificate_signature', false]] as [string, string, boolean][]) {
    if (!allowed) continue;
    if (body[`remove_${field}`] === true) await pool.query('DELETE FROM settings WHERE key=$1', [`template_image_${name}`]);
    else if (body[`${field}_data`]) {
      const encoded = String(body[`${field}_data`]);
      if (!/^[A-Za-z0-9+/]+={0,2}$/.test(encoded)) return res.status(400).json({ error: `The ${field} file could not be read. Upload a PNG or JPEG image.` });
      const data = Buffer.from(encoded, 'base64');
      if (!detectLogoMime(data) || data.length > 2 * 1024 * 1024) return res.status(400).json({ error: `Upload a PNG or JPEG ${field} up to 2 MB.` });
      await upsert(`template_image_${name}`, { data: encoded });
    }
  }
  await upsert('document_templates', all);
  await logActivity(req, req.account!.id, 'document_template_updated', `Updated ${next.name}`);
  const fresh = await loadTemplates();
  res.json({ item: { key, ...fresh.templates[key], has_logo: Boolean(fresh.images[key].logo), has_signature: Boolean(fresh.images[key].signature) } });
}));
/** Preview a template as PDF: the sample vehicle, or ?vehicle_id= for a real one. */
app.get('/api/settings/document-templates/:key/preview.pdf', requireAccount, requireRole('admin'), asyncRoute(async (req, res) => {
  const key = String(req.params.key) as TemplateKey;
  if (!TEMPLATE_KEYS.includes(key)) return res.status(404).json({ error: 'Template not found.' });
  let vehicle: any = SAMPLE_VEHICLE;
  if (req.query.vehicle_id && /^\d+$/.test(String(req.query.vehicle_id))) {
    vehicle = (await pool.query('SELECT * FROM vehicles WHERE id=$1', [String(req.query.vehicle_id)])).rows[0] || SAMPLE_VEHICLE;
  }
  const { templates, images } = await loadTemplates();
  const { branding, logo } = await loadBranding();
  const pdf = await buildTemplatePdf(key, vehicle, branding, templates[key], images[key], logo, branding.site_url || fallbackSiteUrl());
  res.setHeader('Content-Type', 'application/pdf');
  res.setHeader('Content-Disposition', `inline; filename="${key}-preview.pdf"`);
  res.send(pdf);
}));
// ---- Indian-style RC HTML template (matches the government RC card layout)
/** Vehicle RC as an HTML page (front + back), styled to match the government registration certificate. */
app.get('/api/vehicles/:id/rc.html', requireAccount, requireRole('admin', 'staff'), asyncRoute(async (req, res) => {
  const { rows } = await pool.query('SELECT v.* FROM vehicles v WHERE v.id=$1 AND ($2=\'admin\' OR v.assigned_staff_id=$3)', [req.params.id, req.account!.role, req.account!.id]);
  if (!rows[0]) return res.status(404).json({ error: 'Vehicle not found.' });
  const v = rows[0];
  const { branding, logo } = await loadBranding();
  const logoBase64 = logo ? `data:${logo.mime};base64,${logo.data.toString('base64')}` : undefined;
  const site = branding.site_url || fallbackSiteUrl();
  const html = await buildRcFullHtml(v as RcTemplateData, site, logoBase64);
  res.setHeader('Content-Type', 'text/html; charset=utf-8');
  res.send(html);
}));
app.get('/api/customer/vehicles/:id/rc.html', requireAccount, requireRole('customer'), asyncRoute(async (req, res) => {
  const { rows } = await pool.query('SELECT v.* FROM vehicles v WHERE v.id=$1 AND v.customer_id=$2 AND v.approval_status=\'approved\'', [req.params.id, req.account!.id]);
  if (!rows[0]) return res.status(404).json({ error: 'Approved vehicle not found.' });
  const v = rows[0];
  const { branding, logo } = await loadBranding();
  const logoBase64 = logo ? `data:${logo.mime};base64,${logo.data.toString('base64')}` : undefined;
  const site = branding.site_url || fallbackSiteUrl();
  const html = await buildRcFullHtml(v as RcTemplateData, site, logoBase64);
  res.setHeader('Content-Type', 'text/html; charset=utf-8');
  res.send(html);
}));
/** Preview the RC HTML template with sample data. */
app.get('/api/settings/document-templates/rc/preview.html', requireAccount, requireRole('admin'), asyncRoute(async (req, res) => {
  let vehicle: any = SAMPLE_VEHICLE;
  if (req.query.vehicle_id && /^\d+$/.test(String(req.query.vehicle_id))) {
    vehicle = (await pool.query('SELECT * FROM vehicles WHERE id=$1', [String(req.query.vehicle_id)])).rows[0] || SAMPLE_VEHICLE;
  }
  const { branding, logo } = await loadBranding();
  const logoBase64 = logo ? `data:${logo.mime};base64,${logo.data.toString('base64')}` : undefined;
  const site = branding.site_url || fallbackSiteUrl();
  const html = await buildRcFullHtml(vehicle as RcTemplateData, site, logoBase64);
  res.setHeader('Content-Type', 'text/html; charset=utf-8');
  res.send(html);
}));

/** Driving Licence as an HTML page (front + back), styled to match the official Indian Union Driving Licence. */
app.get('/api/vehicles/:id/dl.html', requireAccount, requireRole('admin', 'staff'), asyncRoute(async (req, res) => {
  const { rows } = await pool.query('SELECT v.* FROM vehicles v WHERE v.id=$1 AND ($2=\'admin\' OR v.assigned_staff_id=$3)', [req.params.id, req.account!.role, req.account!.id]);
  if (!rows[0]) return res.status(404).json({ error: 'Vehicle not found.' });
  if (!String(rows[0].driving_license || '').trim()) return res.status(404).json({ error: 'No driving licence on record for this vehicle.' });
  const { branding } = await loadBranding();
  const site = branding.site_url || fallbackSiteUrl();
  const dlData = await getDlDataForVehicle(rows[0]);
  const html = await buildDlFullHtml(dlData, site);
  res.setHeader('Content-Type', 'text/html; charset=utf-8');
  res.send(html);
}));
app.get('/api/customer/vehicles/:id/dl.html', requireAccount, requireRole('customer'), asyncRoute(async (req, res) => {
  const { rows } = await pool.query('SELECT v.* FROM vehicles v WHERE v.id=$1 AND v.customer_id=$2 AND v.approval_status=\'approved\'', [req.params.id, req.account!.id]);
  if (!rows[0]) return res.status(404).json({ error: 'Approved vehicle not found.' });
  if (!String(rows[0].driving_license || '').trim()) return res.status(404).json({ error: 'No driving licence on record for this vehicle.' });
  const { branding } = await loadBranding();
  const site = branding.site_url || fallbackSiteUrl();
  const dlData = await getDlDataForVehicle(rows[0]);
  const html = await buildDlFullHtml(dlData, site);
  res.setHeader('Content-Type', 'text/html; charset=utf-8');
  res.send(html);
}));
app.get('/api/settings/document-templates/dl/preview.html', requireAccount, requireRole('admin'), asyncRoute(async (req, res) => {
  let vehicle: any = SAMPLE_VEHICLE;
  if (req.query.vehicle_id && /^\d+$/.test(String(req.query.vehicle_id))) {
    vehicle = (await pool.query('SELECT * FROM vehicles WHERE id=$1', [String(req.query.vehicle_id)])).rows[0] || SAMPLE_VEHICLE;
  }
  const { branding } = await loadBranding();
  const site = branding.site_url || fallbackSiteUrl();
  const dlData = await getDlDataForVehicle(vehicle);
  const html = await buildDlFullHtml(dlData, site);
  res.setHeader('Content-Type', 'text/html; charset=utf-8');
  res.send(html);
}));

// Summary branding: the business's own name, colour, contact line and logo for the downloadable summary.
app.get('/api/settings/branding',requireAccount,requireRole('admin'),asyncRoute(async(_req,res)=>{
  const {branding,customLogo}=await loadBranding();res.json({branding,custom_logo:customLogo});
}));
app.get('/api/settings/branding/logo',requireAccount,requireRole('admin'),asyncRoute(async(_req,res)=>{
  const {logo}=await loadBranding();if(!logo)return res.sendStatus(404);res.setHeader('Content-Type',logo.mime);res.setHeader('Cache-Control','no-store');res.send(logo.data);
}));
app.get('/api/settings/branding/preview.pdf',requireAccount,requireRole('admin'),asyncRoute(async(_req,res)=>{
  const {templates,images}=await loadTemplates();const {branding,logo}=await loadBranding();
  res.setHeader('Content-Type','application/pdf');res.setHeader('Content-Disposition','inline; filename="rc-card-preview.pdf"');
  res.send(await buildTemplatePdf('rc',SAMPLE_VEHICLE,branding,templates.rc,images.rc,logo,branding.site_url||fallbackSiteUrl()));
}));
app.patch('/api/settings/branding',requireAccount,requireRole('admin'),asyncRoute(async(req,res)=>{
  const body=req.body||{},branding=sanitizeBranding({...defaultBranding,...body});
  if(String(body.site_url||'').trim()&&!branding.site_url)return res.status(400).json({error:'Enter the website address as a full URL, for example https://example.com.'});
  if(String(body.accent_color||'').trim()&&branding.accent_color!==String(body.accent_color).trim().toUpperCase())return res.status(400).json({error:'Choose the accent colour as a six-digit hex value such as #2A4B8D.'});
  const upsert=(key:string,value:unknown)=>pool.query(`INSERT INTO settings(key,value,updated_by) VALUES($1,$2::jsonb,$3)
    ON CONFLICT(key) DO UPDATE SET value=EXCLUDED.value,updated_by=EXCLUDED.updated_by,updated_at=NOW()`,[key,JSON.stringify(value),req.account!.id]);
  if(body.remove_logo===true)await pool.query("DELETE FROM settings WHERE key='summary_logo'");
  else if(body.logo_data){
    const encoded=String(body.logo_data);if(!/^[A-Za-z0-9+/]+={0,2}$/.test(encoded))return res.status(400).json({error:'The logo file could not be read. Upload a PNG or JPEG image.'});
    const data=Buffer.from(encoded,'base64'),mime=detectLogoMime(data);
    if(!mime||data.length>2*1024*1024)return res.status(400).json({error:'Upload a PNG or JPEG logo up to 2 MB.'});
    await upsert('summary_logo',{mime,data:encoded});
  }
  await upsert('summary_branding',branding);
  const current=await loadBranding();res.json({branding:current.branding,custom_logo:current.customLogo});
}));

app.get('/api/customer/vehicles/:id/documents/vahan-qr',requireAccount,requireRole('customer'),asyncRoute(async(req,res)=>{
  const {rows}=await pool.query(`SELECT v.vahan_data FROM vehicles v WHERE v.id=$1 AND v.customer_id=$2 AND v.approval_status='approved'`,[req.params.id,req.account!.id]);if(!rows[0])return res.status(404).json({error:'Approved vehicle not found.'});const findQr=(value:any,depth=0):string|undefined=>{if(!value||typeof value!=='object'||depth>8)return;for(const [key,item] of Object.entries(value)){if(/qr|qrcode/i.test(key)&&typeof item==='string'&&item.length>80)return item;const found=findQr(item,depth+1);if(found)return found;}};const raw=findQr(rows[0].vahan_data);if(!raw)return res.status(404).json({error:'PeriOne did not return a QR image for this vehicle.'});if(/^https:\/\//i.test(raw)){const cfg=(await pool.query("SELECT base_url,headers_ciphertext FROM integration_configs WHERE service_key='vehicle_by_number'")).rows[0];let target:URL,base:URL;try{target=new URL(raw);base=new URL(cfg?.base_url||'');}catch{return res.status(404).json({error:'PeriOne QR link is invalid.'});}if(target.protocol!=='https:'||target.hostname!==base.hostname)return res.status(404).json({error:'The QR link is outside the configured PeriOne host.'});let headers:Record<string,string>={Accept:'image/png,image/jpeg,image/webp'};try{Object.assign(headers,JSON.parse(decryptIntegrationSecret(cfg.headers_ciphertext||'')));}catch{return res.status(503).json({error:'PeriOne credentials could not be read.'});}const fetched=await fetch(target,{headers,redirect:'manual',signal:AbortSignal.timeout(10000)});const type=fetched.headers.get('content-type')?.split(';')[0]||'';if(!fetched.ok||!['image/png','image/jpeg','image/webp'].includes(type)||Number(fetched.headers.get('content-length')||0)>5*1024*1024)return res.status(404).json({error:'PeriOne QR link did not return a supported image.'});const data=Buffer.from(await fetched.arrayBuffer());if(data.length>5*1024*1024)return res.status(404).json({error:'PeriOne QR image is too large.'});res.setHeader('Content-Type',type);res.setHeader('Content-Disposition',`attachment; filename="vahan-qr.${type.split('/')[1]}"`);return res.send(data);}const match=raw.match(/^data:image\/(png|jpeg|webp);base64,([A-Za-z0-9+/=]+)$/i);const payload=match?match[2]:raw.replace(/^data:[^,]+,/, '');if(!/^[A-Za-z0-9+/]+={0,2}$/.test(payload))return res.status(404).json({error:'No downloadable QR image was present in the PeriOne response.'});const data=Buffer.from(payload,'base64');let mime='';if(data.subarray(0,8).toString('hex')==='89504e470d0a1a0a')mime='image/png';else if(data.subarray(0,3).toString('hex')==='ffd8ff')mime='image/jpeg';else if(data.toString('ascii',0,4)==='RIFF'&&data.toString('ascii',8,12)==='WEBP')mime='image/webp';if(!mime)return res.status(404).json({error:'The PeriOne QR field is not an image file.'});res.setHeader('Content-Type',mime);res.setHeader('Content-Disposition','attachment; filename="vahan-qr.'+mime.split('/')[1]+'"');res.send(data);
}));
app.get('/api/renewal-requests',requireAccount,requireRole('admin','staff'),asyncRoute(async(req,res)=>{
  const values:unknown[]=[req.account!.role,req.account!.id];
  let where=`($1='admin' OR r.assigned_staff_id IS NULL OR r.assigned_staff_id=$2 OR v.assigned_staff_id=$2)`;
  const customerId=String(req.query.customer_id||''),vehicleId=String(req.query.vehicle_id||''),status=String(req.query.status||'');
  if(/^\d+$/.test(customerId)){values.push(customerId);where+=` AND r.customer_id=$${values.length}`;}
  if(/^\d+$/.test(vehicleId)){values.push(vehicleId);where+=` AND r.vehicle_id=$${values.length}`;}
  if(status==='open')where+=` AND r.status IN ('new','assigned','in_progress')`;
  else if(['new','assigned','in_progress','completed','declined'].includes(status)){values.push(status);where+=` AND r.status=$${values.length}`;}
  const {rows}=await pool.query(
    `SELECT r.id,r.vehicle_id,r.customer_id,r.document_key,r.status,r.assigned_staff_id,r.customer_note,r.staff_note,r.created_at,r.updated_at,r.transaction_id,
            ${RENEWAL_EXPIRY_SQL} AS expires_on,
            v.vehicle_number,v.owner_name,v.owner_phone,v.vehicle_class,v.maker_desc,v.maker_model,v.fuel_type,v.registering_authority,v.insurance_company,v.insurance_policy_no,v.approval_status,
            c.full_name AS customer_name,c.phone AS customer_phone,c.email AS customer_email,
            s.full_name AS staff_name,
            t.reference AS payment_reference,t.amount AS payment_amount,t.status AS payment_status,t.payment_type,t.method AS payment_method,
            t.manual_utr AS payment_utr,t.manual_paid_on AS payment_paid_on,t.created_at AS payment_created_at,(t.manual_proof_data IS NOT NULL) AS payment_has_proof,
            CASE WHEN jsonb_typeof(t.metadata->'documents')='array' THEN t.metadata->'documents' ELSE NULL END AS payment_documents
     FROM renewal_requests r
     JOIN vehicles v ON v.id=r.vehicle_id
     JOIN accounts c ON c.id=r.customer_id
     LEFT JOIN accounts s ON s.id=r.assigned_staff_id
     LEFT JOIN transactions t ON t.id=r.transaction_id
     WHERE ${where}
     ORDER BY CASE WHEN r.status IN ('new','assigned','in_progress') THEN 0 ELSE 1 END,r.created_at DESC LIMIT 500`,
    values
  );
  res.json({items:rows});
}));
app.post('/api/customer/renewal-requests',requireAccount,requireRole('customer'),asyncRoute(async(req,res)=>{
  const vehicleId=String(req.body?.vehicle_id||''),document=String(req.body?.document_key||''),allowed=['Insurance','Fitness certificate','Road tax','PUC certificate','Permit','National permit','Transport certificate','LMV / MC / MG'];
  if(!allowed.includes(document))return res.status(400).json({error:'Choose a valid document type.'});
  if(!/^\d+$/.test(vehicleId))return res.status(400).json({error:'Choose a vehicle.'});
  const vehicle=(await pool.query('SELECT id,assigned_staff_id FROM vehicles WHERE id=$1 AND customer_id=$2 AND deleted_at IS NULL',[vehicleId,req.account!.id])).rows[0];
  if(!vehicle)return res.status(404).json({error:'Vehicle not found in your account.'});
  // One open request per vehicle and document: asking again returns the request already in progress.
  const {rows}=await pool.query(`INSERT INTO renewal_requests(vehicle_id,customer_id,document_key,assigned_staff_id,customer_note) VALUES($1,$2,$3,$4,$5)
    ON CONFLICT (vehicle_id,document_key) WHERE status IN ('new','assigned','in_progress') DO NOTHING RETURNING id,status,assigned_staff_id,created_at`,[vehicle.id,req.account!.id,document,vehicle.assigned_staff_id,String(req.body?.customer_note||'').slice(0,1000)]);
  if(rows[0])return res.status(201).json({item:rows[0],existing:false});
  const open=(await pool.query(`SELECT id,status,assigned_staff_id,created_at FROM renewal_requests WHERE vehicle_id=$1 AND document_key=$2 AND status IN ('new','assigned','in_progress')`,[vehicle.id,document])).rows[0];
  res.json({item:open,existing:true});
}));
app.get('/api/customer/renewal-requests',requireAccount,requireRole('customer'),asyncRoute(async(req,res)=>{
  const {rows}=await pool.query(`SELECT r.id,r.vehicle_id,r.document_key,
      CASE WHEN r.status IN ('new','assigned') AND t.status='pending' THEN 'payment_pending' ELSE r.status END AS status,
      r.staff_note,r.created_at,r.updated_at,v.vehicle_number,${RENEWAL_EXPIRY_SQL} AS expires_on,t.reference AS payment_reference,t.amount AS payment_amount,t.status AS payment_status
    FROM renewal_requests r JOIN vehicles v ON v.id=r.vehicle_id LEFT JOIN transactions t ON t.id=r.transaction_id
    WHERE r.customer_id=$1 ORDER BY r.created_at DESC LIMIT 100`,[req.account!.id]);
  res.json({items:rows});
}));
app.patch('/api/renewal-requests/:id',requireAccount,requireRole('admin','staff'),asyncRoute(async(req,res)=>{
  const status=String(req.body?.status||'');
  if(!['new','assigned','in_progress','completed','declined'].includes(status)) return res.status(400).json({error:'Choose a valid renewal-request status.'});
  const staffId=req.body?.assigned_staff_id?String(req.body.assigned_staff_id):null;
  if(req.account!.role==='admin'&&staffId){
    const valid=await pool.query("SELECT id FROM accounts WHERE id=$1 AND role='staff' AND status='active'",[staffId]);
    if(!valid.rows[0])return res.status(400).json({error:'Choose an active staff member.'});
  }
  if(req.account!.role==='staff'&&req.body?.assigned_staff_id)return res.status(403).json({error:'Only an administrator can assign a renewal request.'});
  
  // When staff updates/processes an unassigned request, automatically assign to them if unassigned:
  const targetStaffId = req.account!.role==='admin' ? staffId : (req.account!.id);

  const {rows}=await pool.query(
    `UPDATE renewal_requests r
     SET status=$1,
         assigned_staff_id=CASE
           WHEN $2='admin' AND $3::bigint IS NOT NULL THEN $3
           WHEN $2='staff' AND r.assigned_staff_id IS NULL THEN $6
           ELSE r.assigned_staff_id
         END,
         staff_note=COALESCE($4,r.staff_note),
         updated_at=NOW()
     FROM vehicles v
     WHERE r.id=$5 AND v.id=r.vehicle_id AND ($2='admin' OR r.assigned_staff_id IS NULL OR r.assigned_staff_id=$6 OR v.assigned_staff_id=$6)
     RETURNING r.id,r.status,r.assigned_staff_id,r.staff_note,r.customer_id,r.document_key,v.vehicle_number`,
    [status,req.account!.role,staffId,String(req.body?.staff_note||'').slice(0,1000)||null,req.params.id,req.account!.id]
  ).catch((error:any)=>{if(error?.code==='23505')return {rows:[{conflict:true}]} as any;throw error;});
  if(rows[0]?.conflict)return res.status(409).json({error:'This vehicle already has another open renewal for this document. Close that one first.'});
  if(!rows[0])return res.status(404).json({error:'Renewal request not found or not accessible.'});
  // Completing a renewal can record the new expiry date on the vehicle so the customer sees it as valid.
  const newExpiry=String(req.body?.new_expiry||'');
  const expiryColumn=RENEWAL_DOCUMENT_COLUMNS[rows[0].document_key];
  if(status==='completed'&&expiryColumn&&/^\d{4}-\d{2}-\d{2}$/.test(newExpiry)&&!Number.isNaN(new Date(`${newExpiry}T00:00:00Z`).getTime())){
    await pool.query(`UPDATE vehicles SET ${expiryColumn}=$1,updated_at=NOW() WHERE id=(SELECT vehicle_id FROM renewal_requests WHERE id=$2)`,[newExpiry,rows[0].id]);
  }
  
  // Log the activity with staff ID and name
  const staffActor = (await pool.query('SELECT full_name FROM accounts WHERE id=$1', [req.account!.id])).rows[0];
  const staffName = staffActor?.full_name || 'Staff';
  await pool.query(
    `INSERT INTO activity_logs (account_id, action, description)
     VALUES ($1, 'renewal_status_updated', $2)`,
    [req.account!.id, `Renewal #${rows[0].id} (${rows[0].document_key} for ${rows[0].vehicle_number}) marked as ${status} by ${staffName} (ID: ${req.account!.id})`]
  );

  const customerMessage:Record<string,string>={assigned:'assigned to our team',in_progress:'our team is working on it',completed:`renewed${/^\d{4}-\d{2}-\d{2}$/.test(newExpiry)?` (valid until ${newExpiry})`:''}`,declined:`declined${rows[0].staff_note?`: ${rows[0].staff_note}`:''}`};
  if(customerMessage[status]&&rows[0].customer_id)void notifyCustomer(rows[0].customer_id,status==='completed'?'Renewal completed':'Renewal update',`${rows[0].document_key} for ${rows[0].vehicle_number}: ${customerMessage[status]}.`,{type:'renewal'});
  const {customer_id:_c,document_key:_d,vehicle_number:_v,...item}=rows[0];
  res.json({item});
}));
app.get('/api/challans',requireAccount,requireRole('admin','staff','customer'),asyncRoute(async(req,res)=>{
  const params:unknown[]=[];let where='v.deleted_at IS NULL';if(req.account!.role==='customer'){params.push(req.account!.id);where+=` AND v.customer_id=$${params.length}`;}if(req.account!.role==='staff'){params.push(req.account!.id);where+=` AND v.assigned_staff_id=$${params.length}`;}const {rows}=await pool.query(`SELECT c.*,v.vehicle_number,v.owner_name,a.full_name AS customer_name FROM challans c JOIN vehicles v ON v.id=c.vehicle_id LEFT JOIN accounts a ON a.id=v.customer_id WHERE ${where} AND c.data_source='perione' ORDER BY c.last_synced_at DESC NULLS LAST,c.created_at DESC LIMIT 300`,params);res.json({items:rows});
}));
/** Fetches a vehicle's e-Challans from PeriOne Vahan and stores them. Returns the HTTP status and body to send. */
async function syncChallansFromPerione(vehicle:{id:string|number;vehicle_number:string}):Promise<{status:number;body:any}>{
  const number=String(vehicle.vehicle_number).trim().toUpperCase();
  const {rows:configs}=await pool.query("SELECT * FROM integration_configs WHERE service_key='vehicle_by_number' AND challan_enabled=true");const config=configs[0];if(!config)return {status:503,body:{error:'PeriOne e-Challan lookup is not configured. Ask an administrator to set it up in Integrations.'}};
  let url:URL;try{url=new URL(config.challan_endpoint_path,config.base_url.endsWith('/')?config.base_url:`${config.base_url}/`);}catch{return {status:503,body:{error:'PeriOne e-Challan configuration is invalid.'}};}if(url.origin!==new URL(config.base_url).origin)return {status:503,body:{error:'e-Challan endpoint must use the configured PeriOne host.'}};
  const headers:Record<string,string>={Accept:'application/json'};try{if(config.headers_ciphertext)Object.assign(headers,JSON.parse(decryptIntegrationSecret(config.headers_ciphertext)));}catch{return {status:503,body:{error:'Saved PeriOne credentials could not be read. Ask an administrator to re-save them.'}};}
  const params={...(config.challan_request_params||{}),[config.challan_param_name||'vehicle_number']:number};if(config.challan_http_method==='GET'||config.challan_param_location==='query')for(const [k,v] of Object.entries(params))url.searchParams.set(k,typeof v==='string'?v:JSON.stringify(v));
  let response:globalThis.Response;try{response=await fetch(url,{method:config.challan_http_method||'POST',headers:{...headers,...(config.challan_http_method==='POST'&&config.challan_param_location==='body'?{'Content-Type':'application/json'}:{})},signal:AbortSignal.timeout(15000),...(config.challan_http_method==='POST'&&config.challan_param_location==='body'?{body:JSON.stringify(params)}:{})});}catch{return {status:502,body:{error:'PeriOne e-Challan service could not be reached.'}};}if(!response.ok)return {status:502,body:{error:'PeriOne e-Challan service returned an error.'}};let result:any;try{result=await response.json();}catch{return {status:502,body:{error:'PeriOne returned an unreadable e-Challan response.'}};}
  const path=(value:any,p:string)=>p.split('.').filter(Boolean).reduce((x,k)=>x==null?undefined:x[k],value);let root=config.challan_response_root?path(result,config.challan_response_root):result;const aliases=['challans','challan_details','challanDetails','data','result','results','records','response'];let records=Array.isArray(root)?root:aliases.map(k=>root?.[k]).find(Array.isArray);if(!records&&root&&typeof root==='object')records=[root];if(!records)records=[];
  const map=config.challan_field_map||{},pick=(row:any,key:string,alts:string[])=>{const mapped=map[key]?path(row,String(map[key])):undefined;if(mapped!==undefined&&mapped!==null)return mapped;for(const a of alts){const v=path(row,a);if(v!==undefined&&v!==null)return v;}return '';},syncedAt=new Date();
  const saved=[];for(const raw of records){const challanNumber=String(pick(raw,'challan_number',['challan_number','challanNo','challan_no','number','id'])||'').trim();const amount=Number(String(pick(raw,'amount',['amount','challan_amount','fine_amount'])||'0').replace(/[^0-9.-]/g,''));if(!challanNumber||!Number.isFinite(amount))continue;const rawStatus=String(pick(raw,'status',['status','payment_status','challan_status'])||'open').toLowerCase();const status=/paid|settled|closed/.test(rawStatus)?'paid':/disput|cancel/.test(rawStatus)?(rawStatus.includes('cancel')?'cancelled':'disputed'):'open';const issued=pick(raw,'issued_on',['issued_on','challan_date','date','created_at']),due=pick(raw,'due_on',['due_on','due_date','payment_due_date']);
    const {rows}=await pool.query(`INSERT INTO challans(vehicle_id,challan_number,issuing_authority,offence,issued_on,due_on,amount,status,data_source,provider_data,last_synced_at) VALUES($1,$2,$3,$4,$5::date,$6::date,$7,$8,'perione',$9::jsonb,$10) ON CONFLICT(vehicle_id,challan_number) DO UPDATE SET issuing_authority=EXCLUDED.issuing_authority,offence=EXCLUDED.offence,issued_on=EXCLUDED.issued_on,due_on=EXCLUDED.due_on,amount=EXCLUDED.amount,status=EXCLUDED.status,data_source='perione',provider_data=EXCLUDED.provider_data,last_synced_at=EXCLUDED.last_synced_at,updated_at=NOW() RETURNING *`,[vehicle.id,challanNumber,String(pick(raw,'issuing_authority',['issuing_authority','authority','department'])||''),String(pick(raw,'offence',['offence','violation','challan_description','description'])||''),issued||null,due||null,amount,status,JSON.stringify(raw),syncedAt]);saved.push(rows[0]);}
  return {status:200,body:{items:saved,vehicle_number:vehicle.vehicle_number,checked_at:syncedAt.toISOString(),provider_count:records.length}};
}
app.post('/api/integrations/perione/challans',requireAccount,requireRole('admin','staff'),asyncRoute(async(req,res)=>{
  const number=String(req.body?.vehicle_number||'').trim().toUpperCase();if(!/^[A-Z0-9 -]{4,20}$/.test(number))return res.status(400).json({error:'Enter a valid vehicle registration number.'});
  const {rows:vehicles}=await pool.query("SELECT id,vehicle_number FROM vehicles WHERE upper(vehicle_number)=upper($1) AND ($2='admin' OR assigned_staff_id=$3) ORDER BY created_at DESC LIMIT 1",[number,req.account!.role,req.account!.id]);const vehicle=vehicles[0];if(!vehicle)return res.status(404).json({error:'Vehicle not found or not assigned to this staff account.'});
  const result=await syncChallansFromPerione(vehicle);res.status(result.status).json(result.body);
}));
// Customers check fines for vehicles in their own account. Each check is a paid PeriOne call, so it is rate-limited.
const customerChallanChecks=new Map<string,{count:number;resetAt:number}>();
app.post('/api/customer/challans/check',requireAccount,requireRole('customer'),asyncRoute(async(req,res)=>{
  const number=String(req.body?.vehicle_number||'').trim().toUpperCase().replace(/\s+/g,'');if(!/^[A-Z0-9-]{4,20}$/.test(number))return res.status(400).json({error:'Enter a valid vehicle registration number.'});
  const {rows:vehicles}=await pool.query("SELECT id,vehicle_number FROM vehicles WHERE upper(replace(vehicle_number,' ',''))=$1 AND customer_id=$2 AND deleted_at IS NULL ORDER BY created_at DESC LIMIT 1",[number,req.account!.id]);const vehicle=vehicles[0];
  if(!vehicle)return res.status(404).json({error:'Add this vehicle to your account first. You can check fines for your own vehicles.'});
  const key=String(req.account!.id),now=Date.now(),limit=customerChallanChecks.get(key);
  if(limit&&limit.resetAt>now&&limit.count>=10)return res.status(429).json({error:'You have checked fines many times in the last hour. Try again later.'});
  if(!limit||limit.resetAt<=now)customerChallanChecks.set(key,{count:1,resetAt:now+3600_000});else limit.count+=1;
  const result=await syncChallansFromPerione(vehicle);
  if(result.status===503)return res.status(503).json({error:'Fine checks are not available right now. Please try again later or contact JMR.'});
  res.status(result.status).json(result.body);
}));
app.post('/api/challans',requireAccount,requireRole('admin','staff'),(_req,res)=>res.status(410).json({error:'Fine records must be retrieved from PeriOne Vahan using the vehicle registration number.'}));
app.patch('/api/challans/:id/status',requireAccount,requireRole('admin','staff'),(_req,res)=>res.status(410).json({error:'Challan payment status is supplied by PeriOne Vahan and cannot be edited here.'}));
// ------------------------------------------------------------------ Ads (promotions)
// placement: banner (home slider), floating (closable card over the app), fullscreen (image or video over the app).
const LIVE_AD = "status IN ('active','scheduled') AND (starts_at IS NULL OR starts_at<=NOW()) AND (ends_at IS NULL OR ends_at>NOW())";
const adColumns = `p.id,p.title,p.target_url,p.starts_at,p.ends_at,p.status,p.created_at,p.updated_at,p.placement,p.media_type,p.image_mime AS media_mime,p.frequency,p.close_delay_seconds,
  octet_length(p.image_data)::int AS media_bytes`;
app.get('/api/promotions',requireAccount,requireRole('admin'),asyncRoute(async(_req,res)=>{
  const {rows}=await pool.query(`SELECT ${adColumns},'/api/promotions/'||p.id||'/media?v='||extract(epoch FROM p.updated_at)::bigint AS media_url,
    COALESCE(e.impressions,0)::int impressions,COALESCE(e.clicks,0)::int clicks,COALESCE(e.closes,0)::int closes
    FROM promotions p LEFT JOIN LATERAL(SELECT COUNT(*) FILTER(WHERE event_type='impression') impressions,COUNT(*) FILTER(WHERE event_type='click') clicks,
      COUNT(*) FILTER(WHERE event_type='close') closes FROM promotion_events WHERE promotion_id=p.id)e ON TRUE ORDER BY p.created_at DESC`);
  res.json({items:rows});
}));
/** Reads the uploaded image or video from the request body and checks its real type and size for the placement. */
function readAdMedia(body:any,placement:string):{error:string}|{data:Buffer;mime:string;mediaType:'image'|'video'}{
  const data=decodeBase64(body?.media_data??body?.image_data);
  if(!data)return {error:'Choose an image or video for the ad.'};
  const detected=detectAdMime(data);
  if(!detected)return {error:'Upload a PNG, JPEG or WebP image, or an MP4 or WebM video.'};
  if(detected.mediaType==='video'&&placement!=='fullscreen')return {error:'Videos can only be used for full-screen ads. Use an image for banners and floating ads.'};
  if(detected.mediaType==='image'&&data.length>MAX_AD_IMAGE_BYTES)return {error:'Ad images must be under 5 MB.'};
  if(detected.mediaType==='video'&&data.length>MAX_AD_VIDEO_BYTES)return {error:'Ad videos must be under 25 MB. Shorten or compress the video.'};
  return {data,...detected};
}
app.post('/api/promotions',requireAccount,requireRole('admin'),asyncRoute(async(req,res)=>{
  const fields=readAdFields(req.body);if('error' in fields)return res.status(400).json({error:fields.error});
  const media=readAdMedia(req.body,fields.placement);if('error' in media)return res.status(400).json({error:media.error});
  const status=fields.starts_at&&new Date(fields.starts_at)>new Date()?'scheduled':'active';
  const {rows}=await pool.query(`INSERT INTO promotions(title,image_data,image_mime,media_type,target_url,starts_at,ends_at,status,placement,frequency,close_delay_seconds,created_by)
    VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12) RETURNING id,title,status,placement`,
    [fields.title,media.data,media.mime,media.mediaType,fields.target_url,fields.starts_at,fields.ends_at,status,fields.placement,fields.frequency,fields.close_delay_seconds,req.account!.id]);
  res.status(201).json({item:rows[0]});
}));
// Edit an ad's details; a new image/video is optional.
app.patch('/api/promotions/:id',requireAccount,requireRole('admin'),asyncRoute(async(req,res)=>{
  const fields=readAdFields(req.body);if('error' in fields)return res.status(400).json({error:fields.error});
  const current=await pool.query('SELECT media_type FROM promotions WHERE id=$1',[req.params.id]);
  if(!current.rows[0])return res.status(404).json({error:'Ad not found.'});
  let media:{data:Buffer;mime:string;mediaType:'image'|'video'}|null=null;
  if(req.body?.media_data){const read=readAdMedia(req.body,fields.placement);if('error' in read)return res.status(400).json({error:read.error});media=read;}
  else if(current.rows[0].media_type==='video'&&fields.placement!=='fullscreen')return res.status(400).json({error:'This ad is a video. Videos can only be full-screen ads, so upload an image to move it.'});
  const {rows}=await pool.query(`UPDATE promotions SET title=$1,target_url=$2,starts_at=$3,ends_at=$4,placement=$5,frequency=$6,close_delay_seconds=$7,
      image_data=COALESCE($8,image_data),image_mime=COALESCE($9,image_mime),media_type=COALESCE($10,media_type),updated_at=NOW()
    WHERE id=$11 RETURNING id,title,status,placement`,
    [fields.title,fields.target_url,fields.starts_at,fields.ends_at,fields.placement,fields.frequency,fields.close_delay_seconds,media?.data??null,media?.mime??null,media?.mediaType??null,req.params.id]);
  forgetMedia(`ad:${req.params.id}:`);
  res.json({item:rows[0]});
}));
app.patch('/api/promotions/:id/status',requireAccount,requireRole('admin'),asyncRoute(async(req,res)=>{const status=String(req.body?.status||'');if(!['draft','scheduled','active','paused','ended'].includes(status))return res.status(400).json({error:'Choose a valid promotion status.'});const {rows}=await pool.query('UPDATE promotions SET status=$1,updated_at=NOW() WHERE id=$2 RETURNING id,status',[status,req.params.id]);if(!rows[0])return res.status(404).json({error:'Promotion not found.'});forgetMedia(`ad:${req.params.id}:`);res.json({item:rows[0]});}));
app.delete('/api/promotions/:id',requireAccount,requireRole('admin'),asyncRoute(async(req,res)=>{
  const {rowCount}=await pool.query('DELETE FROM promotions WHERE id=$1',[req.params.id]);
  if(!rowCount)return res.status(404).json({error:'Ad not found.'});
  forgetMedia(`ad:${req.params.id}:`);res.json({ok:true});
}));
// Admin preview of any ad's media, live or not.
app.get('/api/promotions/:id/media',requireAccount,requireRole('admin'),asyncRoute(async(req,res)=>{
  const {rows}=await pool.query('SELECT image_data,image_mime FROM promotions WHERE id=$1',[req.params.id]);
  if(!rows[0])return res.sendStatus(404);
  sendMedia(req,res,rows[0].image_data,rows[0].image_mime,'private,no-store');
}));
// Live ads for visitors and customers. ?placement=banner|floating|fullscreen (default banner, which is what older app builds expect).
app.get('/api/public/promotions',asyncRoute(async(req,res)=>{
  const placement=asPlacement(req.query.placement??'banner');
  const {rows}=await pool.query(`SELECT id,title,target_url,placement,media_type,image_mime AS media_mime,frequency,close_delay_seconds,
      '/api/public/promotions/'||id||'/image?v='||extract(epoch FROM updated_at)::bigint AS image_url,
      '/api/public/promotions/'||id||'/image?v='||extract(epoch FROM updated_at)::bigint AS media_url
    FROM promotions WHERE placement=$1 AND ${LIVE_AD} ORDER BY created_at DESC LIMIT $2`,[placement,placement==='banner'?10:1]);
  res.json({items:rows});
}));
// Admin preview of an ad that is not live yet (paused, scheduled, draft): a signed link that works for 15 minutes.
// Video players and images load it without the session cookie, so it also works across origins in development.
const adPreviewSecret = randomBytes(32);
const signAdPreview = (id: string, expires: number) => createHmac('sha256', adPreviewSecret).update(`${id}:${expires}`).digest('hex');
function validAdPreview(id: string, token: unknown) {
  const [exp, sig] = String(token ?? '').split('.');
  const expires = Number(exp);
  if (!Number.isInteger(expires) || expires < Date.now() / 1000 || !sig) return false;
  return secretEqualHex(sig, signAdPreview(id, expires));
}
app.get('/api/promotions/:id/preview-url',requireAccount,requireRole('admin'),asyncRoute(async(req,res)=>{
  const id=String(req.params.id);if(!/^\d+$/.test(id))return res.sendStatus(404);
  const {rows}=await pool.query('SELECT extract(epoch FROM updated_at)::bigint AS v FROM promotions WHERE id=$1',[id]);
  if(!rows[0])return res.status(404).json({error:'Ad not found.'});
  const expires=Math.floor(Date.now()/1000)+15*60;
  res.json({url:`/api/public/promotions/${id}/image?v=${rows[0].v}&preview=${expires}.${signAdPreview(id,expires)}`});
}));
app.get('/api/public/promotions/:id/image',asyncRoute(async(req,res)=>{
  const id=String(req.params.id);if(!/^\d+$/.test(id))return res.sendStatus(404);
  const preview=validAdPreview(id,req.query.preview);
  const live=await pool.query(`SELECT extract(epoch FROM updated_at)::bigint AS v FROM promotions WHERE id=$1${preview?'':` AND ${LIVE_AD}`}`,[id]);
  if(!live.rows[0])return res.sendStatus(404);
  const item=await cachedMedia(`ad:${id}:${live.rows[0].v}`,async()=>{const {rows}=await pool.query('SELECT image_data,image_mime FROM promotions WHERE id=$1',[id]);return rows[0]?{data:rows[0].image_data as Buffer,mime:String(rows[0].image_mime)}:null;});
  if(!item)return res.sendStatus(404);
  sendMedia(req,res,item.data,item.mime,preview?'private,no-store':'public,max-age=300');
}));
app.post('/api/public/promotions/:id/event',asyncRoute(async(req,res)=>{const event=String(req.body?.event||''),token=String(req.body?.visitor_token||'').slice(0,100);if(!['impression','click','close'].includes(event)||!token)return res.status(400).json({error:'Invalid event.'});await pool.query("INSERT INTO promotion_events(promotion_id,event_type,visitor_token) SELECT id,$2,$3 FROM promotions WHERE id=$1 AND status='active' ON CONFLICT DO NOTHING",[req.params.id,event,token]);res.json({ok:true});}));

// ------------------------------------------------------------------ App logo
// Shown in the app header, sign-in screens and portals. Falls back to the document logo, then the built-in JMR logo.
async function loadAppLogo():Promise<{data:Buffer;mime:string;version:string;source:'app'|'document'|'builtin'}|null>{
  const {rows}=await pool.query("SELECT value,extract(epoch FROM updated_at)::bigint AS v FROM settings WHERE key='app_logo'");
  if(rows[0]?.value?.data){const data=Buffer.from(String(rows[0].value.data),'base64'),d=detectAdMime(data);if(d&&d.mediaType==='image')return {data,mime:d.mime,version:`a${rows[0].v}`,source:'app'};}
  const {logo,customLogo}=await loadBranding();
  if(!logo)return null;
  // A fingerprint of the image itself, so replacing the built-in logo file (or the document logo) changes the URL
  // and browsers fetch the new one instead of a cached copy.
  const version=`${customLogo?'d':'b'}${createHash('sha256').update(logo.data).digest('hex').slice(0,12)}`;
  return {data:logo.data,mime:logo.mime,version,source:customLogo?'document':'builtin'};
}
app.get('/api/public/branding',asyncRoute(async(_req,res)=>{
  const logo=await loadAppLogo();
  res.json({logo_url:logo?`/api/public/app-logo?v=${logo.version}`:null,logo_source:logo?.source??null});
}));
app.get('/api/public/app-logo',asyncRoute(async(req,res)=>{
  const logo=await loadAppLogo();if(!logo)return res.sendStatus(404);
  // The URL carries the version, so a new upload is picked up straight away and old URLs can be cached.
  sendMedia(req,res,logo.data,logo.mime,req.query.v?'public,max-age=86400':'no-cache');
}));
app.get('/api/settings/app-logo',requireAccount,requireRole('admin'),asyncRoute(async(_req,res)=>{
  const logo=await loadAppLogo();
  res.json({logo_url:logo?`/api/public/app-logo?v=${logo.version}`:null,source:logo?.source??null});
}));
app.patch('/api/settings/app-logo',requireAccount,requireRole('admin'),asyncRoute(async(req,res)=>{
  if(req.body?.remove===true){await pool.query("DELETE FROM settings WHERE key='app_logo'");}
  else{
    const data=decodeBase64(req.body?.logo_data);const d=data?detectAdMime(data):null;
    if(!data||!d||d.mediaType!=='image')return res.status(400).json({error:'Upload the logo as a PNG, JPEG or WebP image.'});
    if(data.length>MAX_APP_LOGO_BYTES)return res.status(400).json({error:'The logo must be under 2 MB.'});
    await pool.query(`INSERT INTO settings(key,value,updated_by) VALUES('app_logo',$1::jsonb,$2)
      ON CONFLICT(key) DO UPDATE SET value=EXCLUDED.value,updated_by=EXCLUDED.updated_by,updated_at=NOW()`,[JSON.stringify({mime:d.mime,data:data.toString('base64')}),req.account!.id]);
  }
  const logo=await loadAppLogo();
  res.json({logo_url:logo?`/api/public/app-logo?v=${logo.version}`:null,source:logo?.source??null});
}));
app.get('/api/settings/notifications',requireAccount,requireRole('admin'),asyncRoute(async(_req,res)=>{const {rows}=await pool.query('SELECT channel,enabled,provider,public_config,secrets_ciphertext,updated_at FROM notification_channels ORDER BY channel');res.json({items:rows.map(row=>{let s={};try{s=JSON.parse(decryptIntegrationSecret(row.secrets_ciphertext||''));}catch{}return {...row,secrets_ciphertext:undefined,secret_configured:Object.values(s).some(Boolean),secret_keys:Object.keys(s)};})});}));
app.patch('/api/settings/notifications/:channel',requireAccount,requireRole('admin'),asyncRoute(async(req,res)=>{const channel=String(req.params.channel);if(!['sms','whatsapp','email'].includes(channel))return res.status(404).json({error:'Unknown channel.'});const {rows:found}=await pool.query('SELECT secrets_ciphertext FROM notification_channels WHERE channel=$1',[channel]);if(!found[0])return res.status(404).json({error:'Channel not found.'});let secrets:Record<string,string>={};try{secrets=found[0].secrets_ciphertext?JSON.parse(decryptIntegrationSecret(found[0].secrets_ciphertext)):{};}catch{return res.status(503).json({error:'Saved credentials cannot be read. Re-enter them.'});}if(req.body?.clear_secret===true)secrets={};if(String(req.body?.secret||''))secrets.password=String(req.body.secret);const provider=String(req.body?.provider||'');const config=req.body?.public_config||{};if(!config||typeof config!=='object'||Array.isArray(config))return res.status(400).json({error:'Channel settings must be a JSON object.'});const allowed=channel==='sms'?['bhashsms']:channel==='whatsapp'?['bhashsms','http_api','meta','meta_cloud']:['smtp'];if(!allowed.includes(provider))return res.status(400).json({error:'Choose a supported channel provider.'});if(req.body?.enabled&&channel==='email'&&(!config.host||!config.username||!config.from_email||!secrets.password))return res.status(400).json({error:'Complete SMTP host, username, from address, and password first.'});if(req.body?.enabled&&channel==='sms'&&(!config.username||!secrets.password||!config.sender_id))return res.status(400).json({error:'Complete the BhashSMS username, password, and approved sender ID first.'});if(req.body?.enabled&&channel==='whatsapp'&&provider==='http_api'&&(!config.endpoint||!secrets.password))return res.status(400).json({error:'Complete WhatsApp API endpoint and bearer token first.'});if(req.body?.enabled&&channel==='whatsapp'&&(provider==='meta'||provider==='meta_cloud')&&(!config.phone_number_id||!secrets.password))return res.status(400).json({error:'Complete Meta WhatsApp Phone Number ID and Access Token first.'});if(req.body?.enabled&&channel==='whatsapp'&&provider==='bhashsms'&&(!config.username||!config.sender_id||!secrets.password))return res.status(400).json({error:'Complete BhashSMS endpoint, username, password, and sender ID first.'});if(req.body?.enabled&&channel==='whatsapp'&&provider==='bhashsms'&&['template_expired','template_critical','template_urgent','template_warning'].some(key=>!String(config[key]||'').trim()))return res.status(400).json({error:'Enter all four approved BhashSMS expiry template IDs.'});const cipher=Object.keys(secrets).length?encryptIntegrationSecret(JSON.stringify(secrets)):'';const result=await pool.query('UPDATE notification_channels SET enabled=$1,provider=$2,public_config=$3::jsonb,secrets_ciphertext=$4,updated_by=$5,updated_at=NOW() WHERE channel=$6 RETURNING channel,enabled,provider,public_config,updated_at',( [req.body?.enabled===true,provider,JSON.stringify(config),cipher,req.account!.id,channel]));res.json({item:{...result.rows[0],secret_configured:Boolean(cipher)}});}));
app.get('/api/settings/message-templates',requireAccount,requireRole('admin'),asyncRoute(async(_req,res)=>{const {rows}=await pool.query('SELECT id,template_key,channel,title,body,enabled,updated_at FROM message_templates ORDER BY channel,title');res.json({items:rows});}));
app.patch('/api/settings/message-templates/:id',requireAccount,requireRole('admin'),asyncRoute(async(req,res)=>{const title=String(req.body?.title||'').trim(),body=String(req.body?.body||'').trim();if(title.length<2||body.length<5||body.length>4000)return res.status(400).json({error:'Template title and message are required.'});const {rows}=await pool.query('UPDATE message_templates SET title=$1,body=$2,enabled=$3,updated_by=$4,updated_at=NOW() WHERE id=$5 RETURNING *',[title,body,req.body?.enabled!==false,req.account!.id,req.params.id]);if(!rows[0])return res.status(404).json({error:'Template not found.'});res.json({item:rows[0]});}));
export async function sendNotification(channel:string,destination:string,message:string,waTemplate?:string,waParams:string[]=[],subject?:string,extra:{auth?:boolean}={}){
  const {rows}=await pool.query('SELECT * FROM notification_channels WHERE channel=$1 AND enabled=true',[channel]);const config=rows[0];if(!config)throw Error(`${channel} is not configured or enabled.`);let providerReference='';let responseText='';
  const secret=JSON.parse(decryptIntegrationSecret(config.secrets_ciphertext||''));const opts=config.public_config||{};
  if(channel==='email'){const transporter=nodemailer.createTransport({host:opts.host,port:Number(opts.port||587),secure:opts.secure===true,auth:{user:opts.username,pass:secret.password},tls:{rejectUnauthorized:opts.reject_unauthorized!==false}});const info=await transporter.sendMail({from:opts.from_email,to:destination,subject:subject?`${opts.subject_prefix||'JMR Transport Services'}: ${subject}`:(opts.subject_prefix||'JMR Transport Services'),text:message});providerReference=String(info.messageId||'');responseText='Accepted by SMTP server';}
  else if(channel==='sms'){
    // BhashSMS SMS: plain text that must match a DLT-registered template, sent from the approved sender ID.
    const url=bhashsmsUrl(opts,secret.password,destination);
    url.searchParams.set('sender',opts.sender_id);url.searchParams.set('text',message);
    url.searchParams.set('priority',opts.priority||'ndnd');url.searchParams.set('stype',opts.stype||'normal');
    const r=await fetch(url,{signal:AbortSignal.timeout(15000)});responseText=(await r.text()).trim().slice(0,1000);
    if(!r.ok)throw Error(`BhashSMS SMS returned ${r.status}.`);
    if(bhashsmsRejected(responseText))throw Error(`BhashSMS did not accept the SMS: ${responseText.slice(0,200)||'empty reply'}`);
    providerReference=responseText;}
  else if(config.provider==='bhashsms'){
    // BhashSMS WhatsApp: approved templates by name (text=), values in Params= (comma separated),
    // OTPs with stype=auth and their own sender ID, plain text only as a reply (htype=normal).
    const url=bhashsmsUrl(opts,secret.password,destination);
    url.searchParams.set('sender',extra.auth?(opts.otp_sender_id||opts.sender_id):opts.sender_id);
    url.searchParams.set('text',waTemplate||message);
    url.searchParams.set('stype',extra.auth?'auth':'normal');
    if(waParams.length)url.searchParams.set('Params',waParams.map(bhashsmsParam).join(','));
    if(!waTemplate)url.searchParams.set('htype','normal');
    const r=await fetch(url,{signal:AbortSignal.timeout(15000)});responseText=(await r.text()).trim().slice(0,1000);
    if(!r.ok)throw Error(`BhashSMS WhatsApp returned ${r.status}.`);
    if(bhashsmsRejected(responseText))throw Error(`BhashSMS did not accept the message: ${responseText.slice(0,200)||'empty reply'}`);
    providerReference=responseText;}
  else if(config.provider==='meta'||config.provider==='meta_cloud'){
    const phone = destination.replace(/\D/g, '');
    const phoneId = opts.phone_number_id || opts.phoneNumberId || '';
    const token = secret.password || secret.token || '';
    const metaUrl = `https://graph.facebook.com/v20.0/${phoneId}/messages`;
    const payload = waTemplate ? {
      messaging_product: 'whatsapp',
      recipient_type: 'individual',
      to: phone,
      type: 'template',
      template: {
        name: waTemplate,
        language: { code: opts.language_code || 'en' },
        components: waParams.length ? [{
          type: 'body',
          parameters: waParams.map(p => ({ type: 'text', text: p }))
        }] : undefined
      }
    } : {
      messaging_product: 'whatsapp',
      recipient_type: 'individual',
      to: phone,
      type: 'text',
      text: { body: message }
    };
    const r = await fetch(metaUrl, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'Authorization': `Bearer ${token}` },
      body: JSON.stringify(payload),
      signal: AbortSignal.timeout(12000)
    });
    responseText = (await r.text()).slice(0, 1000);
    if (!r.ok) throw Error(`Meta Cloud API WhatsApp returned ${r.status}: ${responseText}`);
    try { const parsed = JSON.parse(responseText); providerReference = parsed.messages?.[0]?.id || ''; } catch { providerReference = responseText; }
  } else {const r=await fetch(opts.endpoint,{method:'POST',headers:{'Content-Type':'application/json','Authorization':`Bearer ${secret.password}`},body:JSON.stringify({phone:destination,message,template_id:opts.template_id||undefined}),signal:AbortSignal.timeout(12000)});responseText=(await r.text()).slice(0,1000);if(!r.ok)throw Error(`WhatsApp provider returned ${r.status}.`);providerReference=responseText;}
  return {providerReference,responseText};
}
app.post('/api/notifications/send',requireAccount,requireRole('admin','staff'),asyncRoute(async(req,res)=>{const channel=String(req.body?.channel||''),destination=String(req.body?.destination||'').trim(),message=String(req.body?.message||'').trim();if(!['sms','whatsapp','email'].includes(channel)||!destination||message.length<1||message.length>4000)return res.status(400).json({error:'Choose a channel and enter a recipient and message.'});if(req.account!.role==='staff'){const allowed=await pool.query(`SELECT EXISTS(SELECT 1 FROM vehicles v LEFT JOIN accounts a ON a.id=v.customer_id WHERE v.assigned_staff_id=$1 AND (($2='email' AND a.email=$3) OR ($2<>'email' AND (v.owner_phone=$3 OR a.phone=$3)))) AS allowed`,[req.account!.id,channel,destination]);if(!allowed.rows[0].allowed)return res.status(403).json({error:'Staff can only message customers connected to their assigned vehicles.'});}const templateName=String(req.body?.template_name||'').trim(),templateParams=Array.isArray(req.body?.template_params)?req.body.template_params.map(String):String(req.body?.template_params||'').split(',').map(x=>x.trim()).filter(Boolean);if(channel==='whatsapp'&&templateName&&!/^[A-Za-z0-9_-]{2,100}$/.test(templateName))return res.status(400).json({error:'Enter a valid approved WhatsApp template ID.'});let result;try{result=await sendNotification(channel,destination,message,templateName||undefined,templateParams);const {rows}=await pool.query("INSERT INTO message_logs(channel,destination,message,status,provider_reference,provider_response,sent_at,sent_by) VALUES($1,$2,$3,'sent',$4,$5,NOW(),$6) RETURNING id,status",[channel,destination,message,result.providerReference,result.responseText,req.account!.id]);res.status(201).json({message:rows[0]});}catch(error){await pool.query("INSERT INTO message_logs(channel,destination,message,status,provider_response,sent_by) VALUES($1,$2,$3,'failed',$4,$5)",[channel,destination,message,String(error).slice(0,1000),req.account!.id]);return res.status(424).json({error:error instanceof Error?error.message:'Message delivery failed.'});}}));
app.post('/api/notifications/broadcast',requireAccount,requireRole('admin'),asyncRoute(async(req,res)=>{const channel=String(req.body?.channel||''),message=String(req.body?.message||'').trim();if(!['sms','whatsapp','email'].includes(channel)||message.length<1||message.length>4000)return res.status(400).json({error:'Choose a channel and enter a message.'});const templateName=String(req.body?.template_name||'').trim(),templateParams=Array.isArray(req.body?.template_params)?req.body.template_params.map(String):String(req.body?.template_params||'').split(',').map(x=>x.trim()).filter(Boolean);const waConfig=channel==='whatsapp'?(await pool.query('SELECT provider FROM notification_channels WHERE channel=$1',['whatsapp'])).rows[0]:null;if(channel==='whatsapp'&&waConfig?.provider==='bhashsms'&&!/^[A-Za-z0-9_-]{2,100}$/.test(templateName))return res.status(400).json({error:'Add an approved BhashSMS template ID for this WhatsApp broadcast.'});const field=channel==='email'?'email':'phone';const {rows}=await pool.query(`SELECT id,full_name,${field} AS destination FROM accounts WHERE role='customer' AND status='active' AND ${field} IS NOT NULL AND ${field}<>'' ${channel==='whatsapp'?"AND whatsapp_opt_in=true":''} ORDER BY created_at LIMIT 500`);let sent=0,failed=0;for(const recipient of rows){const text=message.replaceAll('{{customer_name}}',recipient.full_name);try{const provider=await sendNotification(channel,recipient.destination,text,templateName||undefined,templateParams);await pool.query("INSERT INTO message_logs(channel,destination,message,status,provider_reference,provider_response,sent_at) VALUES($1,$2,$3,'sent',$4,$5,NOW())",[channel,recipient.destination,text,provider.providerReference,provider.responseText]);sent++;}catch(error){await pool.query("INSERT INTO message_logs(channel,destination,message,status,provider_response) VALUES($1,$2,$3,'failed',$4)",[channel,recipient.destination,text,String(error).slice(0,1000)]);failed++;}}res.json({total:rows.length,sent,failed});}));
// Alert Engine Settings & Dispatches
/** Alert engine settings plus the related on/off switches shown on the same admin screen. */
async function alertSettingsResponse() {
  const settings = await getAlertSettings();
  const { rows } = await pool.query("SELECT key, value FROM settings WHERE key IN ('auto_approve_matching_vahan','two_factor_admin_staff','otp_whatsapp_template')");
  const v = Object.fromEntries(rows.map(r => [r.key, r.value]));
  const channelRows = (await pool.query("SELECT channel, enabled FROM notification_channels")).rows;
  const channelStatus = Object.fromEntries(channelRows.map((r: any) => [r.channel, r.enabled === true]));
  return {
    ...settings,
    auto_approve_matching_vahan: v.auto_approve_matching_vahan === true || v.auto_approve_matching_vahan === 'true',
    two_factor_admin_staff: v.two_factor_admin_staff === true || v.two_factor_admin_staff === 'true',
    otp_whatsapp_template: typeof v.otp_whatsapp_template === 'string' ? v.otp_whatsapp_template : '',
    event_alert_channels: await eventAlertChannels(),
    channel_status: channelStatus,
  };
}

// Push notification device token registration (FCM)
app.post('/api/device-tokens', requireAccount, asyncRoute(async (req, res) => {
  const token = String(req.body?.token || '').trim();
  const platform = String(req.body?.platform || 'android').toLowerCase();
  if (!token || token.length < 10) return res.status(400).json({ error: 'Valid device token is required.' });
  if (!['android', 'ios', 'web'].includes(platform)) return res.status(400).json({ error: 'Invalid platform.' });
  await pool.query(
    `INSERT INTO device_push_tokens(account_id, device_token, platform, updated_at)
     VALUES($1, $2, $3, NOW())
     ON CONFLICT(device_token) DO UPDATE SET account_id=EXCLUDED.account_id, platform=EXCLUDED.platform, updated_at=NOW()`,
    [req.account!.id, token, platform]
  );
  res.json({ ok: true });
}));

app.delete('/api/device-tokens', requireAccount, asyncRoute(async (req, res) => {
  const token = String(req.body?.token || '').trim();
  if (token) {
    await pool.query('DELETE FROM device_push_tokens WHERE device_token=$1 AND account_id=$2', [token, req.account!.id]);
  }
  res.json({ ok: true });
}));
// The customer app schedules expiry reminders on the phone from the same days and time as the server's alerts.
app.get('/api/reminder-schedule', requireAccount, asyncRoute(async (_req, res) => {
  const { thresholds, sendTime } = await getAlertSettings();
  res.json({ days: [...new Set(thresholds)].filter(d => d >= 0 && d <= 365).sort((a, b) => b - a), send_time: sendTime });
}));
app.get('/api/settings/alerts', requireAccount, requireRole('admin'), asyncRoute(async (_req, res) => {
  res.json(await alertSettingsResponse());
}));

app.patch('/api/settings/alerts', requireAccount, requireRole('admin'), asyncRoute(async (req, res) => {
  const { thresholds, channels, template_map, send_time, retention_days, auto_approve_matching_vahan, two_factor_admin_staff, otp_whatsapp_template, event_alert_channels } = req.body || {};
  if (Array.isArray(event_alert_channels)) {
    const valid = [...new Set(event_alert_channels.map(String).filter(c => (EVENT_ALERT_CHANNELS as readonly string[]).includes(c)))];
    await pool.query("INSERT INTO settings(key, value, updated_by) VALUES('event_alert_channels', $1::jsonb, $2) ON CONFLICT(key) DO UPDATE SET value=EXCLUDED.value, updated_by=EXCLUDED.updated_by, updated_at=NOW()", [JSON.stringify(valid), req.account!.id]);
  }
  if (Array.isArray(thresholds)) {
    const validThresholds = [...new Set(thresholds.map(Number).filter(n => Number.isInteger(n) && n >= 0 && n <= 365))].sort((a, b) => b - a);
    if (!validThresholds.length) return res.status(400).json({ error: 'Keep at least one reminder day (0–365).' });
    await pool.query("INSERT INTO settings(key, value, updated_by) VALUES('alert_thresholds', $1::jsonb, $2) ON CONFLICT(key) DO UPDATE SET value=EXCLUDED.value, updated_by=EXCLUDED.updated_by, updated_at=NOW()", [JSON.stringify(validThresholds), req.account!.id]);
  }
  if (Array.isArray(channels)) {
    const validChannels = channels.filter(c => ['whatsapp', 'sms', 'email'].includes(c));
    await pool.query("INSERT INTO settings(key, value, updated_by) VALUES('alert_channels', $1::jsonb, $2) ON CONFLICT(key) DO UPDATE SET value=EXCLUDED.value, updated_by=EXCLUDED.updated_by, updated_at=NOW()", [JSON.stringify(validChannels), req.account!.id]);
  }
  if (template_map && typeof template_map === 'object') {
    const clean = Object.fromEntries(['expired', 'critical', 'urgent', 'warning', 'test']
      .filter(k => typeof template_map[k] === 'string' && /^[A-Za-z0-9_.-]{1,100}$/.test(template_map[k].trim()))
      .map(k => [k, template_map[k].trim()]));
    await pool.query("INSERT INTO settings(key, value, updated_by) VALUES('alert_templates', $1::jsonb, $2) ON CONFLICT(key) DO UPDATE SET value=EXCLUDED.value, updated_by=EXCLUDED.updated_by, updated_at=NOW()", [JSON.stringify(clean), req.account!.id]);
  }
  if (two_factor_admin_staff !== undefined) {
    await pool.query("INSERT INTO settings(key, value, updated_by) VALUES('two_factor_admin_staff', $1::jsonb, $2) ON CONFLICT(key) DO UPDATE SET value=EXCLUDED.value, updated_by=EXCLUDED.updated_by, updated_at=NOW()", [JSON.stringify(Boolean(two_factor_admin_staff)), req.account!.id]);
  }
  if (typeof otp_whatsapp_template === 'string') {
    const name = otp_whatsapp_template.trim();
    if (name && !/^[A-Za-z0-9_.-]{1,100}$/.test(name)) return res.status(400).json({ error: 'Template names use letters, numbers, dots, dashes and underscores.' });
    await pool.query("INSERT INTO settings(key, value, updated_by) VALUES('otp_whatsapp_template', $1::jsonb, $2) ON CONFLICT(key) DO UPDATE SET value=EXCLUDED.value, updated_by=EXCLUDED.updated_by, updated_at=NOW()", [JSON.stringify(name), req.account!.id]);
  }
  if (typeof send_time === 'string' && /^\d{2}:\d{2}$/.test(send_time)) {
    await pool.query("INSERT INTO settings(key, value, updated_by) VALUES('alert_send_time', $1::jsonb, $2) ON CONFLICT(key) DO UPDATE SET value=EXCLUDED.value, updated_by=EXCLUDED.updated_by, updated_at=NOW()", [JSON.stringify(send_time), req.account!.id]);
  }
  if (retention_days && Number.isInteger(Number(retention_days)) && Number(retention_days) >= 7 && Number(retention_days) <= 3650) {
    await pool.query("INSERT INTO settings(key, value, updated_by) VALUES('logs_retention_days', $1::jsonb, $2) ON CONFLICT(key) DO UPDATE SET value=EXCLUDED.value, updated_by=EXCLUDED.updated_by, updated_at=NOW()", [JSON.stringify(Number(retention_days)), req.account!.id]);
  }
  if (auto_approve_matching_vahan !== undefined) {
    await pool.query("INSERT INTO settings(key, value, updated_by) VALUES('auto_approve_matching_vahan', $1::jsonb, $2) ON CONFLICT(key) DO UPDATE SET value=EXCLUDED.value, updated_by=EXCLUDED.updated_by, updated_at=NOW()", [JSON.stringify(Boolean(auto_approve_matching_vahan)), req.account!.id]);
  }
  await logActivity(req, req.account!.id, 'alert_settings_updated', 'Updated alert engine thresholds and settings');
  res.json(await alertSettingsResponse());
}));

app.post('/api/alerts/preview', requireAccount, requireRole('admin'), asyncRoute(async (_req, res) => {
  const pending = await collectPendingAlerts();
  res.json({
    total_individual: pending.individualAlerts.length,
    total_fleet_grouped: pending.fleetTaxAlerts.length,
    individual_alerts: pending.individualAlerts,
    fleet_tax_alerts: pending.fleetTaxAlerts,
    thresholds: pending.thresholds,
    channels: pending.channels,
  });
}));

app.post('/api/alerts/dispatch', requireAccount, requireRole('admin'), asyncRoute(async (req, res) => {
  // Same lock as the daily scheduler, so a manual run and the scheduled run never send twice.
  const client = await pool.connect();
  let stats;
  try {
    if (!(await client.query('SELECT pg_try_advisory_lock(7310421) AS ok')).rows[0]?.ok) {
      return res.status(409).json({ error: 'Alerts are already being sent. Try again in a few minutes.' });
    }
    try { stats = await dispatchAlerts(); } finally { await client.query('SELECT pg_advisory_unlock(7310421)'); }
  } finally {
    client.release();
  }
  await logActivity(req, req.account!.id, 'alerts_dispatched', `Dispatched ${stats.sentReminders} alerts (${stats.fleetGroupedAlerts} fleet grouped)`);
  res.json({ ok: true, stats });
}));

app.post('/api/alerts/bulk-send', requireAccount, requireRole('admin', 'staff'), asyncRoute(async (req, res) => {
  const { channel = 'whatsapp', template_name, custom_message, target = 'expiring', vehicle_ids = [] } = req.body || {};
  let vehiclesToMessage: any[] = [];

  if (target === 'selected' && Array.isArray(vehicle_ids) && vehicle_ids.length > 0) {
    const { rows } = await pool.query(
      `SELECT v.id, v.vehicle_number, v.owner_name, COALESCE(NULLIF(v.owner_phone, ''), a.phone) AS owner_phone, v.alternate_phone, v.assigned_staff_id, a.whatsapp_opt_in
       FROM vehicles v LEFT JOIN accounts a ON a.id = v.customer_id
       WHERE v.id = ANY($1::bigint[]) AND ($2 = 'admin' OR v.assigned_staff_id = $3) AND v.deleted_at IS NULL`,
      [vehicle_ids, req.account!.role, req.account!.id]
    );
    vehiclesToMessage = rows;
  } else if (target === 'expiring') {
    const { rows } = await pool.query(
      `SELECT v.id, v.vehicle_number, v.owner_name, COALESCE(NULLIF(v.owner_phone, ''), a.phone) AS owner_phone, v.alternate_phone, v.assigned_staff_id, a.whatsapp_opt_in
       FROM vehicles v LEFT JOIN accounts a ON a.id = v.customer_id
       WHERE v.approval_status = 'approved' AND v.deleted_at IS NULL AND ($1 = 'admin' OR v.assigned_staff_id = $2)
         AND ((v.insurance_valid_until BETWEEN CURRENT_DATE AND CURRENT_DATE + 30) OR
              (v.fitness_valid_until BETWEEN CURRENT_DATE AND CURRENT_DATE + 30) OR
              (v.tax_valid_until BETWEEN CURRENT_DATE AND CURRENT_DATE + 30) OR
              (v.pucc_valid_until BETWEEN CURRENT_DATE AND CURRENT_DATE + 30))`,
      [req.account!.role, req.account!.id]
    );
    vehiclesToMessage = rows;
  } else if (target === 'expired') {
    const { rows } = await pool.query(
      `SELECT v.id, v.vehicle_number, v.owner_name, COALESCE(NULLIF(v.owner_phone, ''), a.phone) AS owner_phone, v.alternate_phone, v.assigned_staff_id, a.whatsapp_opt_in
       FROM vehicles v LEFT JOIN accounts a ON a.id = v.customer_id
       WHERE v.approval_status = 'approved' AND v.deleted_at IS NULL AND ($1 = 'admin' OR v.assigned_staff_id = $2)
         AND (v.insurance_valid_until < CURRENT_DATE OR v.fitness_valid_until < CURRENT_DATE OR v.tax_valid_until < CURRENT_DATE)`,
      [req.account!.role, req.account!.id]
    );
    vehiclesToMessage = rows;
  } else if (target === 'all' && req.account!.role === 'admin') {
    const { rows } = await pool.query(
      `SELECT v.id, v.vehicle_number, v.owner_name, COALESCE(NULLIF(v.owner_phone, ''), a.phone) AS owner_phone, v.alternate_phone, v.assigned_staff_id, a.whatsapp_opt_in
       FROM vehicles v LEFT JOIN accounts a ON a.id = v.customer_id
       WHERE v.approval_status = 'approved' AND v.deleted_at IS NULL LIMIT 500`
    );
    vehiclesToMessage = rows;
  }

  let sentCount = 0;
  let failedCount = 0;
  const results: any[] = [];

  for (const v of vehiclesToMessage) {
    const destination = v.owner_phone;
    // Report skipped vehicles instead of dropping them silently.
    if (!destination) { results.push({ vehicle_number: v.vehicle_number, destination: '', status: 'skipped', error: 'No mobile number on the vehicle or customer account.' }); continue; }
    if (channel === 'whatsapp' && v.whatsapp_opt_in === false) { results.push({ vehicle_number: v.vehicle_number, destination, status: 'skipped', error: 'Owner turned off WhatsApp reminders.' }); continue; }
    const msg = (custom_message || 'Vehicle compliance reminder from Lalitha JMR Transport Services.')
      .replaceAll('{{vehicle_number}}', v.vehicle_number)
      .replaceAll('{{owner_name}}', v.owner_name || 'Customer');

    try {
      const res = await sendNotification(channel, destination, msg, template_name || 'veh_notif2109', [v.vehicle_number, 'Renewal Notice']);
      sentCount++;
      await pool.query(
        "INSERT INTO message_logs (channel, destination, message, status, provider_reference, provider_response, sent_at, sent_by) VALUES ($1, $2, $3, 'sent', $4, $5, NOW(), $6)",
        [channel, destination, msg, res.providerReference, res.responseText, req.account!.id]
      );
      await pool.query("UPDATE vehicles SET last_alert_at = NOW() WHERE id = $1", [v.id]);
      results.push({ vehicle_number: v.vehicle_number, destination, status: 'sent' });
    } catch (err: any) {
      failedCount++;
      results.push({ vehicle_number: v.vehicle_number, destination, status: 'failed', error: err.message });
      await pool.query(
        "INSERT INTO message_logs (channel, destination, message, status, provider_response, sent_by) VALUES ($1, $2, $3, 'failed', $4, $5)",
        [channel, destination, msg, String(err?.message || err).slice(0, 1000), req.account!.id]);
    }
  }

  await logActivity(req, req.account!.id, 'bulk_alerts_sent', `Bulk sent ${sentCount} messages via ${channel}`);
  res.json({ total: vehiclesToMessage.length, sent: sentCount, failed: failedCount, results });
}));

// Reports Endpoints (all panels)
app.get('/api/reports/data', requireAccount, requireRole('admin', 'staff'), asyncRoute(async (req, res) => {
  const type = (String(req.query.type || 'expiring')) as ReportType;
  const filter = {
    staffId: req.query.staff_id ? String(req.query.staff_id) : undefined,
    fromDate: req.query.from ? String(req.query.from) : undefined,
    toDate: req.query.to ? String(req.query.to) : undefined,
    status: req.query.status ? String(req.query.status) : undefined,
    search: req.query.search ? String(req.query.search) : undefined,
  };
  if (!['compliance', 'expiring', 'expired', 'all', 'staff'].includes(type)) return res.status(400).json({ error: 'Unknown report type.' });
  const data = await fetchReportData(type, filter, req.account!.role as 'staff' | 'admin', req.account!.id);
  res.json(data);
}));

app.get('/api/reports/download', requireAccount, requireRole('admin', 'staff'), asyncRoute(async (req, res) => {
  const type = (String(req.query.type || 'expiring')) as ReportType;
  const format = String(req.query.format || 'pdf').toLowerCase();
  const filter = {
    staffId: req.query.staff_id ? String(req.query.staff_id) : undefined,
    fromDate: req.query.from ? String(req.query.from) : undefined,
    toDate: req.query.to ? String(req.query.to) : undefined,
    status: req.query.status ? String(req.query.status) : undefined,
    search: req.query.search ? String(req.query.search) : undefined,
  };
  if (!['compliance', 'expiring', 'expired', 'all', 'staff'].includes(type)) return res.status(400).json({ error: 'Unknown report type.' });

  const data = await fetchReportData(type, filter, req.account!.role as 'staff' | 'admin', req.account!.id);
  const fileDate = new Date().toISOString().slice(0, 10);

  if (format === 'xlsx' && type === 'compliance') {
    const xlsx = await generateComplianceXlsx(data);
    res.setHeader('Content-Type', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
    res.setHeader('Content-Disposition', `attachment; filename="JMR_Compliance_${filter.status || 'all'}_${fileDate}.xlsx"`);
    return res.send(xlsx);
  }

  if (format === 'csv') {
    const csvContent = generateReportCsv(type, data);
    res.setHeader('Content-Type', 'text/csv');
    res.setHeader('Content-Disposition', `attachment; filename="Report_${type}_${fileDate}.csv"`);
    return res.send(csvContent);
  }

  const pdfBuffer = await generateReportPdf(type, data);
  res.setHeader('Content-Type', 'application/pdf');
  res.setHeader('Content-Disposition', `attachment; filename="Report_${type}_${fileDate}.pdf"`);
  res.send(pdfBuffer);
}));

// PeriOne Multi-API Settings & Lookup Endpoints
app.get('/api/settings/integrations/perione/apis', requireAccount, requireRole('admin'), asyncRoute(async (_req, res) => {
  const { rows } = await pool.query('SELECT * FROM perione_api_configs ORDER BY display_name ASC');
  res.json({ items: rows });
}));

app.patch('/api/settings/integrations/perione/apis/:apiKey', requireAccount, requireRole('admin'), asyncRoute(async (req, res) => {
  const apiKey = req.params.apiKey;
  const b = req.body || {};
  // Validate before saving: paths stay relative to the PeriOne host, maps hold text paths only.
  const isMap = (x: unknown) => x === undefined || (typeof x === 'object' && x !== null && !Array.isArray(x));
  if (b.endpoint_path !== undefined && (typeof b.endpoint_path !== 'string' || /^[a-z][a-z0-9+.-]*:|^\/\//i.test(b.endpoint_path.trim()) || b.endpoint_path.length > 200))
    return res.status(400).json({ error: 'Enter a path relative to the PeriOne base URL, for example vahan/echallan.' });
  if (b.http_method !== undefined && !['GET', 'POST'].includes(b.http_method)) return res.status(400).json({ error: 'Method must be GET or POST.' });
  if (b.param_location !== undefined && !['query', 'body'].includes(b.param_location)) return res.status(400).json({ error: 'Parameter location must be query or body.' });
  if (!isMap(b.field_map) || !isMap(b.request_params)) return res.status(400).json({ error: 'Field map and extra parameters must be JSON objects.' });
  if (b.field_map && Object.values(b.field_map).some(v => typeof v !== 'string')) return res.status(400).json({ error: 'Each field map value must be a JSON path in quotes.' });
  if (b.daily_limit !== undefined && !(Number.isInteger(b.daily_limit) && b.daily_limit >= 0 && b.daily_limit <= 1000000)) return res.status(400).json({ error: 'Daily limit must be a whole number (0 means no limit).' });
  if (b.timeout_ms !== undefined && !(Number.isInteger(b.timeout_ms) && b.timeout_ms >= 1000 && b.timeout_ms <= 60000)) return res.status(400).json({ error: 'Timeout must be between 1000 and 60000 ms.' });
  if (b.cost_per_call !== undefined && !(typeof b.cost_per_call === 'number' && b.cost_per_call >= 0)) return res.status(400).json({ error: 'Cost per call must be zero or more.' });
  const { rows } = await pool.query(
    `UPDATE perione_api_configs SET
       enabled = COALESCE($1, enabled),
       endpoint_path = COALESCE($2, endpoint_path),
       http_method = COALESCE($3, http_method),
       param_name = COALESCE($4, param_name),
       param_location = COALESCE($5, param_location),
       request_params = COALESCE($6::jsonb, request_params),
       response_root = COALESCE($7, response_root),
       field_map = COALESCE($8::jsonb, field_map),
       daily_limit = COALESCE($9, daily_limit),
       cost_per_call = COALESCE($10, cost_per_call),
       timeout_ms = COALESCE($11, timeout_ms),
       updated_at = NOW()
     WHERE api_key = $12
     RETURNING *`,
    [
      b.enabled,
      b.endpoint_path,
      b.http_method,
      b.param_name,
      b.param_location,
      b.request_params ? JSON.stringify(b.request_params) : null,
      b.response_root,
      b.field_map ? JSON.stringify(b.field_map) : null,
      b.daily_limit,
      b.cost_per_call,
      b.timeout_ms,
      apiKey
    ]
  );
  if (!rows[0]) return res.status(404).json({ error: 'PeriOne API config not found.' });
  await logActivity(req, req.account!.id, 'perione_api_updated', `Updated configuration for PeriOne API [${apiKey}]`);
  res.json({ item: rows[0] });
}));

app.post('/api/settings/integrations/perione/test', requireAccount, requireRole('admin'), asyncRoute(async (req, res) => {
  const apiKey = String(req.body?.api_key || 'vehicledetailsbynumber');
  const sampleValue = String(req.body?.sample_value || '').trim();
  if (!sampleValue) return res.status(400).json({ error: 'Enter a sample input value to test.' });
  try {
    const result = await callPeriOneApi(apiKey, sampleValue);
    res.json(result);
  } catch (err: any) {
    res.status(424).json({ error: err.message || 'PeriOne test call failed.' });
  }
}));

/** The PeriOne lookups shown in Settings > Integrations > PeriOne, in display order. */
const PERIONE_SERVICES = ['vehicledetailsbynumber', 'vehicledetailsbychasisnumber', 'vahan_dl', 'echallan', 'fastagByVehicle', 'fastagByVehicleOrTag', 'getgst', 'tollDetails'];
const PERIONE_BASE_URLS: Record<string, string> = { production: 'https://api.perione.in', staging: 'https://staging.perione.in' };

async function perioneCredentials() {
  const row = (await pool.query("SELECT headers_ciphertext, vahan_environment FROM integration_configs WHERE service_key='vehicle_by_number'")).rows[0] || {};
  let headers: Record<string, string> = {};
  try { headers = row.headers_ciphertext ? JSON.parse(decryptIntegrationSecret(row.headers_ciphertext)) : {}; } catch {}
  return { headers, environment: row.vahan_environment === 'staging' ? 'staging' : 'production' };
}

/** One view of PeriOne: account details plus each lookup's switch, path, input field and today's usage. */
app.get('/api/settings/perione', requireAccount, requireRole('admin'), asyncRoute(async (_req, res) => {
  await ensurePerioneConfigs();
  const { headers, environment } = await perioneCredentials();
  const { rows } = await pool.query('SELECT api_key, enabled, endpoint_path, param_name, daily_limit, calls_today, last_counter_reset, last_call_at FROM perione_api_configs WHERE api_key = ANY($1)', [PERIONE_SERVICES]);
  const today = new Date().toISOString().slice(0, 10);
  res.json({
    environment,
    client_id_saved: Boolean(headers.client_id || headers['X-Client-Id']),
    client_secret_saved: Boolean(headers.client_secret || headers['X-Client-Secret']),
    email_saved: Boolean(headers.email || headers['X-Client-Email']),
    services: PERIONE_SERVICES.map(key => rows.find(r => r.api_key === key)).filter(Boolean).map(r => ({
      key: r.api_key, enabled: r.enabled === true, path: r.endpoint_path, field: r.param_name, daily_limit: r.daily_limit,
      calls_today: String(r.last_counter_reset).slice(0, 10) === today ? r.calls_today : 0, last_call_at: r.last_call_at,
    })),
  });
}));

app.patch('/api/settings/perione', requireAccount, requireRole('admin'), asyncRoute(async (req: AuthRequest, res) => {
  await ensurePerioneConfigs();
  const body = req.body || {};
  const environment = body.environment === 'staging' ? 'staging' : 'production';
  const { headers: saved } = await perioneCredentials();
  const headers: Record<string, string> = {};
  if (saved.client_id || saved['X-Client-Id']) headers.client_id = saved.client_id || saved['X-Client-Id'];
  if (saved.client_secret || saved['X-Client-Secret']) headers.client_secret = saved.client_secret || saved['X-Client-Secret'];
  if (saved.email || saved['X-Client-Email']) headers.email = saved.email || saved['X-Client-Email'];
  if (body.clear_credentials === true) { delete headers.client_id; delete headers.client_secret; delete headers.email; }
  for (const [field, key] of [['client_id', 'client_id'], ['client_secret', 'client_secret'], ['email', 'email']] as const) {
    const value = String(body[field] ?? '').trim();
    if (value) headers[key] = value.slice(0, 300);
  }
  if (body.remove_email === true) delete headers.email;

  const services: Record<string, any> = body.services && typeof body.services === 'object' ? body.services : {};
  const current = (await pool.query('SELECT api_key, enabled, endpoint_path, param_name, daily_limit FROM perione_api_configs WHERE api_key = ANY($1)', [PERIONE_SERVICES])).rows;
  const next = current.map(row => {
    const s = services[row.api_key] || {};
    return {
      key: row.api_key,
      enabled: typeof s.enabled === 'boolean' ? s.enabled : row.enabled === true,
      path: typeof s.path === 'string' ? s.path.trim().replace(/^\/+/, '') : row.endpoint_path,
      field: typeof s.field === 'string' ? s.field.trim() : row.param_name,
      daily_limit: s.daily_limit === undefined ? row.daily_limit : Number(s.daily_limit),
    };
  });
  for (const n of next) {
    if (!n.path || /^[a-z][a-z0-9+.-]*:|^\/\/|(^|\/)\.\.(\/|$)/i.test(n.path) || n.path.length > 200) return res.status(400).json({ error: `Enter a path like vahan/vehicleno for "${n.key}".` });
    if (!/^[A-Za-z0-9_.-]{1,80}$/.test(n.field)) return res.status(400).json({ error: `Enter the input field name for "${n.key}" (letters, numbers, _ . -).` });
    if (!Number.isInteger(n.daily_limit) || n.daily_limit < 0 || n.daily_limit > 1000000) return res.status(400).json({ error: 'Daily limit must be a whole number (0 means no limit).' });
  }
  if (next.some(n => n.enabled) && (!headers.client_id || !headers.client_secret)) return res.status(400).json({ error: 'Enter the PeriOne Client ID and Client secret before turning on a lookup.' });

  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    for (const n of next) {
      await client.query('UPDATE perione_api_configs SET enabled=$1, endpoint_path=$2, param_name=$3, daily_limit=$4, http_method=\'POST\', param_location=\'body\', updated_at=NOW() WHERE api_key=$5',
        [n.enabled, n.path, n.field, n.daily_limit, n.key]);
    }
    // The vehicle autofill and fines lookup read this older row; keep it in step with the lookups above.
    const rc = next.find(n => n.key === 'vehicledetailsbynumber'), challan = next.find(n => n.key === 'echallan');
    if (!rc || !challan) throw new Error('PeriOne lookup settings are missing from the database.');
    await client.query(`UPDATE integration_configs SET enabled=$1, base_url=$2, endpoint_path=$3, http_method='POST', param_name=$4, param_location='body',
        challan_enabled=$5, challan_endpoint_path=$6, challan_http_method='POST', challan_param_name=$7, challan_param_location='body',
        headers_ciphertext=$8, vahan_environment=$9, vahan_service='vahan', updated_by=$10, updated_at=NOW()
      WHERE service_key='vehicle_by_number'`,
      [rc.enabled, PERIONE_BASE_URLS[environment], rc.path, rc.field, challan.enabled, challan.path, challan.field,
        Object.keys(headers).length ? encryptIntegrationSecret(JSON.stringify(headers)) : '', environment, req.account!.id]);
    await client.query('COMMIT');
  } catch (error) { await client.query('ROLLBACK'); throw error; } finally { client.release(); }
  await logActivity(req, req.account!.id, 'perione_settings_updated', 'Updated PeriOne settings');
  res.json({ ok: true });
}));

/** Runs one lookup with a sample value, even before it is switched on, and returns what JMR would fill in. */
app.post('/api/settings/perione/test', requireAccount, requireRole('admin'), asyncRoute(async (req, res) => {
  const key = String(req.body?.service || '');
  const value = String(req.body?.value || '').trim();
  if (!PERIONE_SERVICES.includes(key)) return res.status(400).json({ error: 'Choose a PeriOne lookup to test.' });
  if (!value) return res.status(400).json({ error: 'Enter a sample value to test with.' });
  const extra: Record<string, unknown> = {};
  if (key === 'vahan_dl' && String(req.body?.dob || '').trim()) {
    // PeriOne wants the date of birth as YYYY-MM-DD; accept 26-02-1993, 26/02/1993 or 1993-02-26.
    const dob = normalizeDateStr(String(req.body.dob).trim());
    if (!dob) return res.status(400).json({ error: 'Enter the date of birth as day-month-year, for example 26-02-1993.' });
    extra.dob = dob;
  }
  try {
    const result = await callPeriOneApi(key, value.toUpperCase(), extra, { allowDisabled: true });
    res.json({ ok: true, fields: result.mapped, raw: result.raw });
  } catch (err: any) {
    res.status(424).json({ error: err?.message || 'PeriOne test failed.' });
  }
}));

app.post('/api/integrations/perione/lookup', asyncRoute(async (req, res) => {
  const vehicleNumber = String(req.body?.vehicle_number || '').trim().toUpperCase();
  const chassisNumber = String(req.body?.chassis_number || '').trim().toUpperCase();
  if (!vehicleNumber && !chassisNumber) {
    return res.status(400).json({ error: 'Provide a vehicle registration number or chassis number.' });
  }
  const apiKey = chassisNumber ? 'vehicledetailsbychasisnumber' : 'vehicledetailsbynumber';
  const paramVal = chassisNumber || vehicleNumber;
  try {
    const result = await callPeriOneApi(apiKey, paramVal);
    res.json({ vehicle: result.mapped, raw: result.raw, source: 'perione' });
  } catch (err: any) {
    res.status(424).json({ error: err.message || 'PeriOne vehicle lookup failed.' });
  }
}));

app.post('/api/integrations/perione/dl', requireAccount, asyncRoute(async (req, res) => {
  const dlNo = String(req.body?.dl_number || '').trim().toUpperCase();
  if (!dlNo) return res.status(400).json({ error: 'Enter a driving licence number.' });
  // PeriOne needs the holder's date of birth with the licence number, as YYYY-MM-DD.
  const dob = normalizeDateStr(String(req.body?.dob || '').trim());
  if (!dob) return res.status(400).json({ error: 'Enter the licence holder\'s date of birth, for example 26-02-1993.' });
  try {
    const result = await callPeriOneApi('vahan_dl', dlNo, { dob });
    const m = result.mapped;
    if (!m.driving_license) return res.status(404).json({ error: `Vahan returned no licence details for ${dlNo}. Check the number and date of birth.` });
    // Remember the verified licence; adding a vehicle as a customer requires one (see POST /api/customer/vehicles).
    await pool.query('INSERT INTO licence_checks(account_id, driving_license, lmv_mcmg_valid_until, transport_valid_until, details) VALUES($1,$2,$3,$4,$5::jsonb)',
      [req.account!.id, m.driving_license, m.lmv_mcmg_valid_until || null, m.transport_valid_until || null,
        JSON.stringify({ status: m.licence_status || '', type: m.licence_type || '', classes: m.licence_classes || '', issued: m.licence_issue_date || null })]);
    res.json({ licence: m, source: 'perione' });
  } catch (err: any) {
    res.status(424).json({ error: err.message || 'PeriOne DL lookup failed.' });
  }
}));

// ---------------------------------------------------------------- the customer's driving licence (separate from vehicles)
const LICENCE_COLUMNS = `l.account_id, l.driving_license, l.date_of_birth::text AS date_of_birth, l.holder_name, l.licence_status, l.licence_type,
  l.licence_classes, l.issue_date::text AS issue_date, l.lmv_mcmg_valid_until::text AS lmv_mcmg_valid_until,
  l.transport_valid_until::text AS transport_valid_until, l.verified_at, l.dl_paid, (l.photo_data IS NOT NULL) AS has_photo, l.photo_updated_at,
  (l.signature_data IS NOT NULL) AS has_signature, l.signature_updated_at, l.updated_at`;
async function licenceLookupEnabled() {
  return (await pool.query("SELECT enabled FROM perione_api_configs WHERE api_key='vahan_dl'")).rows[0]?.enabled === true && (await getPeriOneBaseConfig()).isConfigured;
}
/** Licence JSON with image links; [base] is /api/customer/licence or /api/customers/:id/licence. */
function licenceJson(row: any, base: string) {
  if (!row) return null;
  const v = (at: any) => (at ? new Date(at).getTime() : 0);
  return { ...row, photo_url: row.has_photo ? `${base}/photo?v=${v(row.photo_updated_at)}` : null, signature_url: row.has_signature ? `${base}/signature?v=${v(row.signature_updated_at)}` : null };
}
/** Customers whose licence this admin / staff member may see: admins all, staff those with a vehicle assigned to them. */
async function canSeeCustomer(req: AuthRequest, customerId: string) {
  if (!/^\d+$/.test(customerId)) return false;
  if (req.account!.role === 'admin') return true;
  return Boolean((await pool.query('SELECT 1 FROM vehicles WHERE customer_id=$1 AND assigned_staff_id=$2 AND deleted_at IS NULL LIMIT 1', [customerId, req.account!.id])).rows[0]);
}
async function sendLicenceImage(res: Response, accountId: string, which: 'photo' | 'signature') {
  const { rows } = await pool.query(`SELECT ${which}_data AS data, ${which}_mime AS mime FROM customer_licences WHERE account_id=$1 AND ${which}_data IS NOT NULL`, [accountId]);
  if (!rows[0]) return res.status(404).json({ error: which === 'photo' ? 'No photo uploaded yet.' : 'No signature uploaded yet.' });
  res.setHeader('Content-Type', rows[0].mime || 'image/jpeg');
  res.setHeader('Cache-Control', 'private, max-age=86400');
  res.send(rows[0].data);
}
/** The JMR Licence Card (JMR's own design with the fixed "not a government document" notice), from the customer's licence. */
async function sendLicenceCard(res: Response, accountId: string, role: Account["role"], inline = false) {
  const { rows } = await pool.query(
    `SELECT a.full_name, a.phone, l.* FROM accounts a JOIN customer_licences l ON l.account_id=a.id WHERE a.id=$1 AND l.driving_license<>''`, [accountId]);
  if (!rows[0]) return res.status(404).json({ error: "Add your driving licence first (Profile > My driving licence)." });
  const l = rows[0];
  const { branding } = await loadBranding();
  const site = branding.site_url || fallbackSiteUrl();
  const dlData: DlTemplateData = {
    driving_license: l.driving_license,
    owner_name: l.holder_name || l.full_name,
    dob: l.date_of_birth,
    owner_phone: l.phone,
    lmv_mcmg_valid_until: l.lmv_mcmg_valid_until,
    transport_valid_until: l.transport_valid_until,
    photo_base64: l.photo_data ? `data:image/jpeg;base64,${l.photo_data.toString("base64")}` : undefined,
    signature_base64: l.signature_data ? `data:image/png;base64,${l.signature_data.toString("base64")}` : undefined,
  };
  const html = await buildDlFullHtml(dlData, site);
  res.setHeader("Content-Type", "text/html; charset=utf-8");
  res.send(html);
}
app.get('/api/customer/licence', requireAccount, requireRole('customer'), asyncRoute(async (req, res) => {
  const { rows } = await pool.query(`SELECT ${LICENCE_COLUMNS} FROM customer_licences l WHERE l.account_id=$1`, [req.account!.id]);
  const account = (await pool.query('SELECT full_name, date_of_birth::text AS date_of_birth FROM accounts WHERE id=$1', [req.account!.id])).rows[0];
  const { dl_download_fee } = await getDocumentDownloadFees();
  res.json({ licence: licenceJson(rows[0], '/api/customer/licence'), lookup_enabled: await licenceLookupEnabled(), account_name: account?.full_name || '', account_dob: account?.date_of_birth || null, dl_fee: dl_download_fee });
}));
/**
 * Save the customer's licence: {driving_license, date_of_birth, holder_name?}. When the Vahan licence lookup is on, the number must
 * have been fetched by this customer in the last day and validity comes from that check; otherwise validity dates are typed in.
 */
app.post('/api/customer/licence', requireAccount, requireRole('customer'), asyncRoute(async (req, res) => {
  const number = normalizeId(req.body?.driving_license);
  if (number.length < 8 || number.length > 20) return res.status(400).json({ error: 'Enter your driving licence number, for example AP0920110012345.' });
  const dob = validDateOfBirth(req.body?.date_of_birth);
  if (!dob) return res.status(400).json({ error: 'Choose your date of birth as printed on the licence.' });
  const holder = String(req.body?.holder_name || '').trim().slice(0, 180);
  let lmv: string | null, trans: string | null, status = '', type = '', classes = '', issued: string | null = null, verified = false;
  if (await licenceLookupEnabled()) {
    const check = (await pool.query(
      `SELECT lmv_mcmg_valid_until::text AS lmv, transport_valid_until::text AS trans, details FROM licence_checks
       WHERE account_id=$1 AND regexp_replace(upper(driving_license),'[^A-Z0-9]','','g')=$2 AND checked_at > NOW() - INTERVAL '1 day'
       ORDER BY checked_at DESC LIMIT 1`, [req.account!.id, number])).rows[0];
    const existing = (await pool.query(
      'SELECT lmv_mcmg_valid_until::text AS lmv, transport_valid_until::text AS trans, holder_name, licence_status, licence_type, licence_classes, issue_date::text AS issue_date, verified_at FROM customer_licences WHERE account_id=$1 AND driving_license=$2',
      [req.account!.id, number])).rows[0];

    if (!check && !existing) return res.status(400).json({ error: 'Tap "Verify on Vahan" first, then save.' });
    if (check) {
      ({ lmv, trans } = check);
      status = String(check.details?.status || ''); type = String(check.details?.type || ''); classes = String(check.details?.classes || '');
      issued = parseIsoDate(check.details?.issued);
      verified = true;
    } else {
      lmv = existing.lmv;
      trans = existing.trans;
      status = existing.licence_status || '';
      type = existing.licence_type || '';
      classes = existing.licence_classes || '';
      issued = existing.issue_date;
      verified = Boolean(existing.verified_at);
    }
  } else {
    lmv = parseIsoDate(req.body?.lmv_mcmg_valid_until);
    trans = parseIsoDate(req.body?.transport_valid_until);
  }
  const { rows } = await pool.query(
    `INSERT INTO customer_licences(account_id, driving_license, date_of_birth, holder_name, licence_status, licence_type, licence_classes, issue_date,
       lmv_mcmg_valid_until, transport_valid_until, verified_at)
     VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,CASE WHEN $11 THEN NOW() END)
     ON CONFLICT(account_id) DO UPDATE SET driving_license=EXCLUDED.driving_license, date_of_birth=EXCLUDED.date_of_birth, holder_name=EXCLUDED.holder_name,
       licence_status=EXCLUDED.licence_status, licence_type=EXCLUDED.licence_type, licence_classes=EXCLUDED.licence_classes, issue_date=EXCLUDED.issue_date,
       lmv_mcmg_valid_until=EXCLUDED.lmv_mcmg_valid_until, transport_valid_until=EXCLUDED.transport_valid_until,
       verified_at=COALESCE(EXCLUDED.verified_at, customer_licences.verified_at), updated_at=NOW()
     RETURNING account_id`,
    [req.account!.id, number, dob, holder, status, type, classes, issued, lmv, trans, verified]);
  // The date of birth also lets the customer reset a forgotten password.
  await pool.query('UPDATE accounts SET date_of_birth=COALESCE(date_of_birth,$2), updated_at=NOW() WHERE id=$1', [req.account!.id, dob]);
  // Keep expiry reminders and admin views (which read the vehicle record) in step with the licence.
  await pool.query('UPDATE vehicles SET driving_license=$2, lmv_mcmg_valid_until=$3, transport_valid_until=$4, updated_at=NOW() WHERE customer_id=$1 AND deleted_at IS NULL', [req.account!.id, number, lmv, trans]);
  await logActivity(req, req.account!.id, 'licence_saved', `Saved driving licence ${number}${verified ? ' (verified on Vahan)' : ''}`);
  const saved = (await pool.query(`SELECT ${LICENCE_COLUMNS} FROM customer_licences l WHERE l.account_id=$1`, [rows[0].account_id])).rows[0];
  res.json({ licence: licenceJson(saved, '/api/customer/licence') });
}));
for (const which of ['photo', 'signature'] as const) {
  /** Upload a passport-size photo or a signature (JPG; the app shrinks it first). It is printed on the JMR Licence Card. */
  app.post(`/api/customer/licence/${which}`, requireAccount, requireRole('customer'), asyncRoute(async (req, res) => {
    const image = checkImage(req.body?.image, which === 'photo' ? 'licence_photo' : 'licence_signature');
    if (!image.ok) return res.status(400).json({ error: image.error });
    await pool.query(
      `INSERT INTO customer_licences(account_id, ${which}_data, ${which}_mime, ${which}_updated_at) VALUES($1,$2,$3,NOW())
       ON CONFLICT(account_id) DO UPDATE SET ${which}_data=EXCLUDED.${which}_data, ${which}_mime=EXCLUDED.${which}_mime, ${which}_updated_at=NOW(), updated_at=NOW()`,
      [req.account!.id, image.data, image.mime]);
    await logActivity(req, req.account!.id, `licence_${which}_uploaded`, which === 'photo' ? 'Uploaded passport-size photo' : 'Uploaded signature');
    res.json({ ok: true, url: `/api/customer/licence/${which}?v=${Date.now()}`, size_bytes: image.data.length });
  }));
  app.get(`/api/customer/licence/${which}`, requireAccount, requireRole('customer'), asyncRoute(async (req, res) => sendLicenceImage(res, String(req.account!.id), which)));
  app.get(`/api/customers/:id/licence/${which}`, requireAccount, requireRole('admin', 'staff'), asyncRoute(async (req, res) => {
    if (!(await canSeeCustomer(req, String(req.params.id)))) return res.status(404).json({ error: 'Customer not found.' });
    await sendLicenceImage(res, String(req.params.id), which);
  }));
}
app.get('/api/customer/licence/card.pdf', requireAccount, requireRole('customer'), asyncRoute(async (req, res) => sendLicenceCard(res, String(req.account!.id), 'customer')));
app.get('/api/customers/:id/licence', requireAccount, requireRole('admin', 'staff'), asyncRoute(async (req, res) => {
  if (!(await canSeeCustomer(req, String(req.params.id)))) return res.status(404).json({ error: 'Customer not found.' });
  const { rows } = await pool.query(`SELECT ${LICENCE_COLUMNS} FROM customer_licences l WHERE l.account_id=$1`, [req.params.id]);
  res.json({ licence: licenceJson(rows[0], `/api/customers/${req.params.id}/licence`) });
}));
app.get('/api/customers/:id/licence/card.pdf', requireAccount, requireRole('admin', 'staff'), asyncRoute(async (req, res) => {
  if (!(await canSeeCustomer(req, String(req.params.id)))) return res.status(404).json({ error: 'Customer not found.' });
  await sendLicenceCard(res, String(req.params.id), req.account!.role, true);
}));

// ---------------------------------------------------------------- vehicle photos: C-book (RC book)
const UPLOAD_COLUMNS = `u.id, u.vehicle_id, u.kind, u.mime, u.size_bytes, u.status, u.review_note, u.reviewed_at, u.created_at, rv.full_name AS reviewed_by_name, v.vehicle_number, c.full_name AS customer_name, c.phone AS customer_phone`;
const uploadJson = (row: any) => ({ ...row, label: UPLOAD_LABELS[row.kind as UploadKind] || row.kind, image_url: `/api/vehicle-uploads/${row.id}/image?v=${new Date(row.created_at).getTime()}` });
async function listUploads(vehicleId: string) {
  const { rows } = await pool.query(
    `SELECT ${UPLOAD_COLUMNS}
     FROM vehicle_uploads u
     JOIN vehicles v ON v.id=u.vehicle_id
     LEFT JOIN accounts c ON c.id=v.customer_id
     LEFT JOIN accounts rv ON rv.id=u.reviewed_by
     WHERE u.vehicle_id=$1 AND u.kind='rc_book'
     ORDER BY u.created_at DESC`,
    [vehicleId]
  );
  return rows.map(uploadJson);
}
app.get('/api/customer/vehicles/:id/uploads', requireAccount, requireRole('customer'), asyncRoute(async (req, res) => {
  const owned = (await pool.query('SELECT id FROM vehicles WHERE id=$1 AND customer_id=$2 AND deleted_at IS NULL', [req.params.id, req.account!.id])).rows[0];
  if (!owned) return res.status(404).json({ error: 'Vehicle not found in your account.' });
  res.json({ items: await listUploads(String(req.params.id)), required: RENEWAL_UPLOADS });
}));
/** C-book status for every vehicle of the signed-in customer (Home card and the C-book screen). */
app.get('/api/customer/cbooks', requireAccount, requireRole('customer'), asyncRoute(async (req, res) => {
  const { rows } = await pool.query(
    `SELECT v.id AS vehicle_id, v.vehicle_number, v.maker_model, u.id, u.kind, u.status, u.review_note, u.reviewed_at, u.created_at
     FROM vehicles v LEFT JOIN vehicle_uploads u ON u.vehicle_id=v.id AND u.kind='rc_book'
     WHERE v.customer_id=$1 AND v.deleted_at IS NULL ORDER BY v.created_at`, [req.account!.id]);
  res.json({ items: rows.map(r => ({ vehicle_id: r.vehicle_id, vehicle_number: r.vehicle_number, maker_model: r.maker_model,
    upload: r.id ? { id: r.id, status: r.status, review_note: r.review_note, reviewed_at: r.reviewed_at, created_at: r.created_at,
      image_url: `/api/vehicle-uploads/${r.id}/image?v=${new Date(r.created_at).getTime()}` } : null })) });
}));
/** Upload or replace the C-book (kind rc_book): {kind, image: base64 JPG}. */
app.post('/api/customer/vehicles/:id/uploads', requireAccount, requireRole('customer'), asyncRoute(async (req, res) => {
  const kind = String(req.body?.kind || '') as UploadKind;
  if (kind !== 'rc_book') return res.status(400).json({ error: 'Only C-book (RC book) photo upload is supported.' });
  const vehicle = (await pool.query('SELECT id, vehicle_number FROM vehicles WHERE id=$1 AND customer_id=$2 AND deleted_at IS NULL', [req.params.id, req.account!.id])).rows[0];
  if (!vehicle) return res.status(404).json({ error: 'Vehicle not found in your account.' });
  const image = checkImage(req.body?.image, kind);
  if (!image.ok) return res.status(400).json({ error: image.error });
  await pool.query(
    `INSERT INTO vehicle_uploads(vehicle_id, kind, file_data, mime, size_bytes, uploaded_by) VALUES($1,$2,$3,$4,$5,$6)
     ON CONFLICT(vehicle_id, kind) DO UPDATE SET file_data=EXCLUDED.file_data, mime=EXCLUDED.mime, size_bytes=EXCLUDED.size_bytes, uploaded_by=EXCLUDED.uploaded_by,
       status='pending', review_note='', reviewed_by=NULL, reviewed_at=NULL, created_at=NOW()`,
    [vehicle.id, kind, image.data, image.mime, image.data.length, req.account!.id]);
  await logActivity(req, req.account!.id, 'vehicle_upload', `Uploaded ${UPLOAD_LABELS[kind]} for ${vehicle.vehicle_number}`);
  res.status(201).json({ items: await listUploads(String(vehicle.id)) });
}));
app.get('/api/vehicles/:id/uploads', requireAccount, requireRole('admin', 'staff'), asyncRoute(async (req, res) => {
  if (!(await canManageVehicle(req, req.params.id))) return res.status(404).json({ error: 'Vehicle not found.' });
  res.json({ items: await listUploads(String(req.params.id)) });
}));
/** Uploads waiting for review (admin: all, staff: their vehicles), newest first. ?status=pending|verified|rejected|all */
app.get('/api/vehicle-uploads', requireAccount, requireRole('admin', 'staff'), asyncRoute(async (req, res) => {
  const status = String(req.query.status || 'pending');
  const values: unknown[] = [req.account!.role, req.account!.id];
  let where = `v.deleted_at IS NULL AND u.kind='rc_book' AND ($1='admin' OR v.assigned_staff_id=$2)`;
  if (['pending', 'verified', 'rejected'].includes(status)) { values.push(status); where += ` AND u.status=$${values.length}`; }
  const { rows } = await pool.query(
    `SELECT ${UPLOAD_COLUMNS}, v.customer_id
     FROM vehicle_uploads u JOIN vehicles v ON v.id=u.vehicle_id LEFT JOIN accounts c ON c.id=v.customer_id LEFT JOIN accounts rv ON rv.id=u.reviewed_by
     WHERE ${where} ORDER BY u.created_at DESC LIMIT 300`, values);
  res.json({ items: rows.map(uploadJson) });
}));
app.get('/api/vehicle-uploads/:id/image', requireAccount, asyncRoute(async (req, res) => {
  if (!/^\d+$/.test(String(req.params.id))) return res.status(404).json({ error: 'Photo not found.' });
  const { rows } = await pool.query(
    `SELECT u.file_data, u.mime FROM vehicle_uploads u JOIN vehicles v ON v.id=u.vehicle_id
     WHERE u.id=$1 AND ($2='admin' OR ($2='staff' AND v.assigned_staff_id=$3) OR ($2='customer' AND v.customer_id=$3))`,
    [req.params.id, req.account!.role, req.account!.id]);
  if (!rows[0]) return res.status(404).json({ error: 'Photo not found.' });
  res.setHeader('Content-Type', rows[0].mime);
  res.setHeader('Cache-Control', 'private, max-age=3600');
  res.send(rows[0].file_data);
}));
/** Admin / staff verify or reject an upload: {status: 'verified'|'rejected', note}. A rejection tells the customer to upload again. */
app.patch('/api/vehicle-uploads/:id', requireAccount, requireRole('admin', 'staff'), asyncRoute(async (req, res) => {
  const status = String(req.body?.status || ''), note = String(req.body?.note || '').trim().slice(0, 500);
  if (!['verified', 'rejected'].includes(status)) return res.status(400).json({ error: 'Choose Verify or Reject.' });
  if (status === 'rejected' && !note) return res.status(400).json({ error: 'Tell the customer why (for example: photo is blurred).' });
  if (!/^\d+$/.test(String(req.params.id))) return res.status(404).json({ error: 'Upload not found.' });
  const { rows } = await pool.query(
    `UPDATE vehicle_uploads u SET status=$1, review_note=$2, reviewed_by=$3, reviewed_at=NOW() FROM vehicles v
     WHERE u.id=$4 AND v.id=u.vehicle_id AND v.deleted_at IS NULL AND ($5='admin' OR v.assigned_staff_id=$3)
     RETURNING u.id, u.kind, v.id AS vehicle_id, v.vehicle_number, v.customer_id`,
    [status, note, req.account!.id, req.params.id, req.account!.role]);
  if (!rows[0]) return res.status(404).json({ error: 'Upload not found or not assigned to you.' });
  const r = rows[0], label = UPLOAD_LABELS[r.kind as UploadKind];
  await logActivity(req, req.account!.id, `vehicle_upload_${status}`, `${label} for ${r.vehicle_number} ${status}${note ? `: ${note}` : ''}`);
  if (r.customer_id) void notifyCustomer(r.customer_id, status === 'verified' ? `${label} verified` : `${label} needs a new photo`,
    status === 'verified' ? `Your ${label.toLowerCase()} for ${r.vehicle_number} is verified.` : `Please upload your ${label.toLowerCase()} for ${r.vehicle_number} again. ${note}`,
    { type: 'update', vehicle_id: String(r.vehicle_id) });
  res.json({ items: await listUploads(String(r.vehicle_id)) });
}));

// Notification channels test triggers
/** Test SMS: the saved SMS expiry message filled with sample values, so it can be checked against the DLT template. */
app.post('/api/settings/notifications/sms/test', requireAccount, requireRole('admin'), asyncRoute(async (req: AuthRequest, res) => {
  const destination = String(req.body?.destination || '').trim();
  if (String(destination).replace(/\D/g, '').length < 10) return res.status(400).json({ error: 'Enter the 10-digit mobile number to send the test SMS to.' });
  const body = (await pool.query("SELECT body FROM message_templates WHERE channel='sms' AND template_key LIKE '%expiry%' ORDER BY id LIMIT 1")).rows[0]?.body
    || 'Hello {{owner_name}}, {{document}} for vehicle {{vehicle_number}} expires on {{expires_on}}. Please contact JMR Transport Services to renew.';
  const text = String(body).replaceAll('{{owner_name}}', 'Customer').replaceAll('{{vehicle_number}}', 'TS09AB1234')
    .replaceAll('{{document}}', 'Insurance').replaceAll('{{expires_on}}', displayDate(istNow().date));
  const result = await deliverAndLog('sms', destination, text, { sentBy: req.account!.id });
  if (!result.sent) return res.status(424).json({ error: result.error });
  res.json({ ok: true, message: `Test SMS sent. BhashSMS replied: ${result.providerReference}` });
}));
app.post('/api/settings/notifications/email/test', requireAccount, requireRole('admin'), asyncRoute(async (req, res) => {
  const destination = String(req.body?.destination || req.account!.email).trim().toLowerCase();
  try {
    const result = await sendNotification('email', destination, 'This is a test email from Lalitha JMR Transport Services.');
    res.json({ ok: true, providerReference: result.providerReference, message: 'Test email delivered successfully.' });
  } catch (err: any) {
    res.status(424).json({ error: err.message || 'Test email failed.' });
  }
}));

app.post('/api/settings/notifications/whatsapp/test', requireAccount, requireRole('admin'), asyncRoute(async (req, res) => {
  const destination = String(req.body?.destination || '').trim();
  if (!destination) return res.status(400).json({ error: 'Enter a destination WhatsApp phone number.' });
  try {
    const { templateMap } = await getAlertSettings();
    const result = await sendNotification('whatsapp', destination, 'Test notification from JMR Transport Services.', templateMap.test || 'veh_notif2109', ['Test Vehicle', 'Active']);
    res.json({ ok: true, providerReference: result.providerReference, message: 'Test WhatsApp notification delivered successfully.' });
  } catch (err: any) {
    res.status(424).json({ error: err.message || 'Test WhatsApp message failed.' });
  }
}));

// WhatsApp through BhashSMS: one settings form (Settings > Messaging > WhatsApp). SMS and email keep their own forms.
async function whatsappChannel() {
  const row = (await pool.query("SELECT enabled, provider, public_config, secrets_ciphertext FROM notification_channels WHERE channel='whatsapp'")).rows[0] || {};
  let secrets: Record<string, string> = {};
  try { secrets = row.secrets_ciphertext ? JSON.parse(decryptIntegrationSecret(row.secrets_ciphertext)) : {}; } catch {}
  return { row, config: (row.public_config || {}) as Record<string, any>, secrets };
}

app.get('/api/settings/bhashsms', requireAccount, requireRole('admin'), asyncRoute(async (_req, res) => {
  const { row, config, secrets } = await whatsappChannel();
  const legacyOtp = (await pool.query("SELECT value FROM settings WHERE key='otp_whatsapp_template'")).rows[0]?.value;
  const value = (key: keyof typeof BHASHSMS_DEFAULTS) => String(config[key] || '').trim() || BHASHSMS_DEFAULTS[key];
  res.json({
    enabled: row.enabled === true && row.provider === 'bhashsms',
    username: String(config.username || ''),
    sender_id: value('sender_id'),
    otp_sender_id: String(config.otp_sender_id || ''),
    template_expired: value('template_expired'),
    template_critical: value('template_critical'),
    template_urgent: value('template_urgent'),
    template_warning: value('template_warning'),
    template_test: value('template_test'),
    template_otp: String(config.template_otp || '').trim() || (typeof legacyOtp === 'string' ? legacyOtp : ''),
    password_saved: Boolean(secrets.password),
  });
}));

app.patch('/api/settings/bhashsms', requireAccount, requireRole('admin'), asyncRoute(async (req: AuthRequest, res) => {
  const body = req.body || {};
  const text = (key: string, max = 120) => String(body[key] ?? '').trim().slice(0, max);
  const { secrets } = await whatsappChannel();
  const password = String(body.password ?? '');
  if (password) secrets.password = password;
  if (body.remove_password === true) delete secrets.password;

  // The API address is fixed (BHASHSMS_ENDPOINT); only account details and template names are configurable.
  const config: Record<string, string> = {
    username: text('username'),
    sender_id: text('sender_id', 40) || BHASHSMS_DEFAULTS.sender_id,
    otp_sender_id: text('otp_sender_id', 40),
  };
  for (const key of BHASHSMS_TEMPLATE_KEYS) {
    const name = text(key, 100);
    if (name && !TEMPLATE_NAME.test(name)) return res.status(400).json({ error: `"${name}" is not a valid template name. Use letters, numbers, dots, dashes and underscores.` });
    config[key] = name;
  }
  const enabled = body.enabled === true;
  if (enabled) {
    if (!config.username || !secrets.password) return res.status(400).json({ error: 'Enter the BhashSMS user name and password before turning WhatsApp on.' });
    const missing = (['template_expired', 'template_critical', 'template_urgent', 'template_warning'] as const).filter(k => !config[k]);
    if (missing.length) return res.status(400).json({ error: 'Enter all four expiry template names before turning WhatsApp on.' });
  }
  const cipher = Object.keys(secrets).length ? encryptIntegrationSecret(JSON.stringify(secrets)) : '';
  await pool.query(
    `INSERT INTO notification_channels(channel, enabled, provider, public_config, secrets_ciphertext, updated_by, updated_at)
     VALUES('whatsapp', $1, 'bhashsms', $2::jsonb, $3, $4, NOW())
     ON CONFLICT(channel) DO UPDATE SET enabled=EXCLUDED.enabled, provider='bhashsms', public_config=EXCLUDED.public_config,
       secrets_ciphertext=EXCLUDED.secrets_ciphertext, updated_by=EXCLUDED.updated_by, updated_at=NOW()`,
    [enabled, JSON.stringify(config), cipher, req.account!.id]);
  // The OTP template used to be a separate setting; keep it in step so older screens show the same value.
  await pool.query("INSERT INTO settings(key, value, updated_by) VALUES('otp_whatsapp_template', $1::jsonb, $2) ON CONFLICT(key) DO UPDATE SET value=EXCLUDED.value, updated_by=EXCLUDED.updated_by, updated_at=NOW()",
    [JSON.stringify(config.template_otp), req.account!.id]);
  await logActivity(req, req.account!.id, 'settings_whatsapp_updated', `Updated WhatsApp (BhashSMS) settings${enabled ? ' and turned it on' : ''}`);
  res.json({ ok: true, enabled, password_saved: Boolean(secrets.password) });
}));

/** Sends the test template ("test notification for vehicle {{1}}. Status: {{2}}") or a sample OTP to one number. */
app.post('/api/settings/bhashsms/test', requireAccount, requireRole('admin'), asyncRoute(async (req: AuthRequest, res) => {
  const phone = String(req.body?.phone || '').trim();
  if (!/^\+?\d[\d\s-]{8,15}$/.test(phone)) return res.status(400).json({ error: 'Enter the 10-digit mobile number to send the test to.' });
  const kind = req.body?.kind === 'otp' ? 'otp' : 'test';
  const { config } = await whatsappChannel();
  const template = kind === 'otp' ? String(config.template_otp || '').trim() : String(config.template_test || '').trim() || BHASHSMS_DEFAULTS.template_test;
  if (!template) return res.status(400).json({ error: 'Save the template name first.' });
  const params = kind === 'otp' ? ['123456'] : ['TS09AB1234', 'WhatsApp alerts are working'];
  const message = kind === 'otp' ? 'Sample verification code 123456' : 'Test notification from JMR Transport Services.';
  const result = await deliverAndLog('whatsapp', phone, message, { template, params, sentBy: req.account!.id, auth: kind === 'otp' });
  if (!result.sent) return res.status(424).json({ error: result.error });
  if (bhashsmsRejected(result.providerReference)) {
    return res.status(424).json({ error: `BhashSMS rejected the WhatsApp message: ${result.providerReference}` });
  }
  res.json({ ok: true, template, reply: result.providerReference });
}));

/** India Standard Time "YYYY-MM-DD", "HH:MM" and weekday for the scheduler, whatever the server's time zone. */
function istNow() {
  const ist = new Date(Date.now() + 5.5 * 3600_000);
  return { date: ist.toISOString().slice(0, 10), time: ist.toISOString().slice(11, 16) };
}
/**
 * Daily jobs, once per IST day from the configured send time (Admin > alert settings, default 09:00):
 * expiry alerts (WhatsApp/SMS/email), log pruning, and Vahan re-verification of about a seventh
 * of approved vehicles (so each one is re-checked roughly weekly). A Postgres advisory lock and the
 * 'scheduler_last_run_date' setting keep it to one run per day across restarts and API instances.
 * If the server was down at send time, the jobs run as soon as it is back the same day.
 */
async function runScheduledJobs() {
  const { sendTime } = await getAlertSettings();
  const now = istNow();
  if (now.time < (/^\d{2}:\d{2}$/.test(sendTime) ? sendTime : '09:00')) return;
  const client = await pool.connect();
  try {
    const lock = await client.query('SELECT pg_try_advisory_lock(7310421) AS ok');
    if (!lock.rows[0]?.ok) return;
    try {
      const last = (await client.query("SELECT value FROM settings WHERE key='scheduler_last_run_date'")).rows[0]?.value;
      if (last === now.date) return;
      // Mark the day first: a crash part-way must not re-send alerts on the next tick.
      await client.query(
        "INSERT INTO settings(key,value) VALUES('scheduler_last_run_date',$1::jsonb) ON CONFLICT(key) DO UPDATE SET value=EXCLUDED.value, updated_at=NOW()",
        [JSON.stringify(now.date)]);
      const stats = await dispatchAlerts().catch(error => { console.error('Scheduled expiry alerts failed:', error); return null; });
      if (stats) console.log(`Scheduled alerts ${now.date}: ${stats.sentReminders} sent, ${stats.failedReminders} failed, ${stats.fleetGroupedAlerts} fleet grouped.`);
      await pruneOldMessageLogs().catch(error => console.error('Log pruning failed:', error));
      const approved = Number((await client.query("SELECT COUNT(*) AS n FROM vehicles WHERE approval_status='approved' AND deleted_at IS NULL")).rows[0]?.n || 0);
      const batch = Math.min(500, Math.max(1, Math.ceil(approved / 7)));
      const verified = await runWeeklyReVerification(batch).catch(error => { console.error('Vahan re-verification failed:', error); return null; });
      if (verified?.checkedCount) console.log(`Vahan re-verification: ${verified.checkedCount} checked, ${verified.updatedCount} updated.`);
    } finally {
      await client.query('SELECT pg_advisory_unlock(7310421)');
    }
  } finally {
    client.release();
  }
}

app.post('/api/contact', asyncRoute(async(req,res)=>{
  if(!allowPublicSubmission(req))return res.status(429).json({error:'Too many submissions. Please try again later.'});
  const name=String(req.body?.name||'').trim(),email=String(req.body?.email||'').trim().toLowerCase(),phone=String(req.body?.phone||'').trim(),subject=String(req.body?.subject||'').trim(),message=String(req.body?.message||'').trim();
  if(name.length<2||name.length>180||!/^\S+@\S+\.\S+$/.test(email)||subject.length<2||subject.length>180||message.length<10||message.length>5000) return res.status(400).json({error:'Enter your name, a valid email, a subject, and a message of at least 10 characters.'});
  await pool.query('INSERT INTO contacts(name,email,phone,subject,message) VALUES($1,$2,$3,$4,$5)',[name,email,phone||null,subject,message]);
  res.status(201).json({ok:true});
}));
app.get('/api/contact', requireAccount, requireRole('admin'), asyncRoute(async(_req,res)=>{
  const {rows}=await pool.query('SELECT id,name,email,phone,subject,message,status,created_at FROM contacts ORDER BY created_at DESC LIMIT 200');
  res.json({items:rows});
}));
app.patch('/api/contact/:id/status', requireAccount, requireRole('admin'), asyncRoute(async(req,res)=>{
  const status=String(req.body?.status||'');if(!['new','read','resolved'].includes(status))return res.status(400).json({error:'Choose a valid inbox status.'});
  const {rows}=await pool.query('UPDATE contacts SET status=$1 WHERE id=$2 RETURNING id,status',[status,req.params.id]);if(!rows[0])return res.status(404).json({error:'Contact message not found.'});res.json({contact:rows[0]});
}));
app.get('/api/testimonials', asyncRoute(async(req,res)=>{
  const admin=req.query.admin==='true';
  if(admin){const token=sessionToken(req);if(!token)return res.status(401).json({error:'Sign in to continue.'});const actor=await pool.query("SELECT a.role FROM auth_sessions s JOIN accounts a ON a.id=s.account_id WHERE s.token_hash=$1 AND s.expires_at>NOW() AND a.status='active'",[hash(token)]);if(actor.rows[0]?.role!=='admin')return res.status(actor.rows[0]?403:401).json({error:'Administrator access required.'});}
  const {rows}=await pool.query(`SELECT id,name,designation,company,rating,message,status,created_at FROM testimonials ${admin?'':'WHERE status=\'approved\''} ORDER BY created_at DESC LIMIT 100`);res.json({items:rows});
}));
app.post('/api/testimonials', asyncRoute(async(req,res)=>{
  if(!allowPublicSubmission(req))return res.status(429).json({error:'Too many submissions. Please try again later.'});
  const name=String(req.body?.name||'').trim(),designation=String(req.body?.designation||'').trim(),company=String(req.body?.company||'').trim(),message=String(req.body?.message||'').trim(),rating=Number(req.body?.rating);
  if(name.length<2||name.length>180||message.length<10||message.length>3000||!Number.isInteger(rating)||rating<1||rating>5)return res.status(400).json({error:'Enter your name, a rating from 1–5, and a message of at least 10 characters.'});
  const {rows}=await pool.query("INSERT INTO testimonials(name,designation,company,rating,message,status) VALUES($1,$2,$3,$4,$5,'pending') RETURNING id,status",[name,designation||null,company||null,rating,message]);res.status(201).json({testimonial:rows[0]});
}));
app.patch('/api/testimonials/:id/status', requireAccount, requireRole('admin'), asyncRoute(async(req,res)=>{
  const status=String(req.body?.status||'');if(!['approved','rejected'].includes(status))return res.status(400).json({error:'Choose approved or rejected.'});
  const {rows}=await pool.query('UPDATE testimonials SET status=$1 WHERE id=$2 RETURNING id,status',[status,req.params.id]);if(!rows[0])return res.status(404).json({error:'Testimonial not found.'});res.json({testimonial:rows[0]});
}));

app.use((error: unknown, _req: Request, res: Response, _next: NextFunction) => {
  if (typeof error === 'object' && error && 'code' in error && error.code === '23505') return res.status(409).json({ error: 'That record already exists.' });
  console.error(error);
  res.status(500).json({ error: 'Something went wrong. Try again.' });
});
const host = process.env.HOST || '127.0.0.1';
let server: any;
const isServerless = Boolean(process.env.VERCEL || process.env.VERCEL_ENV || process.env.AWS_LAMBDA_FUNCTION_NAME || process.env.LAMBDA_TASK_ROOT || process.env.VERCEL_REGION || process.env.IS_SERVERLESS);
if (process.env.NODE_ENV !== 'test' && !isServerless) {
  server = app.listen(port, host, () => {
    console.log(`LJMR API listening at http://${host}:${port}`);
    // Check every minute whether today's jobs are due (see runScheduledJobs).
    const tick = () => void runScheduledJobs().catch(error => console.error('Scheduler failed:', error));
    setTimeout(tick, 15_000).unref();
    setInterval(tick, 60_000).unref();
  });
  // Every 10 minutes, check unpaid payment links from the last 2 days with the provider.
  async function reconcilePaymentLinks() {
    const { rows } = await pool.query("SELECT * FROM transactions WHERE payment_type='online' AND status='pending' AND checkout_url IS NOT NULL AND created_at>NOW()-interval '2 days' ORDER BY created_at LIMIT 50");
    for (const tx of rows) { try { await refreshLinkPayment(tx); } catch { break; } }
    await pool.query("UPDATE transactions SET status='failed',updated_at=NOW() WHERE payment_type='online' AND status='pending' AND created_at<NOW()-interval '3 days'");
  }
  setInterval(() => void reconcilePaymentLinks().catch(error => console.error('Payment reconcile failed:', error)), 10 * 60 * 1000).unref();
  // Let Coolify/Docker stop the container cleanly.
  for (const signal of ['SIGTERM', 'SIGINT'] as const) process.once(signal, () => { server.close(() => { void pool.end().finally(() => process.exit(0)); }); setTimeout(() => process.exit(0), 10_000).unref(); });
}

// Tests start the app on a random port.
export { app };
export default app;
