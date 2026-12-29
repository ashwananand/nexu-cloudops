import assert from 'node:assert/strict';
import { after, before, test } from 'node:test';
import { startForTest } from '@nexu/kit/testing.js';
import { service } from './server.js';

let api;
before(async () => { api = await startForTest(service); });
after(() => api.close());

test('a tutor cannot be double booked, even by simultaneous requests', async () => {
  const { body: tutor } = await api.call('POST', '/api/tutors', { name: 'Asha', subject: 'maths' });
  const booking = { tutorId: tutor._id, student: 'Ravi', startsAt: '2027-01-05T10:00:00Z' };
  const results = await Promise.all(Array.from({ length: 5 }, () => api.call('POST', '/api/sessions', booking)));
  assert.deepEqual(results.map((r) => r.status).sort(), [201, 409, 409, 409, 409]);
});

test('filters tutors by subject', async () => {
  await api.call('POST', '/api/tutors', { name: 'Meera', subject: 'physics' });
  const { body } = await api.call('GET', '/api/tutors?subject=physics');
  assert.deepEqual(body.map((t) => t.name), ['Meera']);
});

test('rejects bad input', async () => {
  assert.equal((await api.call('POST', '/api/tutors', { name: { $gt: '' }, subject: 'x' })).status, 400);
  assert.equal((await api.call('POST', '/api/sessions', { tutorId: 'nope', student: 'R', startsAt: '2027-01-05' })).status, 404);
  assert.equal((await api.call('POST', '/api/sessions', { tutorId: 'nope', student: 'R', startsAt: 'later' })).status, 400);
});
