export default async function handler(req, res) {
  try {
    const mod = await import('./index.js');
    const app = mod.default || mod.app || mod;
    return app(req, res);
  } catch (err) {
    res.statusCode = 500;
    res.setHeader('Content-Type', 'application/json');
    res.end(JSON.stringify({
      error: 'CRASH_IN_API',
      message: err && err.message,
      stack: err && err.stack
    }));
  }
}
