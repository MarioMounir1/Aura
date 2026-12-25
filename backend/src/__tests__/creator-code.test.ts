// Creator codes: who may use one, and which payments count for the creator
const mockDb = {
  creatorCode: { findUnique: jest.fn() },
  user: { findUnique: jest.fn() },
  creatorCodeUse: { findUnique: jest.fn(), upsert: jest.fn(), updateMany: jest.fn() },
};
jest.mock("../services/prisma.service", () => ({ __esModule: true, default: mockDb }));

import { redeemCreatorCode } from "../controllers/creator-code.controller";
import { isFirstPayment, normalizeCode } from "../services/creator-code.service";

async function redeem(code: unknown) {
  const res = { status: jest.fn().mockReturnThis(), json: jest.fn() };
  await redeemCreatorCode({ user: { id: "u1" }, body: { code } } as never, res as never);
  return { status: res.status.mock.calls[0]?.[0] ?? 200, body: res.json.mock.calls[0][0] };
}

beforeEach(() => {
  jest.clearAllMocks();
  mockDb.creatorCode.findUnique.mockResolvedValue({ id: "c1", code: "SARA30", creatorName: "Sara", isActive: true });
  mockDb.user.findUnique.mockResolvedValue({ isPremium: false });
  mockDb.creatorCodeUse.findUnique.mockResolvedValue(null);
});

test("a code works however it is typed, and remembers the creator", async () => {
  const { status, body } = await redeem(" sara 30");
  expect(status).toBe(200);
  expect(body.data).toEqual({ code: "SARA30", creatorName: "Sara" });
  expect(mockDb.creatorCode.findUnique).toHaveBeenCalledWith({ where: { code: "SARA30" } });
  expect(mockDb.creatorCodeUse.upsert).toHaveBeenCalledWith(
    expect.objectContaining({ create: { userId: "u1", codeId: "c1" }, update: { codeId: "c1" } })
  );
});

test("unknown, stopped and malformed codes are refused", async () => {
  mockDb.creatorCode.findUnique.mockResolvedValueOnce(null);
  expect((await redeem("NOPE")).status).toBe(404);
  mockDb.creatorCode.findUnique.mockResolvedValueOnce({ id: "c1", isActive: false });
  expect((await redeem("SARA30")).status).toBe(404);
  expect((await redeem({ not: "a string" })).status).toBe(404);
  expect(normalizeCode("ab")).toBeNull();
  expect(mockDb.creatorCodeUse.upsert).not.toHaveBeenCalled();
});

test("someone who already has or had Premium cannot be credited to a creator", async () => {
  mockDb.user.findUnique.mockResolvedValueOnce({ isPremium: true });
  expect((await redeem("SARA30")).status).toBe(409);
  mockDb.creatorCodeUse.findUnique.mockResolvedValueOnce({ paidAt: new Date() });
  expect((await redeem("SARA30")).status).toBe(409);
  expect(mockDb.creatorCodeUse.upsert).not.toHaveBeenCalled();
});

test("only the first real payment counts", () => {
  const paid = { type: "INITIAL_PURCHASE", price: 13.99, environment: "PRODUCTION" };
  expect(isFirstPayment(paid)).toBe(true);
  expect(isFirstPayment({ ...paid, type: "RENEWAL", is_trial_conversion: true })).toBe(true);
  expect(isFirstPayment({ ...paid, type: "RENEWAL", is_trial_conversion: false })).toBe(false);
  expect(isFirstPayment({ ...paid, price: 0 })).toBe(false);
  expect(isFirstPayment({ ...paid, price: null })).toBe(false);
  expect(isFirstPayment({ ...paid, environment: "SANDBOX" })).toBe(false);
  expect(isFirstPayment({ ...paid, type: "CANCELLATION" })).toBe(false);
});
