// Shared plumbing for the three services: logging, health checks, MongoDB and
// graceful shutdown. Business logic stays in each service's own server.js.
import express from 'express';
import { MongoClient } from 'mongodb';

const DB_DOWN = new Set([
  'MongoNetworkError', 'MongoNetworkTimeoutError', 'MongoServerSelectionError',
  'MongoNotConnectedError', 'MongoTopologyClosedError', 'MongoPoolClearedError',
  'PoolClearedOnNetworkError', 'MongoPoolClosedError', 'MongoWaitQueueTimeoutError',
  'MongoOperationTimeoutError',
]);

export class HttpError extends Error {
  constructor(status, message) { super(message); this.status = status; }
}

// Accept only plain, non-empty strings. This also blocks operator injection
// such as {"customer": {"$gt": ""}}.
export function text(body, field, max = 200) {
  const value = body?.[field];
  if (typeof value !== 'string' || !value.trim() || value.length > max) {
    throw new HttpError(400, `${field} must be a non-empty string of at most ${max} characters`);
  }
  return value.trim();
}

export function integer(body, field, min, max) {
  const value = body?.[field];
  if (!Number.isInteger(value) || value < min || value > max) {
    throw new HttpError(400, `${field} must be an integer from ${min} to ${max}`);
  }
  return value;
}

export function startService({
  name, setup, routes,
  port = Number(process.env.PORT ?? 3000),
  mongoUrl = process.env.MONGO_URL,
  version = process.env.APP_VERSION ?? 'dev',
  quiet = false,
}) {
  if (!mongoUrl) throw new Error('MONGO_URL is required');

  const log = (level, msg, extra = {}) => {
    if (!quiet) console.log(JSON.stringify({ ts: new Date().toISOString(), level, app: name, version, msg, ...extra }));
  };

  const client = new MongoClient(mongoUrl, {
    appName: name, maxPoolSize: 10, serverSelectionTimeoutMS: 2000, connectTimeoutMS: 2000, socketTimeoutMS: 5000,
  });
  const db = client.db();
  let stopping = false;

  const app = express();
  app.disable('x-powered-by');
  app.use((req, res, next) => {
    res.set('X-App-Version', version);
    const start = performance.now();
    res.on('finish', () => {
      if (req.path === '/healthz' || req.path === '/readyz') return;
      log('info', 'request', {
        method: req.method, path: req.path, status: res.statusCode,
        ms: Math.round(performance.now() - start), requestId: req.get('x-request-id'),
      });
    });
    next();
  });
  app.use(express.json({ limit: '16kb' }));

  app.get('/', (req, res) => res.json({ app: name, version }));

  // Liveness: is this process able to answer? Never depends on MongoDB, so a
  // database outage cannot trigger pointless container restarts.
  app.get('/healthz', (req, res) => res.json({ status: 'ok', version }));

  // Readiness: can it do useful work right now? Used by deploys and monitoring.
  app.get('/readyz', async (req, res) => {
    if (stopping) return res.status(503).json({ status: 'stopping' });
    try {
      await db.command({ ping: 1 });
      res.json({ status: 'ready', version });
    } catch (err) {
      res.status(503).json({ status: 'database unavailable', error: err.name });
    }
  });

  routes(app, db);

  app.use((req, res) => res.status(404).json({ error: 'not found' }));
  app.use((err, req, res, next) => {
    if (DB_DOWN.has(err.name)) {
      log('error', 'database unavailable', { error: err.name, path: req.path });
      return res.status(503).set('Retry-After', '5').json({ error: 'temporarily unavailable, please retry' });
    }
    const status = err.status ?? 500;
    if (status >= 500) log('error', 'unhandled error', { error: err.stack, path: req.path });
    res.status(status).json({ error: status >= 500 ? 'internal error' : err.message });
  });

  // Create indexes in the background so the service still starts, and reports
  // itself as not ready, when MongoDB is down.
  const ready = (async () => {
    while (!stopping) {
      try { await setup(db); log('info', 'database ready'); return; }
      catch (err) {
        if (stopping) return;
        log('warn', 'database setup failed, retrying', { error: err.message });
        await new Promise((r) => setTimeout(r, 2000).unref());
      }
    }
  })();

  const server = app.listen(port, (err) => {
    if (err) { log('error', 'listen failed', { error: err.message }); process.exit(1); }
    log('info', 'listening', { port: server.address().port });
  });

  async function stop() {
    if (stopping) return;
    stopping = true;
    log('info', 'shutting down');
    await new Promise((r) => server.close(r)); // lets in-flight requests finish
    await client.close();
  }
  for (const signal of ['SIGTERM', 'SIGINT']) {
    process.once(signal, () => stop().then(() => process.exit(0), () => process.exit(1)));
  }
  return { server, db, ready, stop };
}
