// Favorites, "log again" and "copy a day" only ever touch the caller's own meals
process.env.JWT_SECRET = 'test-secret';

const mealFindFirst = jest.fn();
const mealFindMany = jest.fn();
const mealCreate = jest.fn();
const mealCreateMany = jest.fn();
const foodFindMany = jest.fn();
const foodCreateMany = jest.fn();
const favFindFirst = jest.fn();
const favFindMany = jest.fn();
const favCount = jest.fn();
const favUpsert = jest.fn();
const favDeleteMany = jest.fn();

jest.mock('../services/prisma.service', () => ({
  __esModule: true,
  default: {
    mealLog: {
      findFirst: (...a: unknown[]) => mealFindFirst(...a),
      findMany: (...a: unknown[]) => mealFindMany(...a),
      create: (...a: unknown[]) => mealCreate(...a),
      createMany: (...a: unknown[]) => mealCreateMany(...a),
    },
    foodLog: {
      findMany: (...a: unknown[]) => foodFindMany(...a),
      createMany: (...a: unknown[]) => foodCreateMany(...a),
    },
    $transaction: (ops: Promise<unknown>[]) => Promise.all(ops),
    favoriteMeal: {
      findFirst: (...a: unknown[]) => favFindFirst(...a),
      findMany: (...a: unknown[]) => favFindMany(...a),
      count: (...a: unknown[]) => favCount(...a),
      upsert: (...a: unknown[]) => favUpsert(...a),
      deleteMany: (...a: unknown[]) => favDeleteMany(...a),
    },
  },
}));

import {
  addFavorite,
  copyDay,
  deleteFavorite,
  listFavorites,
  relogMeal,
} from '../controllers/meal-shortcuts.controller';

const meal = {
  mealName: 'Koshary', restaurantName: 'Manual entry', calories: 500, protein: 15,
  carbs: 90, fats: 8, ingredientsBreakdown: [], source: 'text', mealType: 'lunch',
};

function call(handler: Function, req: { body?: unknown; params?: unknown }) {
  const res: any = { status: jest.fn().mockReturnThis(), json: jest.fn() };
  return handler({ user: { id: 'u1' }, body: {}, params: {}, ...req }, res).then(() => res);
}

beforeEach(() => {
  jest.clearAllMocks();
  jest.spyOn(console, 'log').mockImplementation(() => undefined);
  favCount.mockResolvedValue(0);
  foodFindMany.mockResolvedValue([]);
  mealCreate.mockResolvedValue({ id: 'new1' });
});
afterEach(() => jest.restoreAllMocks());

describe('addFavorite', () => {
  it('copies the nutrition of one of the user\'s own meals', async () => {
    mealFindFirst.mockResolvedValue(meal);
    favUpsert.mockResolvedValue({ id: 'f1' });
    const res = await call(addFavorite, { body: { mealLogId: 'm1' } });
    expect(mealFindFirst).toHaveBeenCalledWith(expect.objectContaining({ where: { id: 'm1', userId: 'u1' } }));
    expect(favUpsert.mock.calls[0][0].create).toMatchObject({ userId: 'u1', mealName: 'Koshary', calories: 500 });
    expect(res.status).toHaveBeenCalledWith(201);
  });

  it('404s for a meal that is not the user\'s', async () => {
    mealFindFirst.mockResolvedValue(null);
    const res = await call(addFavorite, { body: { mealLogId: 'someone-else' } });
    expect(res.status).toHaveBeenCalledWith(404);
    expect(favUpsert).not.toHaveBeenCalled();
  });

  it('stops at 200 favorites', async () => {
    mealFindFirst.mockResolvedValue(meal);
    favCount.mockResolvedValue(200);
    const res = await call(addFavorite, { body: { mealLogId: 'm1' } });
    expect(res.status).toHaveBeenCalledWith(400);
    expect(favUpsert).not.toHaveBeenCalled();
  });
});

describe('listFavorites / deleteFavorite', () => {
  it('lists only the caller\'s favorites', async () => {
    favFindMany.mockResolvedValue([]);
    await call(listFavorites, {});
    expect(favFindMany.mock.calls[0][0].where).toEqual({ userId: 'u1' });
  });

  it('deletes only the caller\'s favorite', async () => {
    favDeleteMany.mockResolvedValue({ count: 0 });
    const res = await call(deleteFavorite, { params: { id: 'f9' } });
    expect(favDeleteMany).toHaveBeenCalledWith({ where: { id: 'f9', userId: 'u1' } });
    expect(res.status).toHaveBeenCalledWith(404);
  });
});

describe('relogMeal', () => {
  it('logs a past meal again, as now, with the chosen meal type', async () => {
    mealFindFirst.mockResolvedValue(meal);
    const res = await call(relogMeal, { body: { mealLogId: 'm1', mealType: 'dinner' } });
    const data = mealCreate.mock.calls[0][0].data;
    expect(data).toMatchObject({ userId: 'u1', mealName: 'Koshary', calories: 500, mealType: 'dinner' });
    expect(data.id).toBeUndefined();
    expect(res.status).toHaveBeenCalledWith(201);
  });

  it('logs a favorite', async () => {
    favFindFirst.mockResolvedValue(meal);
    await call(relogMeal, { body: { favoriteId: 'f1' } });
    expect(favFindFirst).toHaveBeenCalledWith(expect.objectContaining({ where: { id: 'f1', userId: 'u1' } }));
    expect(mealCreate).toHaveBeenCalled();
  });

  it('needs exactly one of mealLogId or favoriteId', async () => {
    expect((await call(relogMeal, { body: {} })).status).toHaveBeenCalledWith(400);
    expect((await call(relogMeal, { body: { mealLogId: 'a', favoriteId: 'b' } })).status).toHaveBeenCalledWith(400);
  });

  it('404s for a meal that is not the user\'s', async () => {
    mealFindFirst.mockResolvedValue(null);
    const res = await call(relogMeal, { body: { mealLogId: 'x' } });
    expect(res.status).toHaveBeenCalledWith(404);
    expect(mealCreate).not.toHaveBeenCalled();
  });
});

describe('copyDay', () => {
  const day = { from: '2026-12-14T00:00:00.000Z', to: '2026-12-15T00:00:00.000Z' };

  it('copies that day\'s meals for the caller, logged now', async () => {
    mealFindMany.mockResolvedValue([meal, { ...meal, mealName: 'Tea' }]);
    mealCreateMany.mockResolvedValue({ count: 2 });
    const res = await call(copyDay, { body: day });
    expect(mealFindMany.mock.calls[0][0].where).toMatchObject({
      userId: 'u1', loggedAt: { gte: new Date(day.from), lt: new Date(day.to) },
    });
    const rows = mealCreateMany.mock.calls[0][0].data;
    expect(rows).toHaveLength(2);
    expect(rows.every((r: any) => r.userId === 'u1' && r.id === undefined)).toBe(true);
    expect(res.json).toHaveBeenCalledWith(expect.objectContaining({ data: { copied: 2 } }));
  });

  it('copies nothing when the day is empty', async () => {
    mealFindMany.mockResolvedValue([]);
    const res = await call(copyDay, { body: day });
    expect(mealCreateMany.mock.calls[0][0].data).toEqual([]);
    expect(foodCreateMany.mock.calls[0][0].data).toEqual([]);
    expect(res.json).toHaveBeenCalledWith(expect.objectContaining({ data: { copied: 0 } }));
  });

  it('copies foods added from Search too', async () => {
    mealFindMany.mockResolvedValue([meal]);
    foodFindMany.mockResolvedValue([{ foodItemId: 'f1', servings: 1.5, mealType: 'dinner' }]);
    const res = await call(copyDay, { body: day });
    expect(foodFindMany.mock.calls[0][0].where).toMatchObject({ userId: 'u1' });
    expect(foodCreateMany.mock.calls[0][0].data).toEqual([
      { foodItemId: 'f1', servings: 1.5, mealType: 'dinner', userId: 'u1' },
    ]);
    expect(res.json).toHaveBeenCalledWith(expect.objectContaining({ data: { copied: 2 } }));
  });

  it.each([
    ['reversed range', { from: day.to, to: day.from }],
    ['range over 36 hours', { from: '2026-12-01T00:00:00.000Z', to: '2026-12-05T00:00:00.000Z' }],
    ['not dates', { from: 'x', to: 'y' }],
  ])('rejects a %s', async (_n, body) => {
    const res = await call(copyDay, { body });
    expect(res.status).toHaveBeenCalledWith(400);
    expect(mealFindMany).not.toHaveBeenCalled();
  });
});
