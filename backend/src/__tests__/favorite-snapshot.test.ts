jest.mock("../services/prisma.service", () => ({
  __esModule: true,
  default: {
    mealLog: { findFirst: jest.fn() },
    favoriteMeal: { count: jest.fn(), upsert: jest.fn() },
  },
}));

import prisma from "../services/prisma.service";
import { addFavorite } from "../controllers/meal-shortcuts.controller";

const db = prisma as any;
const call = async (body: object) => {
  const res: any = {};
  res.status = jest.fn(() => res);
  res.json = jest.fn(() => res);
  await addFavorite({ body, user: { id: "u1" } } as any, res);
  return res;
};
const meal = { mealName: "Chicken Curry", calories: 750, protein: 45, carbs: 80, fats: 22 };

beforeEach(() => {
  jest.clearAllMocks();
  db.favoriteMeal.count.mockResolvedValue(0);
  db.favoriteMeal.upsert.mockResolvedValue({ id: "f1", ...meal });
});

describe("addFavorite", () => {
  it("saves the meal the app sent when its id is only local to the phone", async () => {
    db.mealLog.findFirst.mockResolvedValue(null);
    const res = await call({ mealLogId: "1797449999999", meal });
    expect(res.status).toHaveBeenCalledWith(201);
    expect(db.favoriteMeal.upsert.mock.calls[0][0].create).toMatchObject({ userId: "u1", ...meal });
  });

  it("still rejects an unknown id when no meal is sent", async () => {
    db.mealLog.findFirst.mockResolvedValue(null);
    const res = await call({ mealLogId: "nope" });
    expect(res.status).toHaveBeenCalledWith(404);
  });

  it("rejects invalid nutrition values", async () => {
    const res = await call({ mealLogId: "x", meal: { ...meal, calories: -5 } });
    expect(res.status).toHaveBeenCalledWith(400);
    expect(db.favoriteMeal.upsert).not.toHaveBeenCalled();
  });
});
