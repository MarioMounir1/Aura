jest.mock("../services/prisma.service", () => ({
  __esModule: true,
  default: {
    deviceToken: { upsert: jest.fn(), deleteMany: jest.fn() },
    user: { update: jest.fn() },
  },
}));

import prisma from "../services/prisma.service";
import { registerDeviceToken, unregisterDeviceToken } from "../controllers/notification.controller";

const db = prisma as any;
const res = () => {
  const r: any = {};
  r.status = jest.fn(() => r);
  r.json = jest.fn(() => r);
  return r;
};
const req = (body: object) => ({ body, user: { id: "u1" } } as any);
const token = "a-valid-device-token";

beforeEach(() => jest.clearAllMocks());

describe("device token registration", () => {
  it.each(["+03:00", "Africa/Cairo"])("stores a usable timezone %s", async (timezone) => {
    await registerDeviceToken(req({ token, timezone }), res());
    expect(db.user.update).toHaveBeenCalledWith({ where: { id: "u1" }, data: { timezone } });
  });

  it("ignores a timezone the scheduler cannot parse", async () => {
    const r = res();
    await registerDeviceToken(req({ token, timezone: "EEST" }), r);
    expect(r.status).toHaveBeenCalledWith(200);
    expect(db.user.update).not.toHaveBeenCalled();
  });

  it("only unregisters a token owned by the caller", async () => {
    await unregisterDeviceToken(req({ token }), res());
    expect(db.deviceToken.deleteMany).toHaveBeenCalledWith({ where: { token, userId: "u1" } });
  });
});
