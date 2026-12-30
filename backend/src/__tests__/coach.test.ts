// What the coach saves and says. The AI is faked: whatever it answers, only
// real exercises may be saved and every change must be told.
interface Row { id: string; exerciseId: string; order: number; targetSets: number | null; sets: { isCompleted: boolean }[] }
interface Session { id: string; name: string; startedAt: Date; endedAt: Date | null; exercises: Row[] }

const user: Record<string, any> = {};
let session: Session | null = null;
let exercises: { id: string; name: string; muscleGroup: string; description?: string }[] = [];
let nextId = 0;
const withExercise = (s: Session | null) =>
  s && { ...s, exercises: [...s.exercises].sort((a, b) => a.order - b.order).map((r) => ({ ...r, exercise: exercises.find((e) => e.id === r.exerciseId) })) };
const newRow = (r: any): Row => ({ id: `row-${nextId++}`, targetSets: null, sets: [], ...r });

const db = {
  user: {
    findUnique: jest.fn(async () => ({ ...user })),
    update: jest.fn(async ({ data }: any) => Object.assign(user, Object.fromEntries(Object.entries(data).filter(([, v]) => v !== undefined)))),
  },
  sessionOverride: { findUnique: jest.fn(async () => null), deleteMany: jest.fn(async () => null), upsert: jest.fn(async (_: any) => null) },
  exercise: {
    findUnique: jest.fn(async ({ where }: any) => exercises.find((e) => e.id === where.id) ?? null),
    findFirst: jest.fn(async ({ where }: any) => exercises.find((e) => e.name.toLowerCase() === where.name.equals.toLowerCase()) ?? null),
    findMany: jest.fn(async () => exercises),
    createMany: jest.fn(async ({ data }: any) => void exercises.push(...data)),
    create: jest.fn(async ({ data }: any) => {
      const made = { id: `ex-${data.name}`, ...data };
      exercises.push(made);
      return made;
    }),
  },
  exerciseSet: { findMany: jest.fn(async () => []), deleteMany: jest.fn(async () => null) },
  workoutExercise: {
    findMany: jest.fn(async () => []),
    create: jest.fn(async ({ data }: any) => void session!.exercises.push(newRow(data))),
    update: jest.fn(async ({ where, data }: any) => Object.assign(session!.exercises.find((r) => r.id === where.id)!, data)),
    deleteMany: jest.fn(async ({ where }: any) => {
      session!.exercises = session!.exercises.filter((r) => !where.id.in.includes(r.id));
    }),
  },
  workoutSession: {
    findFirst: jest.fn(async ({ where }: any) => (where.endedAt === null ? withExercise(session) : null)),
    findMany: jest.fn(async () => []),
    count: jest.fn(async () => (session && session.exercises.length > 0 ? 1 : 0)),
    create: jest.fn(async ({ data }: any) => {
      session = { id: 's', name: data.name, startedAt: new Date(), endedAt: null, exercises: data.exercises.create.map(newRow) };
      return withExercise(session);
    }),
    update: jest.fn(),
  },
};
jest.mock('../services/prisma.service', () => ({
  __esModule: true,
  get default() {
    return db;
  },
}));
const ai = jest.fn();
jest.mock('../services/coach.service', () => ({
  extractPlanInfoFromMessage: jest.requireActual('../services/coach.service').extractPlanInfoFromMessage,
  interpretSessionRequest: (...args: unknown[]) => ai(...args),
}));
jest.mock('../services/notification.service', () => ({}));
jest.mock('../services/usage.service', () => ({
  checkUsage: async () => ({ allowed: true, remaining: null }),
  recordUsage: async () => undefined,
}));

import { canDoWith, EquipmentLevel, EXERCISE_LIST, findListedExercise } from '../config/exercise-list';
import { DAY_EXERCISES, exercisesForDay, getExerciseAlternatives, interpretWorkoutSessionRequest } from '../controllers/workout.controller';
import { addMissingExercises } from '../services/workout.service';
import { matchExercise, readEquipment, readExerciseCount, readTrainingDays } from '../services/coach-request';

const FULL_BODY = DAY_EXERCISES['Full Body A'].slice(0, 5);

async function tell(message: string, aiAnswer: object = { intent: 'chat', reply: 'Hi' }) {
  ai.mockResolvedValue(aiAnswer);
  const res = { status: jest.fn().mockReturnThis(), json: jest.fn(), setHeader: jest.fn() };
  await interpretWorkoutSessionRequest({ user: { id: 'me', timeZone: 'UTC' }, body: { message } } as never, res as never);
  expect(res.status).toHaveBeenCalledWith(200);
  const { confirmationMessage: reply, currentSession, actionExecuted: done } = res.json.mock.calls[0][0].data;
  const today = (currentSession?.exercises ?? []) as { name: string; targetSets: number }[];
  for (const { name } of today) expect(findListedExercise(name)?.name).toBe(name);
  return { reply: reply as string, done, today };
}

const names = (list: { name: string }[]) => list.map((e) => e.name);
const sets = (list: { targetSets: number }[]) => list.map((e) => e.targetSets);
const allFit = (list: { name: string }[], kit: EquipmentLevel) =>
  names(list).filter((n) => !canDoWith(findListedExercise(n)!, kit));

function trains(day: string, days = 2) {
  const splits: Record<number, string> = { 1: 'full_body_1', 2: 'full_body_2', 6: 'ppl_2x' };
  Object.assign(user, {
    id: 'me', workoutSplitType: splits[days], workoutSplitName: 'Plan', workoutDays: days,
    workoutConfiguredAt: new Date(), workoutEquipment: null,
  });
  db.sessionOverride.findUnique.mockResolvedValue({ dayType: day } as never);
}

/** As if today's workout had been started already. */
async function start() {
  const today = exercisesForDay('Full Body A', user.workoutEquipment);
  for (const e of today) if (!exercises.some((x) => x.name === e.name)) await db.exercise.create({ data: { name: e.name, muscleGroup: e.muscleGroup } });
  session = {
    id: 's', name: 'Full Body A', startedAt: new Date(), endedAt: null,
    exercises: today.map((e, order) => newRow({ exerciseId: `ex-${e.name}`, order, targetSets: e.targetSets })),
  };
}

beforeEach(() => {
  jest.clearAllMocks();
  for (const how of ['log', 'warn', 'error'] as const) jest.spyOn(console, how).mockImplementation(() => undefined);
  session = null;
  exercises = [];
  trains('Full Body A');
});
afterEach(() => jest.restoreAllMocks());

describe('only dumbbells', () => {
  it.each([['before the workout', false], ['with the workout started', true]])('checks every exercise, %s', async (_when, started) => {
    if (started) await start();
    const { reply, done, today } = await tell('I have only dumbbells at home. What should I do instead of the bench press?');
    expect(done).toBe(true);
    expect(today).toHaveLength(FULL_BODY.length);
    expect(allFit(today, 'dumbbells')).toEqual([]);
    expect(sets(today)).toEqual(sets(FULL_BODY));
    expect(user.workoutEquipment).toBe('dumbbells');
    // Every change is told.
    FULL_BODY.forEach((before, i) => {
      if (before.name !== today[i].name) expect(reply).toContain(`${before.name} → ${today[i].name}`);
    });
    expect(reply).toContain('sets stay the same');
    expect(ai).not.toHaveBeenCalled();
  });

  it('for today only, leaves the plan alone', async () => {
    const { today, reply } = await tell('I only have dumbbells today');
    expect(allFit(today, 'dumbbells')).toEqual([]);
    expect(user.workoutEquipment).toBeNull();
    expect(reply).toContain('today only');
  });

  it('keeps an exercise that already has logged sets, and says so', async () => {
    await start();
    session!.exercises[1].sets = [{ isCompleted: true }]; // Dumbbell Bench Press: needs a bench
    const { today, reply } = await tell('I only have dumbbells');
    expect(reply).toContain(`I left ${FULL_BODY[1].name}`);
    expect(allFit(today, 'dumbbells')).toEqual([FULL_BODY[1].name]);
  });

  it('works when it is the AI that understands it', async () => {
    const { today } = await tell('عندي دمبلز بس', { intent: 'set_equipment', equipment: 'dumbbells', reply: '' });
    expect(allFit(today, 'dumbbells')).toEqual([]);
  });
});

describe('machine taken', () => {
  beforeEach(() => trains('Legs A', 6));
  const legs = DAY_EXERCISES['Legs A'].slice(0, 5);

  it('swaps that one for one real exercise with the same sets', async () => {
    const at = legs.findIndex((e) => e.name === 'Leg Press');
    expect(at).toBeGreaterThanOrEqual(0);
    const { reply, today, done } = await tell('The leg press is taken');
    expect(done).toBe(true);
    expect(today[at].name).not.toBe('Leg Press');
    expect(names(today).filter((_, i) => i !== at)).toEqual(names(legs).filter((_, i) => i !== at));
    expect(new Set(names(today)).size).toBe(legs.length);
    expect(sets(today)).toEqual(sets(legs));
    expect(reply).toBe(`Swapped Leg Press for ${today[at].name}. Still ${legs[at].targetSets} sets.`);
    expect(ai).not.toHaveBeenCalled();
  });

  it('asks which one when it is not clear, and changes nothing', async () => {
    const { reply, today, done } = await tell('the machine is taken');
    expect(done).toBe(false);
    expect(reply).toContain('Which exercise');
    expect(today.map((e) => [e.name, e.targetSets])).toEqual(legs.map((e) => [e.name, e.targetSets]));
    expect(session).toBeNull();
  });
});

describe('no equipment', () => {
  it('leaves only body weight exercises, with the same sets', async () => {
    const { today, reply } = await tell("I don't have any equipment");
    expect(allFit(today, 'none')).toEqual([]);
    expect(sets(today)).toEqual(sets(FULL_BODY));
    expect(new Set(names(today)).size).toBe(FULL_BODY.length);
    expect(reply).toContain('no equipment');
  });

  it('later swaps stay within what the user has', async () => {
    user.workoutEquipment = 'none';
    const first = exercisesForDay('Full Body A', 'none')[0].name;
    const { today } = await tell(`swap ${first}`, { intent: 'swap_exercise', exerciseName: first, replacementExercise: 'Leg Press', reply: 'ok' });
    expect(names(today)).not.toContain(first);
    expect(allFit(today, 'none')).toEqual([]);
  });
});

describe('whatever the AI answers', () => {
  it.each(['Dumbbell equivalents', 'Goblet Squat or Leg Press', 'Something lighter'])('never saves "%s"', async (made) => {
    const from = FULL_BODY[0];
    const { today } = await tell(`replace ${from.name}`, { intent: 'swap_exercise', exerciseName: from.name, replacementExercise: made, reply: `Swapped for ${made}` });
    expect(names(today)).not.toContain(made);
    expect(names(exercises)).not.toContain(made);
    expect(today[0].targetSets).toBe(from.targetSets);

    const added = await tell(`add ${made}`, { intent: 'add_exercise', exerciseName: made, reply: 'Added!' });
    expect(added.done).toBe(false);
    expect(added.reply).not.toContain('Added');
  });

  it('does not swap a random exercise when it names none of today\'s', async () => {
    const { done, today } = await tell('swap it', { intent: 'swap_exercise', exerciseName: null, reply: 'Done!' });
    expect(done).toBe(false);
    expect(names(today)).toEqual(names(FULL_BODY));
  });

  it('tells every change of sets', async () => {
    const { reply, today } = await tell('make it 2 sets each', { intent: 'lighter_intensity', targetSets: 2, reply: 'ok' });
    expect(sets(today)).toEqual(FULL_BODY.map(() => 2));
    for (const e of FULL_BODY) if (e.targetSets !== 2) expect(reply).toContain(`${e.name}: ${e.targetSets} → 2`);
  });

  it('names the exercises it cuts', async () => {
    const { reply, today } = await tell('cut to 3 exercises', { intent: 'lighter_intensity', targetCount: 3, reply: 'ok' });
    expect(names(today)).toEqual(names(FULL_BODY.slice(0, 3)));
    for (const e of FULL_BODY.slice(3)) expect(reply).toContain(e.name);
  });
});

describe('training 1-2 times a week', () => {
  it.each([
    [2, { proposedSplitName: 'Full Body Split' }],
    [2, { proposedSplitName: 'Upper / Lower Split' }],
    [1, { proposedDays: 1 }],
    [2, { proposedDays: 2, proposedSplitName: 'Push / Pull / Legs' }],
  ])('never gets a longer plan (%i, %j)', async (days, proposed) => {
    trains('Full Body A', days);
    await tell('change my plan', { intent: 'change_plan', reply: 'ok', ...proposed });
    expect(user.workoutDays).toBe(days);
    expect(user.workoutSplitType).toBe(`full_body_${days}`);
  });

  it('sets a new user up with days and equipment', async () => {
    Object.assign(user, { workoutSplitType: null, workoutDays: null, workoutEquipment: null });
    const asked = await tell('I only have dumbbells');
    expect(asked.reply).toContain('How many days');
    db.sessionOverride.findUnique.mockResolvedValue(null as never);
    const { today, reply } = await tell('1-2 times a week', { intent: 'setup_routine', proposedDays: 2, reply: 'ok' });
    expect(user).toMatchObject({ workoutDays: 2, workoutSplitType: 'full_body_2', workoutEquipment: 'dumbbells' });
    expect(allFit(today, 'dumbbells')).toEqual([]);
    expect(reply).toContain('2 days a week');
  });

  it.each([
    ['1-2 times a week', 2], ['once a week', 1], ['twice a week', 2], ['2', 2], ['a 4 day split', 4], ['3x a week', 3],
    ['I only have 2 dumbbells', undefined], ['I hurt my back 3 days ago', undefined], ['3x12 reps', undefined], ['15 times a week', undefined],
  ])('reads days from "%s"', (message, days) => expect(readTrainingDays(message)).toBe(days));
});

it.each([
  ['I have only dumbbells at home. What can I do instead of bench press?', 'dumbbells'],
  ['I only have a pair of dumbbells', 'dumbbells'],
  ['dumbbells only', 'dumbbells'],
  ['all I have is two dumbbells', 'dumbbells'],
  ['I have no equipment', 'none'],
  ['bodyweight only please', 'none'],
  ["I'm back at the gym", 'gym'],
  ['just swap bench press for dumbbell press', undefined],
  ['only dumbbell rows today', undefined],
  ['How do I build a chest with only dumbbells?', undefined],
  ["I don't only have dumbbells", undefined],
])('reads equipment from "%s"', (message, equipment) => {
  expect(readEquipment(message)?.equipment).toBe(equipment);
});

it('tells numbers of exercises and sets apart', () => {
  expect(readExerciseCount('reduce exc to 5 only')).toBe(5);
  expect(readExerciseCount('cut to 4')).toBe(4);
  expect(readExerciseCount('make it 2 sets')).toBeNull();
  expect(readExerciseCount('make it 12 reps')).toBeNull();
});

it('only matches an exercise when there is one clear answer', () => {
  const today = [{ name: 'Leg Press', muscleGroup: 'Quads' }, { name: 'Overhead Press', muscleGroup: 'Shoulders' }, { name: 'Back Squat', muscleGroup: 'Quads' }];
  expect(matchExercise(today, 'the leg press is taken')?.name).toBe('Leg Press');
  expect(matchExercise(today, 'squats')?.name).toBe('Back Squat');
  expect(matchExercise(today, 'the press')).toBeNull();
  expect(matchExercise(today, 'shoulders')?.name).toBe('Overhead Press');
});

it('offers real alternatives that can be picked', async () => {
  exercises = [{ id: 'lp', name: 'Leg Press', muscleGroup: 'Quads' }];
  user.workoutEquipment = 'dumbbells';
  const res = { status: jest.fn().mockReturnThis(), json: jest.fn() };
  await getExerciseAlternatives({ user: { id: 'me' }, params: { id: 'lp' } } as never, res as never);
  const { data } = res.json.mock.calls[0][0];
  expect(data).toHaveLength(3);
  for (const alt of data) {
    expect(alt.id).toBeTruthy();
    expect(findListedExercise(alt.name)?.name).toBe(alt.name);
  }
  expect(allFit(data, 'dumbbells')).toEqual([]);
});

it('puts every listed exercise in the catalogue once', async () => {
  exercises = [{ id: 'mine', name: 'leg press', muscleGroup: 'Quads' }];
  await addMissingExercises();
  await addMissingExercises();
  expect(exercises).toHaveLength(EXERCISE_LIST.length);
  expect(new Set(exercises.map((e) => e.id)).size).toBe(EXERCISE_LIST.length);
});
