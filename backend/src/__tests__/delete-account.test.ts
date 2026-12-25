const deleteUser = jest.fn(async (..._a: unknown[]) => ({}));
const deleteOtps = jest.fn(async (..._a: unknown[]) => ({}));
jest.mock('../services/prisma.service', () => ({
  __esModule: true,
  default: {
    user: { delete: (...a: unknown[]) => deleteUser(...a) },
    passwordResetOtp: { deleteMany: (...a: unknown[]) => deleteOtps(...a) },
    $transaction: (ops: unknown[]) => Promise.all(ops),
  },
}));
jest.mock('../services/subscription.service', () => ({ invalidatePremiumCache: jest.fn() }));

import { deleteAccount } from '../controllers/user.controller';

it('deletes the signed-in user, whatever the body says', async () => {
  jest.spyOn(console, 'log').mockImplementation(() => undefined);
  const res = { status: jest.fn().mockReturnThis(), json: jest.fn() };
  await deleteAccount(
    { user: { id: 'me', email: 'me@example.com' }, body: { id: 'other' } } as never,
    res as never
  );
  expect(deleteUser).toHaveBeenCalledWith({ where: { id: 'me' } });
  expect(deleteOtps).toHaveBeenCalledWith({ where: { email: 'me@example.com' } });
  expect(res.json).toHaveBeenCalledWith(expect.objectContaining({ success: true }));
});
