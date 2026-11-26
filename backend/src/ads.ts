// Ads (promotions) and the app logo: validation and media serving shared by the routes in index.ts.
import type { Request, Response } from 'express';

export const AD_PLACEMENTS = ['banner', 'floating', 'fullscreen'] as const;
export type AdPlacement = (typeof AD_PLACEMENTS)[number];
export const AD_FREQUENCIES = ['session', 'daily', 'always'] as const;

export const MAX_AD_IMAGE_BYTES = 5 * 1024 * 1024;
export const MAX_AD_VIDEO_BYTES = 25 * 1024 * 1024;
export const MAX_APP_LOGO_BYTES = 2 * 1024 * 1024;

/** Works out the file type from its first bytes, never from what the client claims. */
export function detectAdMime(data: Buffer): { mime: string; mediaType: 'image' | 'video' } | null {
  if (data.length > 8 && data[0] === 0x89 && data[1] === 0x50 && data[2] === 0x4e && data[3] === 0x47) return { mime: 'image/png', mediaType: 'image' };
  if (data.length > 3 && data[0] === 0xff && data[1] === 0xd8 && data[2] === 0xff) return { mime: 'image/jpeg', mediaType: 'image' };
  if (data.length > 12 && data.toString('latin1', 0, 4) === 'RIFF' && data.toString('latin1', 8, 12) === 'WEBP') return { mime: 'image/webp', mediaType: 'image' };
  if (data.length > 12 && data.toString('latin1', 4, 8) === 'ftyp') return { mime: 'video/mp4', mediaType: 'video' };
  if (data.length > 4 && data[0] === 0x1a && data[1] === 0x45 && data[2] === 0xdf && data[3] === 0xa3) return { mime: 'video/webm', mediaType: 'video' };
  return null;
}

/** Decodes base64 upload data, or null when it is not valid base64. */
export function decodeBase64(value: unknown): Buffer | null {
  const encoded = String(value ?? '').replace(/\s+/g, '');
  if (!encoded || !/^[A-Za-z0-9+/]+={0,2}$/.test(encoded)) return null;
  return Buffer.from(encoded, 'base64');
}

export const asPlacement = (value: unknown): AdPlacement =>
  (AD_PLACEMENTS as readonly string[]).includes(String(value)) ? (String(value) as AdPlacement) : 'banner';

/** Validates the editable fields of a promotion. Returns an error message, or the clean values. */
export function readAdFields(body: any): { error: string } | {
  title: string; target_url: string; starts_at: string | null; ends_at: string | null;
  placement: AdPlacement; frequency: string; close_delay_seconds: number;
} {
  const title = String(body?.title ?? '').trim();
  if (title.length < 2 || title.length > 180) return { error: 'Add a title between 2 and 180 characters.' };
  const target_url = String(body?.target_url ?? '').trim();
  if (target_url && !/^https:\/\//i.test(target_url) && !target_url.startsWith('/')) return { error: 'The ad link must use HTTPS or a local path like /vehicle-status.' };
  const placement = String(body?.placement ?? 'banner');
  if (!(AD_PLACEMENTS as readonly string[]).includes(placement)) return { error: 'Choose where the ad shows: banner, floating or full screen.' };
  const frequency = String(body?.frequency ?? 'session');
  if (!(AD_FREQUENCIES as readonly string[]).includes(frequency)) return { error: 'Choose how often the full-screen ad shows.' };
  const delay = Number(body?.close_delay_seconds ?? 3);
  if (!Number.isInteger(delay) || delay < 0 || delay > 15) return { error: 'The close button delay must be 0 to 15 seconds.' };
  const date = (value: unknown) => {
    if (value === null || value === undefined || value === '') return null;
    const d = new Date(String(value));
    return Number.isNaN(d.getTime()) ? undefined : d.toISOString();
  };
  const starts_at = date(body?.starts_at), ends_at = date(body?.ends_at);
  if (starts_at === undefined || ends_at === undefined) return { error: 'Enter valid start and end dates.' };
  if (starts_at && ends_at && ends_at <= starts_at) return { error: 'The end date must be after the start date.' };
  return { title, target_url, starts_at, ends_at, placement: placement as AdPlacement, frequency, close_delay_seconds: delay };
}

/**
 * Sends a stored file, honouring HTTP Range requests. Video players (iOS especially) need Range support
 * to play and seek, so ad videos are always served through this.
 */
export function sendMedia(req: Request, res: Response, data: Buffer, mime: string, cacheControl: string) {
  res.setHeader('Content-Type', mime);
  res.setHeader('Accept-Ranges', 'bytes');
  res.setHeader('Cache-Control', cacheControl);
  const range = /^bytes=(\d*)-(\d*)$/.exec(String(req.headers.range ?? '').trim());
  if (!range || (!range[1] && !range[2])) {
    res.setHeader('Content-Length', String(data.length));
    return res.send(data);
  }
  let start: number, end: number;
  if (!range[1]) { // suffix range: the last N bytes
    const suffix = Number(range[2]);
    start = Math.max(0, data.length - suffix);
    end = data.length - 1;
  } else {
    start = Number(range[1]);
    end = range[2] ? Math.min(Number(range[2]), data.length - 1) : data.length - 1;
  }
  if (start >= data.length || start > end) {
    res.setHeader('Content-Range', `bytes */${data.length}`);
    return res.sendStatus(416);
  }
  res.status(206);
  res.setHeader('Content-Range', `bytes ${start}-${end}/${data.length}`);
  res.setHeader('Content-Length', String(end - start + 1));
  return res.send(data.subarray(start, end + 1));
}

/** Small in-memory cache so a video's many Range requests do not each read the whole file from the database. */
const mediaCache = new Map<string, { data: Buffer; mime: string }>();
export function cachedMedia(key: string, load: () => Promise<{ data: Buffer; mime: string } | null>) {
  const hit = mediaCache.get(key);
  if (hit) { mediaCache.delete(key); mediaCache.set(key, hit); return Promise.resolve(hit); }
  return load().then(item => {
    if (item) {
      mediaCache.set(key, item);
      while (mediaCache.size > 6) mediaCache.delete(mediaCache.keys().next().value as string);
    }
    return item;
  });
}
export function forgetMedia(prefix: string) {
  for (const key of [...mediaCache.keys()]) if (key.startsWith(prefix)) mediaCache.delete(key);
}
