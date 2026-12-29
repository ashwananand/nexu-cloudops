import assert from 'node:assert/strict';
import { after, before, test } from 'node:test';
import { startForTest } from '@nexu/kit/testing.js';
import { service } from './server.js';

let api;
before(async () => { api = await startForTest(service); });
after(() => api.close());

const newJob = async () => (await api.call('POST', '/api/jobs', { customer: 'Ila', service: 'plumbing', address: '12 MG Road' })).body;

test('a job moves requested -> assigned -> completed and no other way', async () => {
  const job = await newJob();
  const move = async (status) => (await api.call('PATCH', `/api/jobs/${job._id}`, { status })).status;
  assert.equal(await move('completed'), 409);
  assert.equal(await move('assigned'), 200);
  assert.equal(await move('assigned'), 409);
  assert.equal(await move('completed'), 200);
  assert.equal(await move('cancelled'), 409);
});

test('rejects unknown statuses and unknown jobs', async () => {
  const job = await newJob();
  assert.equal((await api.call('PATCH', `/api/jobs/${job._id}`, { status: 'constructor' })).status, 400);
  assert.equal((await api.call('PATCH', '/api/jobs/nope', { status: 'assigned' })).status, 404);
});
