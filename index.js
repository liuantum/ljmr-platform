export default async function handler(req, res) {
  try {
    const appModule = await import('./api/index.js');
    const app = appModule.default || appModule.app || appModule;
    return app(req, res);
  } catch (err) {
    res.statusCode = 500;
    res.setHeader('Content-Type', 'application/json');
    res.end(JSON.stringify({
      error: 'CRASH_IN_HANDLER',
      message: err && err.message,
      stack: err && err.stack
    }));
  }
}
