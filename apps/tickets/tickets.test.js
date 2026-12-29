import assert from 'node:assert/strict';
import { after, before, test } from 'node:test';
import { startForTest } from '@nexu/kit/testing.js';
import { service } from './server.js';

let api;
before(async () => { api = await startForTest(service); });
after(() => api.close());

test('never oversells when 30 people race for 10 seats', async () => {
  const { body: event } = await api.call('POST', '/api/events', { name: 'Concert', seats: 10 });
  const results = await Promise.all(Array.from({ length: 30 }, (_, i) =>
    api.call('POST', `/api/events/${event._id}/bookings`, { customer: `c${i}`, quantity: 1 })));
  assert.equal(results.filter((r) => r.status === 201).length, 10);
  assert.equal(results.filter((r) => r.status === 409).length, 20);
  const { body: events } = await api.call('GET', '/api/events');
  assert.equal(events.find((e) => e._id === event._id).seatsLeft, 0);
});

test('rejects bad input', async () => {
  assert.equal((await api.call('POST', '/api/events', { name: 'X', seats: -1 })).status, 400);
  assert.equal((await api.call('POST', '/api/events/nope/bookings', { customer: 'c', quantity: 1 })).status, 404);
  assert.equal((await api.call('POST', '/api/events/0123456789abcdef01234567/bookings', { customer: 'c', quantity: 1 })).status, 404);
});
