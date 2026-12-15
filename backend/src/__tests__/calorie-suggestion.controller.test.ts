process.env.JWT_SECRET = 'test-secret';

const userFind = jest.fn();
const weightFind = jest.fn();
const mealFind = jest.fn();
const foodFind = jest.fn();

jest.mock('../services/prisma.service', () => ({
  __esModule: true,
  default: {
    user: { findUnique: (...a: unknown[]) => userFind(...a) },
    weightLog: { findMany: (...a: unknown[]) => weightFind(...a) },
    mealLog: { findMany: (...a: unknown[]) => mealFind(...a) },
    foodLog: { findMany: (...a: unknown[]) => foodFind(...a) },
  },
}));

import { getCalorieSuggestion } from '../controllers/calorie-suggestion.controller';

function call(req: object) {
  const res: any = { status: jest.fn().mockReturnThis(), json: jest.fn() };
  return getCalorieSuggestion({ user: { id: 'u1' }, ...req } as any, res).then(() => res);
}

const DAY = 86_400_000;
const t0 = new Date('2026-11-01T08:00:00Z').getTime();

beforeEach(() => {
  jest.clearAllMocks();
  userFind.mockResolvedValue({ goal: 'maintain', dailyCalorieGoal: 2200, weightKg: 80 });
});

it('is scoped to the caller and requires auth', async () => {
  const res = await call({ user: undefined });
  expect(res.status).toHaveBeenCalledWith(401);
  expect(userFind).not.toHaveBeenCalled();
});

it('adds scanned meals and food-database entries into one day total', async () => {
  weightFind.mockResolvedValue(
    Array.from({ length: 8 }, (_, i) => ({ weightKg: 80, loggedAt: new Date(t0 + i * 3 * DAY) })),
  );
  // 16 days: 1500 from a scanned meal + 2 x 500 from the food database = 2500
  mealFind.mockResolvedValue(
    Array.from({ length: 16 }, (_, i) => ({ calories: 1500, loggedAt: new Date(t0 + i * DAY) })),
  );
  foodFind.mockResolvedValue(
    Array.from({ length: 16 }, (_, i) => ({ servings: 2, foodItem: { calories: 500 }, loggedAt: new Date(t0 + i * DAY) })),
  );
  const res = await call({});
  const data = res.json.mock.calls[0][0].data;
  expect(userFind).toHaveBeenCalledWith(expect.objectContaining({ where: { id: 'u1' } }));
  expect(weightFind.mock.calls[0][0].where.userId).toBe('u1');
  expect(data.status).toBe('ready');
  expect(data.avgIntake).toBe(2500);
  expect(data.suggestedGoal).toBe(2450);
});
