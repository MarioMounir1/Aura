jest.mock("../middleware/upload.middleware", () => ({ processUpload: jest.fn() }));
jest.mock("../services/prisma.service", () => ({
  __esModule: true,
  default: { mealLog: { create: jest.fn() } },
}));
jest.mock("../services/ai.service", () => ({
  analyzeMeal: jest.fn(async () => ({ mealName: "Chicken Curry", calories: 685, protein: 48, carbs: 82, fats: 18 })),
}));
jest.mock("../services/usage.service", () => ({
  ...jest.requireActual("../services/usage.service"),
  checkUsage: jest.fn(async () => ({ allowed: true, remaining: null, day: new Date() })),
  recordUsage: jest.fn(),
}));

import prisma from "../services/prisma.service";
import { scanLocalHandler } from "../controllers/local-llama.controller";

const create = (prisma as any).mealLog.create as jest.Mock;
const scan = async (body: object) => {
  const res: any = {};
  res.status = jest.fn(() => res);
  res.json = jest.fn(() => res);
  await scanLocalHandler(
    { body, file: { size: 10, buffer: Buffer.from("x"), mimetype: "image/jpeg" }, user: { id: "u1", isPremium: false } } as any,
    res,
  );
  expect(res.status).toHaveBeenCalledWith(200);
  return res.json.mock.calls[0][0];
};

beforeEach(() => create.mockReset());

it("does not save the meal when the app asks to wait for Done", async () => {
  const out = await scan({ scanType: "camera", deferSave: "1" });
  expect(create).not.toHaveBeenCalled();
  expect(out.saved).toBe(false);
});

it("still saves for older app versions that don't send deferSave", async () => {
  const out = await scan({ scanType: "camera" });
  expect(create).toHaveBeenCalledTimes(1);
  expect(out.saved).toBe(true);
});
