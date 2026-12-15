// A reset code stops working after too many wrong guesses
process.env.JWT_SECRET = 'test-secret';

type Row = { id: string; email: string; otp: string; used: boolean; attempts: number; expiresAt: Date; createdAt: Date };
const mockRows: Row[] = [];
const mockPasswordUpdate = jest.fn();

jest.mock('../services/prisma.service', () => ({
  __esModule: true,
  default: {
    user: {
      findUnique: async () => ({ id: 'u1', email: 'a@example.com' }),
      update: (...a: unknown[]) => mockPasswordUpdate(...a),
    },
    passwordResetOtp: {
      findFirst: async ({ where }: any) =>
        mockRows
          .filter((r) => r.email === where.email && r.used === where.used && r.expiresAt > where.expiresAt.gt)
          .sort((a, b) => b.createdAt.getTime() - a.createdAt.getTime())[0] ?? null,
      updateMany: async ({ where, data }: any) => {
        const hits = mockRows.filter(
          (r) => r.id === where.id && (where.attempts?.lt === undefined || r.attempts < where.attempts.lt),
        );
        hits.forEach((r) => {
          if (data.attempts?.increment) r.attempts += data.attempts.increment;
          if (data.used !== undefined) r.used = data.used;
        });
        return { count: hits.length };
      },
      update: async ({ where, data }: any) => {
        Object.assign(mockRows.find((r) => r.id === where.id)!, data);
      },
    },
  },
}));
jest.mock('../services/subscription.service', () => ({}));

import { resetPassword } from '../controllers/user.controller';

const CODE = '123456';

function guess(otp: string) {
  const res = { status: jest.fn().mockReturnThis(), json: jest.fn() };
  return resetPassword({ body: { email: 'a@example.com', otp, newPassword: 'new-password-1' } } as never, res as never).then(
    () => res,
  );
}

beforeEach(() => {
  mockRows.length = 0;
  mockRows.push({
    id: 'r1', email: 'a@example.com', otp: CODE, used: false, attempts: 0,
    expiresAt: new Date(Date.now() + 60_000), createdAt: new Date(),
  });
  mockPasswordUpdate.mockClear();
  jest.spyOn(console, 'log').mockImplementation(() => undefined);
});

afterEach(() => jest.restoreAllMocks());

describe('resetPassword attempts', () => {
  it('accepts the right code after a few wrong guesses', async () => {
    await guess('000001');
    await guess('000002');
    const res = await guess(CODE);
    expect(res.json).toHaveBeenCalledWith(expect.objectContaining({ success: true }));
    expect(mockPasswordUpdate).toHaveBeenCalled();
  });

  it('rejects even the right code after 5 wrong guesses', async () => {
    for (let i = 0; i < 5; i++) await guess(String(i).padStart(6, '0'));
    const res = await guess(CODE);
    expect(res.status).toHaveBeenCalledWith(400);
    expect(res.json).toHaveBeenCalledWith(expect.objectContaining({ code: 'INVALID_OTP' }));
    expect(mockPasswordUpdate).not.toHaveBeenCalled();
    expect(mockRows[0].used).toBe(true);
  });
});
