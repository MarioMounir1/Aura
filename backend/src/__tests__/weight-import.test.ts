process.env.JWT_SECRET = 'test-secret';

const logFindMany = jest.fn();
const logFindFirst = jest.fn();
const logCreateMany = jest.fn();
const userUpdate = jest.fn();
const transaction = jest.fn();

jest.mock('../services/prisma.service', () => ({
  __esModule: true,
  default: {
    weightLog: {
      findMany: (...a: unknown[]) => logFindMany(...a),
      findFirst: (...a: unknown[]) => logFindFirst(...a),
      createMany: (...a: unknown[]) => logCreateMany(...a),
    },
    user: { update: (...a: unknown[]) => userUpdate(...a) },
    $transaction: (...a: unknown[]) => transaction(...a),
  },
}));
jest.mock('../services/coach.service', () => ({ generateWeightCoachNote: jest.fn() }));

import { importWeights } from '../controllers/weight.controller';

function call(body: unknown, user: object | null = { id: 'u1' }) {
  const res: any = { status: jest.fn().mockReturnThis(), json: jest.fn() };
  return importWeights({ user, body } as any, res).then(() => res);
}

const days = (n: number) => new Date(Date.now() - n * 86_400_000).toISOString();

beforeEach(() => {
  jest.clearAllMocks();
  jest.spyOn(console, 'error').mockImplementation(() => undefined);
  logFindMany.mockResolvedValue([]);
  logFindFirst.mockResolvedValue(null);
  transaction.mockResolvedValue([]);
});
afterEach(() => jest.restoreAllMocks());

it('requires auth and valid weights', async () => {
  expect((await call({ entries: [{ weightKg: 80, loggedAt: days(1) }] }, null)).status).toHaveBeenCalledWith(401);
  expect((await call({ entries: [{ weightKg: 5, loggedAt: days(1) }] })).status).toHaveBeenCalledWith(400);
  expect((await call({ entries: [] })).status).toHaveBeenCalledWith(400);
});

it('imports new weigh-ins for the caller and moves the profile weight to the newest', async () => {
  const res = await call({ entries: [{ weightKg: 81, loggedAt: days(5) }, { weightKg: 80, loggedAt: days(1) }] });
  expect(logFindMany.mock.calls[0][0].where.userId).toBe('u1');
  expect(logCreateMany.mock.calls[0][0].data).toHaveLength(2);
  expect(logCreateMany.mock.calls[0][0].data.every((d: any) => d.userId === 'u1')).toBe(true);
  expect(userUpdate).toHaveBeenCalledWith({ where: { id: 'u1' }, data: { weightKg: 80 } });
  expect(res.json).toHaveBeenCalledWith({ imported: 2 });
});

it('skips entries that already exist, so a second sync adds nothing', async () => {
  const t = days(2);
  logFindMany.mockResolvedValue([{ loggedAt: new Date(t) }]);
  const res = await call({ entries: [{ weightKg: 80, loggedAt: t }] });
  expect(res.json).toHaveBeenCalledWith({ imported: 0 });
  expect(logCreateMany).not.toHaveBeenCalled();
  expect(transaction).not.toHaveBeenCalled();
});

it('leaves the profile weight alone when an older weigh-in is imported', async () => {
  logFindFirst.mockResolvedValue({ loggedAt: new Date(days(0)) });
  await call({ entries: [{ weightKg: 85, loggedAt: days(30) }] });
  expect(logCreateMany).toHaveBeenCalled();
  expect(userUpdate).not.toHaveBeenCalled();
});

it('ignores future-dated entries', async () => {
  const future = new Date(Date.now() + 5 * 86_400_000).toISOString();
  const res = await call({ entries: [{ weightKg: 80, loggedAt: future }] });
  expect(res.json).toHaveBeenCalledWith({ imported: 0 });
});
