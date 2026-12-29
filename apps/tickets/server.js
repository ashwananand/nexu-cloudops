// Online ticket booking platform: events with a fixed number of seats.
import { ObjectId } from 'mongodb';
import { HttpError, integer, startService, text } from '@nexu/kit';

export const service = {
  name: 'tickets',
  setup: (db) => db.collection('events').createIndex({ createdAt: -1 }),
  routes(app, db) {
    const events = db.collection('events');

    app.get('/api/events', async (req, res) => {
      res.json(await events.find({}, { projection: { bookings: 0 } }).sort({ createdAt: -1 }).limit(50).toArray());
    });

    app.post('/api/events', async (req, res) => {
      const seats = integer(req.body, 'seats', 1, 5000);
      const event = { name: text(req.body, 'name'), seats, seatsLeft: seats, bookings: [], createdAt: new Date() };
      await events.insertOne(event);
      res.status(201).json(event);
    });

    // Checking and taking the seats is one atomic update on one document, so
    // two simultaneous buyers can never both get the last seat.
    app.post('/api/events/:id/bookings', async (req, res) => {
      if (!ObjectId.isValid(req.params.id)) throw new HttpError(404, 'event not found');
      const _id = new ObjectId(req.params.id);
      const booking = {
        _id: new ObjectId(), customer: text(req.body, 'customer'), quantity: integer(req.body, 'quantity', 1, 10),
      };
      const result = await events.updateOne(
        { _id, seatsLeft: { $gte: booking.quantity } },
        { $inc: { seatsLeft: -booking.quantity }, $push: { bookings: booking } },
      );
      if (result.modifiedCount === 0) {
        throw (await events.findOne({ _id }, { projection: { _id: 1 } }))
          ? new HttpError(409, 'not enough seats left') : new HttpError(404, 'event not found');
      }
      res.status(201).json(booking);
    });
  },
};

if (import.meta.main) startService(service);
