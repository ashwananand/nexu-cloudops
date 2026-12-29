import assert from 'node:assert/strict';
import { after, before, test } from 'node:test';
import { startService } from './index.js';

let running, origin;
before(async () => {
  running = startService({
    name: 'kit', port: 0, quiet: true, version: 'v-test',
    mongoUrl: 'mongodb://127.0.0.1:1/none', // nothing listens here
    setup: (db) => db.command({ ping: 1 }),
    routes: (app, db) => {
      app.get('/data', async (req, res) => res.json(await db.collection('x').find().toArray()));
      app.get('/bug', () => { throw new Error('secret detail'); });
    },
  });
  if (!running.server.listening) await new Promise((r) => running.server.once('listening', r));
  origin = `http://127.0.0.1:${running.server.address().port}`;
});
after(() => running.stop());

test('stays alive but not ready while MongoDB is down', async () => {
  const [live, ready] = await Promise.all([fetch(`${origin}/healthz`), fetch(`${origin}/readyz`)]);
  assert.equal(live.status, 200);
  assert.equal(ready.status, 503);
});

test('answers 503 with Retry-After instead of hanging when MongoDB is down', async () => {
  const res = await fetch(`${origin}/data`, { signal: AbortSignal.timeout(6000) });
  assert.equal(res.status, 503);
  assert.equal(res.headers.get('retry-after'), '5');
});

test('hides internal error details and reports its version', async () => {
  const res = await fetch(`${origin}/bug`);
  assert.equal(res.status, 500);
  assert.equal(res.headers.get('x-app-version'), 'v-test');
  assert.deepEqual(await res.json(), { error: 'internal error' });
});

test('rejects malformed JSON with 400', async () => {
  const res = await fetch(`${origin}/data`, { method: 'POST', headers: { 'content-type': 'application/json' }, body: '{oops' });
  assert.equal(res.status, 400);
});
