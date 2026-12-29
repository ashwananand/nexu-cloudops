// Education and tutoring platform: tutors and bookable sessions.
import { ObjectId } from 'mongodb';
import { HttpError, startService, text } from '@nexu/kit';

export const service = {
  name: 'tutoring',
  // The unique index, not application code, is what prevents double booking.
  setup: (db) => db.collection('sessions').createIndex({ tutorId: 1, startsAt: 1 }, { unique: true }),
  routes(app, db) {
    const tutors = db.collection('tutors');
    const sessions = db.collection('sessions');

    app.get('/api/tutors', async (req, res) => {
      const filter = typeof req.query.subject === 'string' ? { subject: req.query.subject } : {};
      res.json(await tutors.find(filter).sort({ _id: -1 }).limit(50).toArray());
    });

    app.post('/api/tutors', async (req, res) => {
      const tutor = { name: text(req.body, 'name'), subject: text(req.body, 'subject') };
      await tutors.insertOne(tutor);
      res.status(201).json(tutor);
    });

    app.get('/api/sessions', async (req, res) => {
      res.json(await sessions.find().sort({ startsAt: 1 }).limit(50).toArray());
    });

    app.post('/api/sessions', async (req, res) => {
      const tutorId = text(req.body, 'tutorId');
      const student = text(req.body, 'student');
      const startsAt = new Date(text(req.body, 'startsAt'));
      if (Number.isNaN(startsAt.getTime())) throw new HttpError(400, 'startsAt must be an ISO date');
      if (!ObjectId.isValid(tutorId) || !(await tutors.findOne({ _id: new ObjectId(tutorId) }))) {
        throw new HttpError(404, 'tutor not found');
      }
      const session = { tutorId: new ObjectId(tutorId), student, startsAt };
      try {
        await sessions.insertOne(session);
      } catch (err) {
        if (err.code === 11000) throw new HttpError(409, 'tutor is already booked at that time');
        throw err;
      }
      res.status(201).json(session);
    });
  },
};

if (import.meta.main) startService(service);
