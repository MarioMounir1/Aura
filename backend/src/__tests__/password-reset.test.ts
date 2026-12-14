// Reset codes must never reach the logs in production
process.env.JWT_SECRET = 'test-secret';
delete process.env.SMTP_HOST;

const create = jest.fn();

jest.mock('../services/prisma.service', () => ({
  __esModule: true,
  default: {
    user: { findUnique: async () => ({ id: 'u1' }) },
    passwordResetOtp: {
      updateMany: async () => ({}),
      create: (...a: unknown[]) => create(...a),
    },
  },
}));
jest.mock('../services/subscription.service', () => ({}));

import { forgotPassword } from '../controllers/user.controller';

async function requestReset(nodeEnv: string) {
  process.env.NODE_ENV = nodeEnv;
  const output: string[] = [];
  for (const level of ['log', 'warn', 'error'] as const) {
    jest.spyOn(console, level).mockImplementation((...a) => void output.push(a.join(' ')));
  }
  const res = { status: jest.fn().mockReturnThis(), json: jest.fn() };
  await forgotPassword({ body: { email: 'a@example.com' } } as never, res as never);
  return { res, code: create.mock.calls[0][0].data.otp as string, logs: output.join('\n') };
}

afterEach(() => {
  jest.restoreAllMocks();
  create.mockClear();
  process.env.NODE_ENV = 'test';
});

describe('forgotPassword', () => {
  it('keeps the code out of production logs, even without SMTP', async () => {
    const { res, code, logs } = await requestReset('production');
    expect(code).toMatch(/^\d{6}$/);
    expect(logs).not.toContain(code);
    expect(res.json).toHaveBeenCalledWith(expect.objectContaining({ success: true }));
  });

  it('still prints the simulated email in development', async () => {
    const { code, logs } = await requestReset('development');
    expect(logs).toContain(code);
  });

  it('does not use Math.random for the code', async () => {
    const random = jest.spyOn(Math, 'random');
    await requestReset('production');
    expect(random).not.toHaveBeenCalled();
  });
});
