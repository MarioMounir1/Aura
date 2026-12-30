// The plan must fit the days and equipment the user answered with
const db = {
  user: { findUnique: jest.fn(), update: jest.fn() },
  workoutSession: { findFirst: jest.fn(), findMany: jest.fn(), count: jest.fn(), deleteMany: jest.fn() },
  sessionOverride: { deleteMany: jest.fn(), findFirst: jest.fn(), findUnique: jest.fn(), findMany: jest.fn() },
  exercise: { findFirst: jest.fn(), findMany: jest.fn(), create: jest.fn() },
  exerciseSet: { findMany: jest.fn(), findFirst: jest.fn() },
  workoutExercise: { findMany: jest.fn(), findFirst: jest.fn() },
};
jest.mock('../services/prisma.service', () => ({
  __esModule: true,
  get default() {
    return db;
  },
}));
jest.mock('../services/coach.service', () => ({}));
jest.mock('../services/notification.service', () => ({}));

import { canDoWith, EXERCISE_LIST, findListedExercise } from '../config/exercise-list';
import { DAY_EXERCISES, exercisesForDay, setupWorkoutRoutine } from '../controllers/workout.controller';

async function setup(body: object) {
  const res = { status: jest.fn().mockReturnThis(), json: jest.fn() };
  await setupWorkoutRoutine({ user: { id: 'me' }, body } as never, res as never);
  return { status: res.status.mock.calls[0][0], data: res.json.mock.calls[0][0].data };
}

beforeEach(() => {
  jest.clearAllMocks();
  jest.spyOn(console, 'log').mockImplementation(() => undefined);
  
  for (const table of Object.values(db)) {
    for (const fn of Object.values(table)) fn.mockResolvedValue(null);
  }
  db.workoutSession.findMany.mockResolvedValue([]);
  db.exerciseSet.findMany.mockResolvedValue([]);
  db.exercise.create.mockImplementation(async ({ data }) => ({ id: data.name, ...data }));
});
afterEach(() => jest.restoreAllMocks());

it.each([
  [1, 'full_body'],
  [2, 'full_body'],
  [2, 'full_body_2'],
])('%i day(s) a week never becomes a longer plan (%s)', async (daysPerWeek, splitType) => {
  const { status, data } = await setup({ daysPerWeek, splitType, splitName: 'X', equipment: 'dumbbells' });
  expect(status).toBe(200);
  expect(data.routine.weekSchedule.filter((d: string) => d !== 'Rest')).toHaveLength(daysPerWeek);
  expect(db.user.update.mock.calls[0][0].data).toMatchObject({
    workoutDays: daysPerWeek,
    workoutSplitType: `full_body_${daysPerWeek}`,
    workoutEquipment: 'dumbbells',
  });
});

it('keeps the saved equipment when the plan changes without asking for it', async () => {
  await setup({ daysPerWeek: 3, splitType: 'full_body', splitName: 'X' });
  expect(db.user.update.mock.calls[0][0].data.workoutEquipment).toBeUndefined();
});

it.each(['dumbbells', 'none'] as const)('every day can be done with: %s', (equipment) => {
  for (const [day, template] of Object.entries(DAY_EXERCISES)) {
    const original = template.slice(0, 5);
    const exercises = exercisesForDay(day, equipment);
    expect(exercises.map((e) => e.targetSets)).toEqual(original.map((e) => e.targetSets));
    expect(new Set(exercises.map((e) => e.name)).size).toBe(original.length);
    for (const { name } of exercises) {
      const listed = findListedExercise(name);
      expect(listed?.name).toBe(name);
      expect(canDoWith(listed!, equipment)).toBe(true);
    }
  }
});

it('leaves plans of people who never answered as they are', () => {
  for (const [day, template] of Object.entries(DAY_EXERCISES)) {
    const original = template.slice(0, 5);
    expect(exercisesForDay(day, null)).toEqual(original);
    for (const e of template) expect(EXERCISE_LIST.map((l) => l.name)).toContain(e.name);
  }
});
