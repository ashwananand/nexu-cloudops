// On-demand home services platform: jobs that move through a fixed workflow.
import { ObjectId } from 'mongodb';
import { HttpError, startService, text } from '@nexu/kit';

// status -> the statuses it may be reached from
const ALLOWED_FROM = { assigned: ['requested'], completed: ['assigned'], cancelled: ['requested', 'assigned'] };

export const service = {
  name: 'services',
  setup: (db) => db.collection('jobs').createIndex({ status: 1, createdAt: -1 }),
  routes(app, db) {
    const jobs = db.collection('jobs');

    app.get('/api/jobs', async (req, res) => {
      const filter = typeof req.query.status === 'string' ? { status: req.query.status } : {};
      res.json(await jobs.find(filter).sort({ createdAt: -1 }).limit(50).toArray());
    });

    app.post('/api/jobs', async (req, res) => {
      const job = {
        customer: text(req.body, 'customer'), service: text(req.body, 'service'),
        address: text(req.body, 'address', 500), status: 'requested', createdAt: new Date(),
      };
      await jobs.insertOne(job);
      res.status(201).json(job);
    });

    app.patch('/api/jobs/:id', async (req, res) => {
      if (!ObjectId.isValid(req.params.id)) throw new HttpError(404, 'job not found');
      const status = text(req.body, 'status');
      if (!Object.hasOwn(ALLOWED_FROM, status)) throw new HttpError(400, 'unknown status');
      const _id = new ObjectId(req.params.id);
      const job = await jobs.findOneAndUpdate(
        { _id, status: { $in: ALLOWED_FROM[status] } }, { $set: { status } }, { returnDocument: 'after' },
      );
      if (!job) {
        const current = await jobs.findOne({ _id });
        throw current ? new HttpError(409, `cannot go from ${current.status} to ${status}`) : new HttpError(404, 'job not found');
      }
      res.json(job);
    });
  },
};

if (import.meta.main) startService(service);
