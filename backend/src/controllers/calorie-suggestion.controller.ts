// ============================================================
//  GET /api/v1/nutrition/calorie-suggestion
//  Suggests a daily calorie goal from the user's own weight trend and
//  logged intake over the last four weeks. Read-only: applying it is a
//  normal profile update, so the goal never changes without the user.
// ============================================================

import { Request, Response } from "express";
import prisma from "../services/prisma.service";
import { computeCalorieSuggestion, Goal } from "../services/calorie-trend.service";

import { addDays, localDate, startOfLocalDay } from "../services/local-day";

const WINDOW_DAYS = 28;

export async function getCalorieSuggestion(req: Request, res: Response): Promise<void> {
  try {
    const userId = req.user?.id;
    if (!userId) { res.status(401).json({ error: "Unauthorized" }); return; }

    const { timeZone } = req.user!;
    const since = startOfLocalDay(addDays(localDate(new Date(), timeZone), -WINDOW_DAYS), timeZone);

    const [user, weighIns, mealLogs, foodLogs] = await Promise.all([
      prisma.user.findUnique({
        where: { id: userId },
        select: { goal: true, dailyCalorieGoal: true, weightKg: true },
      }),
      prisma.weightLog.findMany({
        where: { userId, loggedAt: { gte: since } },
        select: { weightKg: true, loggedAt: true },
        orderBy: { loggedAt: "asc" },
      }),
      prisma.mealLog.findMany({
        where: { userId, loggedAt: { gte: since } },
        select: { calories: true, loggedAt: true },
      }),
      prisma.foodLog.findMany({
        where: { userId, loggedAt: { gte: since } },
        select: { servings: true, loggedAt: true, foodItem: { select: { calories: true } } },
      }),
    ]);

    if (!user) { res.status(404).json({ error: "User not found" }); return; }

    const perDay = new Map<string, number>();
    const add = (when: Date, kcal: number) => {
      const key = localDate(when, timeZone);
      perDay.set(key, (perDay.get(key) ?? 0) + kcal);
    };
    mealLogs.forEach((m) => add(m.loggedAt, m.calories));
    foodLogs.forEach((f) => add(f.loggedAt, f.foodItem.calories * f.servings));

    const latestWeight = weighIns.length > 0 ? weighIns[weighIns.length - 1].weightKg : user.weightKg;

    const result = computeCalorieSuggestion({
      weighIns: weighIns.map((w) => ({ date: w.loggedAt, weightKg: w.weightKg })),
      dailyCalories: [...perDay.values()],
      goal: (user.goal as Goal) ?? "maintain",
      currentGoal: user.dailyCalorieGoal,
      weightKg: latestWeight ?? 70,
    });

    res.json({ success: true, data: result });
  } catch (err) {
    console.error("[CalorieSuggestion] failed:", err);
    res.status(500).json({ error: "Could not compute a calorie suggestion" });
  }
}
