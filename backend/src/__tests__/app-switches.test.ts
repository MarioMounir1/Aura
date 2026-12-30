// Turning the coach, ads or the trial offer off from the server
import express from "express";
import request from "supertest";

const coachCalled = jest.fn();
jest.mock("../services/prisma.service", () => ({ __esModule: true, default: {} }));
jest.mock("../services/redis.service", () => ({ __esModule: true, default: {}, isRedisReady: () => false }));
jest.mock("../middleware/auth.middleware", () => ({
  requireAuth: (_req: unknown, _res: unknown, next: () => void) => next(),
}));
jest.mock("../controllers/coach.controller", () => {
  const answer = (_req: unknown, res: { json: (b: object) => void }) => {
    coachCalled();
    res.json({ success: true });
  };
  return { getDailyBriefingHandler: answer, getWeeklyInsightsHandler: answer };
});

import v1Router from "../routes/v1.routes";

const app = express().use(express.json()).use("/api/v1", v1Router);
const names = ["SWITCH_COACH", "SWITCH_ADS", "SWITCH_TRIAL"];
const switches = async () => (await request(app).get("/api/v1/app-switches")).body.data;

beforeEach(() => {
  jest.spyOn(console, "warn").mockImplementation(() => undefined);
  coachCalled.mockClear();
  names.forEach((n) => delete process.env[n]);
});
afterAll(() => names.forEach((n) => delete process.env[n]));

test("everything is on when nothing is set", async () => {
  expect(await switches()).toEqual({ coach: true, ads: true, trial: true });
});

test("each switch turns off only its own part", async () => {
  process.env.SWITCH_ADS = " OFF ";
  expect(await switches()).toEqual({ coach: true, ads: false, trial: true });
  process.env.SWITCH_TRIAL = "false";
  process.env.SWITCH_ADS = "on";
  expect(await switches()).toEqual({ coach: true, ads: true, trial: false });
});

test("a switched-off coach is refused by the server too, for old apps", async () => {
  expect((await request(app).get("/api/v1/coach/daily-briefing")).status).toBe(200);
  expect(coachCalled).toHaveBeenCalledTimes(1);

  process.env.SWITCH_COACH = "off";
  const answers = await Promise.all([
    request(app).post("/api/v1/workouts/session/interpret").send({ message: "hi" }),
    request(app).get("/api/v1/coach/daily-briefing"),
    request(app).get("/api/v1/coach/weekly-insights"),
  ]);
  for (const res of answers) {
    expect(res.status).toBe(503);
    expect(res.body.code).toBe("COACH_OFF");
  }
  expect(coachCalled).toHaveBeenCalledTimes(1);
});
