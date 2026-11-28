// Rules for the customer's own records: password recovery checks, the driving licence,
// and photos uploaded for a vehicle (C-book / RC book and a front photo of the vehicle).
// Pure functions only, so they can be unit tested without a database.

/** A strict YYYY-MM-DD calendar date (e.g. 1993-02-26), or null. Also accepts DD-MM-YYYY. */
export function parseIsoDate(value: unknown): string | null {
  const s = String(value ?? '').trim();
  let y: number, m: number, d: number;
  let match = s.match(/^(\d{4})-(\d{2})-(\d{2})$/);
  if (match) [y, m, d] = [Number(match[1]), Number(match[2]), Number(match[3])];
  else if ((match = s.match(/^(\d{2})[-/](\d{2})[-/](\d{4})$/))) [d, m, y] = [Number(match[1]), Number(match[2]), Number(match[3])];
  else return null;
  const date = new Date(Date.UTC(y, m - 1, d));
  if (date.getUTCFullYear() !== y || date.getUTCMonth() !== m - 1 || date.getUTCDate() !== d) return null;
  return `${String(y).padStart(4, '0')}-${String(m).padStart(2, '0')}-${String(d).padStart(2, '0')}`;
}

/** A date of birth for someone aged 16 to 100 today, as YYYY-MM-DD, or null. */
export function validDateOfBirth(value: unknown, now = new Date()): string | null {
  const iso = parseIsoDate(value);
  if (!iso) return null;
  const [y, m, d] = iso.split('-').map(Number);
  let age = now.getFullYear() - y;
  if (now.getMonth() + 1 < m || (now.getMonth() + 1 === m && now.getDate() < d)) age--;
  return age >= 16 && age <= 100 ? iso : null;
}

/** Licence and registration numbers compared without spaces, dashes or case ("AP09 2011-0012345" = "AP0920110012345"). */
export const normalizeId = (value: unknown) => String(value ?? '').toUpperCase().replace(/[^A-Z0-9]/g, '');

/**
 * Password recovery without a code: the date of birth must match one on file (account or licence), and when the
 * customer has a licence or any vehicle on file, one of those numbers must be given too.
 * An account with no date of birth on file can never be recovered this way.
 */
export function recoveryMatches(onFile: { dobs: (string | null | undefined)[]; proofs: (string | null | undefined)[] }, given: { dob: string | null; proof: string }): boolean {
  const dobs = onFile.dobs.map(v => parseIsoDate(String(v ?? '').slice(0, 10))).filter((v): v is string => Boolean(v));
  if (!given.dob || dobs.length === 0 || !dobs.includes(given.dob)) return false;
  const proofs = onFile.proofs.map(normalizeId).filter(p => p.length >= 4);
  if (proofs.length === 0) return true;
  const proof = normalizeId(given.proof);
  return proof.length >= 4 && proofs.includes(proof);
}

export type ImageKind = 'licence_photo' | 'licence_signature' | 'rc_book' | 'vehicle_front';

/** Size limits after the app has shrunk the picture. The app sends a JPEG; PNG is accepted for signatures drawn on white. */
export const IMAGE_LIMITS: Record<ImageKind, { maxBytes: number; label: string }> = {
  licence_photo: { maxBytes: 400 * 1024, label: 'Passport-size photo' },
  licence_signature: { maxBytes: 300 * 1024, label: 'Signature' },
  rc_book: { maxBytes: 3 * 1024 * 1024, label: 'C-book (RC book) photo' },
  vehicle_front: { maxBytes: 3 * 1024 * 1024, label: 'Vehicle front photo' },
};

export function imageMime(data: Buffer): 'image/jpeg' | 'image/png' | null {
  if (data.length > 3 && data[0] === 0xff && data[1] === 0xd8 && data[2] === 0xff) return 'image/jpeg';
  if (data.length > 8 && data.subarray(0, 8).toString('hex') === '89504e470d0a1a0a') return 'image/png';
  return null;
}

/** Decodes a base64 image (with or without a data: prefix) and checks its type and size. */
export function checkImage(base64: unknown, kind: ImageKind): { ok: true; data: Buffer; mime: string } | { ok: false; error: string } {
  const { maxBytes, label } = IMAGE_LIMITS[kind];
  const raw = String(base64 ?? '').replace(/^data:[^,]*,/, '').replace(/\s+/g, '');
  if (!raw || !/^[A-Za-z0-9+/]+={0,2}$/.test(raw)) return { ok: false, error: `Choose a ${label.toLowerCase()} (JPG).` };
  const data = Buffer.from(raw, 'base64');
  const mime = imageMime(data);
  if (!mime) return { ok: false, error: `${label} must be a JPG image.` };
  if (data.length > maxBytes) return { ok: false, error: `${label} is too large (${Math.ceil(data.length / 1024)} KB). The limit is ${Math.round(maxBytes / 1024)} KB.` };
  return { ok: true, data, mime };
}

export type UploadKind = 'rc_book' | 'vehicle_front';
export const UPLOAD_LABELS: Record<UploadKind, string> = { rc_book: 'C-book (RC book)', vehicle_front: 'Vehicle front photo' };

/** Photos a renewal needs before payment: PUC needs the C-book and a front photo, road tax needs the C-book. */
export const RENEWAL_UPLOADS: Record<string, UploadKind[]> = {
  'PUC certificate': ['rc_book', 'vehicle_front'],
  'Road tax': ['rc_book'],
};

/** Upload kinds still missing for these renewal documents (a rejected upload counts as missing). */
export function missingUploads(documents: string[], uploads: { kind: string; status: string }[]): UploadKind[] {
  const have = new Set(uploads.filter(u => u.status !== 'rejected').map(u => u.kind));
  const needed = new Set<UploadKind>(documents.flatMap(d => RENEWAL_UPLOADS[d] || []));
  return [...needed].filter(k => !have.has(k));
}
