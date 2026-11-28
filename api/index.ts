import type { IncomingMessage, ServerResponse } from 'node:http';

export default async function handler(req: IncomingMessage, res: ServerResponse) {
  try {
    const { app } = await import('../backend/src/index.js');
    return app(req, res);
  } catch (err: any) {
    console.error('Vercel API handler failed to start:', err);
    res.statusCode = 500;
    res.setHeader('Content-Type', 'application/json');
    res.end(JSON.stringify({
      error: 'Vercel Serverless Initialization Error',
      message: err?.message || String(err),
      stack: err?.stack || null
    }));
  }
}
