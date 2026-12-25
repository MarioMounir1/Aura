// A workout can only be touched by the person it belongs to
const db = {
  workoutSession: {
    count: jest.fn(),
    update: jest.fn(),
    create: jest.fn(),
    findUnique: jest.fn(),
    deleteMany: jest.fn(),
  },
  workoutExercise: { count: jest.fn(), create: jest.fn(), update: jest.fn(), deleteMany: jest.fn() },
  exerciseSet: { findFirst: jest.fn(), create: jest.fn(), update: jest.fn(), deleteMany: jest.fn() },
  exercise: { findMany: jest.fn(), findFirst: jest.fn(), create: jest.fn() },
  user: { findUnique: jest.fn() },
  $transaction: jest.fn(async (ops: unknown[]) => Promise.all(ops)),
};
jest.mock('../services/prisma.service', () => ({
  __esModule: true,
  get default() {
    return db;
  },
}));
jest.mock('../services/coach.service', () => ({ generateWorkoutSummaryNote: async () => 'Nice' }));
jest.mock('../services/notification.service', () => ({}));

import {
  addExercise,
  discardSession,
  finishSession,
  logSet,
  saveSession,
  swapSessionExercise,
} from '../controllers/workout.controller';

const ID = '11111111-1111-4111-8111-111111111111';

async function call(handler: typeof logSet, body: object = {}, id = ID) {
  const res = { status: jest.fn().mockReturnThis(), json: jest.fn() };
  await handler({ user: { id: 'me' }, params: { id }, body } as never, res as never);
  return res.status.mock.calls[0][0] as number;
}

const workout = {
  name: 'Push',
  startedAt: '2026-01-01T10:00:00.000Z',
  endedAt: '2026-01-01T11:00:00.000Z',
  notes: 'Great workout!',
  exercises: [{ name: 'Bench', sets: [{ setNumber: 1, reps: 8, weightKg: 80 }] }],
};

beforeEach(() => {
  jest.clearAllMocks();
  jest.spyOn(console, 'error').mockImplementation(() => undefined);
  db.exercise.findFirst.mockResolvedValue({ id: 'ex-1' });
});
afterEach(() => jest.restoreAllMocks());

describe("someone else's workout", () => {
  beforeEach(() => {
    db.workoutSession.count.mockResolvedValue(0);
    db.workoutExercise.count.mockResolvedValue(0);
    db.workoutSession.findUnique.mockResolvedValue({ userId: 'other' });
  });

  it.each([
    ['add an exercise', addExercise, { sessionId: ID, exerciseId: 'e', order: 0 }],
    ['log a set', logSet, { workoutExerciseId: 'we', setNumber: 1, reps: 5, weightKg: 20 }],
    ['finish', finishSession, {}],
    ['swap', swapSessionExercise, { workoutExerciseId: 'we', newExerciseId: 'e' }],
    ['overwrite', saveSession, workout],
  ])('cannot %s', async (_name, handler, body) => {
    expect(await call(handler, body)).toBe(404);
    expect(db.workoutExercise.create).not.toHaveBeenCalled();
    expect(db.workoutExercise.update).not.toHaveBeenCalled();
    expect(db.workoutExercise.deleteMany).not.toHaveBeenCalled();
    expect(db.exerciseSet.create).not.toHaveBeenCalled();
    expect(db.exerciseSet.deleteMany).not.toHaveBeenCalled();
    expect(db.workoutSession.update).not.toHaveBeenCalled();
  });

  it('is left alone by a discard', async () => {
    await call(discardSession);
    expect(db.workoutSession.deleteMany).toHaveBeenCalledWith({ where: { id: ID, userId: 'me' } });
  });
});

describe('logSet', () => {
  it.each([{ reps: -1 }, { weightKg: -5 }, { weightKg: 100000 }])('refuses %p', async (bad) => {
    expect(await call(logSet, { workoutExerciseId: 'we', setNumber: 1, ...bad })).toBe(400);
  });
});

describe('saveSession', () => {
  it('stores a workout the server never heard of', async () => {
    db.workoutSession.findUnique.mockResolvedValue(null);
    db.workoutSession.create.mockResolvedValue({ id: ID, userId: 'me', name: 'Push' });
    expect(await call(saveSession, workout)).toBe(200);
    expect(db.workoutSession.create.mock.calls[0][0].data).toMatchObject({
      id: ID,
      userId: 'me',
      endedAt: new Date(workout.endedAt),
      exercises: {
        create: [
          { exerciseId: 'ex-1', order: 0, sets: { create: [{ setNumber: 1, reps: 8, weightKg: 80, isCompleted: true }] } },
        ],
      },
    });
  });

  it('replaces the sets when the same workout is sent again', async () => {
    db.workoutSession.findUnique.mockResolvedValue({ userId: 'me', exercises: [] });
    db.workoutSession.update.mockResolvedValue({ id: ID, userId: 'me', name: 'Push' });
    expect(await call(saveSession, workout)).toBe(200);
    expect(db.workoutExercise.deleteMany).toHaveBeenCalled();
    expect(db.workoutSession.create).not.toHaveBeenCalled();
  });

  it('refuses an id that is not a uuid', async () => {
    expect(await call(saveSession, workout, 'abc')).toBe(400);
  });
});
