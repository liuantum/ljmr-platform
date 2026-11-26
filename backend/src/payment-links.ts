// Hosted payment links (Razorpay Payment Links / Cashfree Payment Links).
// The customer pays on the provider's own page, which works the same on web, Android and iOS without an SDK.
// Payment status is always read back from the provider's API; nothing the browser sends is trusted.
export type GatewayConfig = { provider: 'razorpay' | 'cashfree'; environment: 'sandbox' | 'live'; publicKey: string; secret: string; apiVersion: string };
export type LinkRequest = { reference: string; amount: number; purpose: string; customer: { name: string; email: string; phone: string }; returnUrl: string };
export type LinkResult = { id: string; url: string };
export type LinkStatus = { state: 'paid' | 'pending' | 'failed'; paymentId?: string; method?: string; raw: unknown };

const razorpayBase = () => (process.env.RAZORPAY_API_BASE || 'https://api.razorpay.com').replace(/\/+$/, '');
const cashfreeBase = (env: string) => (process.env.CASHFREE_API_BASE || (env === 'live' ? 'https://api.cashfree.com/pg' : 'https://sandbox.cashfree.com/pg')).replace(/\/+$/, '');

async function call(url: string, init: RequestInit): Promise<any> {
  let response: Response;
  try { response = await fetch(url, { ...init, signal: AbortSignal.timeout(15000) }); } catch { throw new Error('The payment provider could not be reached. Try again in a minute.'); }
  let body: any = null;
  try { body = await response.json(); } catch { /* non-JSON error body */ }
  if (!response.ok) {
    const detail = body?.error?.description || body?.message || `HTTP ${response.status}`;
    throw new Error(`The payment provider refused the request (${String(detail).slice(0, 200)}). Check the gateway settings.`);
  }
  return body;
}

function razorpayHeaders(g: GatewayConfig) {
  return { Authorization: `Basic ${Buffer.from(`${g.publicKey}:${g.secret}`).toString('base64')}`, 'Content-Type': 'application/json' };
}
function cashfreeHeaders(g: GatewayConfig) {
  return { 'Content-Type': 'application/json', 'x-api-version': g.apiVersion || '2025-01-01', 'x-client-id': g.publicKey, 'x-client-secret': g.secret };
}

export async function createPaymentLink(g: GatewayConfig, r: LinkRequest): Promise<LinkResult> {
  const phone = r.customer.phone.replace(/\D/g, '').slice(-10);
  if (g.provider === 'razorpay') {
    const body = await call(`${razorpayBase()}/v1/payment_links`, {
      method: 'POST',
      headers: razorpayHeaders(g),
      body: JSON.stringify({
        amount: Math.round(r.amount * 100), currency: 'INR', accept_partial: false, reference_id: r.reference, description: r.purpose.slice(0, 2048),
        customer: { name: r.customer.name, email: r.customer.email, ...(phone.length === 10 ? { contact: `+91${phone}` } : {}) },
        notify: { sms: false, email: false }, reminder_enable: false,
        callback_url: r.returnUrl, callback_method: 'get',
        expire_by: Math.floor(Date.now() / 1000) + 2 * 24 * 3600,
      }),
    });
    if (!body?.id || !body?.short_url) throw new Error('Razorpay did not return a payment link.');
    return { id: String(body.id), url: String(body.short_url) };
  }
  if (phone.length !== 10) throw new Error('Add a valid 10-digit mobile number to your profile before paying online.');
  const body = await call(`${cashfreeBase(g.environment)}/links`, {
    method: 'POST',
    headers: cashfreeHeaders(g),
    body: JSON.stringify({
      link_id: r.reference, link_amount: Number(r.amount.toFixed(2)), link_currency: 'INR', link_purpose: r.purpose.slice(0, 500),
      customer_details: { customer_phone: phone, customer_email: r.customer.email, customer_name: r.customer.name },
      link_notify: { send_sms: false, send_email: false },
      link_meta: { return_url: r.returnUrl },
      link_expiry_time: new Date(Date.now() + 2 * 24 * 3600 * 1000).toISOString(),
    }),
  });
  if (!body?.link_url) throw new Error('Cashfree did not return a payment link.');
  return { id: String(body.link_id || r.reference), url: String(body.link_url) };
}

export async function fetchPaymentLinkStatus(g: GatewayConfig, linkId: string): Promise<LinkStatus> {
  if (g.provider === 'razorpay') {
    const body = await call(`${razorpayBase()}/v1/payment_links/${encodeURIComponent(linkId)}`, { method: 'GET', headers: razorpayHeaders(g) });
    const status = String(body?.status || '');
    const payment = Array.isArray(body?.payments) ? body.payments.find((p: any) => p?.status === 'captured') || body.payments[0] : undefined;
    if (status === 'paid') return { state: 'paid', paymentId: payment?.payment_id, method: payment?.method, raw: body };
    if (status === 'expired' || status === 'cancelled') return { state: 'failed', raw: body };
    return { state: 'pending', raw: body };
  }
  const body = await call(`${cashfreeBase(g.environment)}/links/${encodeURIComponent(linkId)}`, { method: 'GET', headers: cashfreeHeaders(g) });
  const status = String(body?.link_status || '').toUpperCase();
  if (status === 'PAID') return { state: 'paid', paymentId: String(body?.cf_link_id || ''), raw: body };
  if (status === 'EXPIRED' || status === 'CANCELLED') return { state: 'failed', raw: body };
  return { state: 'pending', raw: body };
}
