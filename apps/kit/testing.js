// Starts a service on a random port against a throwaway database.
import { randomUUID } from 'node:crypto';
import { startService } from './index.js';

export async function startForTest(service) {
  const base = process.env.TEST_MONGO_URL;
  if (!base) throw new Error('Set TEST_MONGO_URL, for example mongodb://127.0.0.1:27018');
  const running = startService({
    ...service, port: 0, quiet: true, mongoUrl: `${base}/test_${service.name}_${randomUUID().slice(0, 8)}`,
  });
  await running.ready;
  const origin = `http://127.0.0.1:${running.server.address().port}`;
  return {
    async call(method, path, body) {
      const res = await fetch(origin + path, {
        method, headers: { 'content-type': 'application/json' }, body: body && JSON.stringify(body),
      });
      return { status: res.status, body: await res.json() };
    },
    async close() { await running.db.dropDatabase(); await running.stop(); },
  };
}
