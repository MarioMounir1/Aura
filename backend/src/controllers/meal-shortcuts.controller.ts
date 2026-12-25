// ============================================================
//  src/controllers/meal-shortcuts.controller.ts
//  Favorites, "log again" and "copy a day". None of these call AI,
//  so they never count against the free daily scan limit.
//  GET/POST /meals/favorites, DELETE /meals/favorites/:id
//  POST /meals/relog, POST /meals/copy-day
// ============================================================

import { Request, Response } from "express";
import { z } from "zod";
import type { Prisma } from "@prisma/client";
import prisma from "../services/prisma.service";

const MAX_FAVORITES = 200;
const MAX_COPY_RANGE_MS = 36 * 60 * 60 * 1000; // a local day is 23-25h
const MAX_COPIED_MEALS = 100;

// Fields that make up a meal's nutrition; shared by MealLog and FavoriteMeal.
const MEAL_FIELDS = {
  mealName: true,
  restaurantName: true,
  calories: true,
  protein: true,
  carbs: true,
  fats: true,
  ingredientsBreakdown: true,
  source: true,
  mealType: true,
} as const;

type MealNutrition = {
  mealName: string; restaurantName: string; calories: number; protein: number; carbs: number;
  fats: number; ingredientsBreakdown: Prisma.JsonValue; source: string; mealType: string;
};

// The column is a non-null Json, but a read value is typed as possibly null
const forWrite = (m: MealNutrition) => ({ ...m, ingredientsBreakdown: m.ingredientsBreakdown as Prisma.InputJsonValue });

const MealTypeSchema = z.enum(["breakfast", "lunch", "dinner", "snack", "other"]);

function invalid(res: Response, error: z.ZodError): void {
  res.status(400).json({ success: false, error: "Invalid input", details: error.flatten().fieldErrors });
}

function serverError(res: Response, label: string, err: unknown): void {
  console.error(`❌ [Meal] ${label} error:`, err instanceof Error ? err.message : err);
  res.status(500).json({ success: false, error: "Something went wrong. Please try again." });
}

export async function listFavorites(req: Request, res: Response): Promise<void> {
  try {
    const favorites = await prisma.favoriteMeal.findMany({
      where: { userId: req.user!.id },
      orderBy: { createdAt: "desc" },
      select: { id: true, ...MEAL_FIELDS },
    });
    res.json({ success: true, data: { favorites } });
  } catch (err) {
    serverError(res, "listFavorites", err);
  }
}

const AddFavoriteSchema = z.object({
  mealLogId: z.string().min(1),
  // What the user sees on the card. Scans edited on the phone, and meals that
  // only have a local id so far, can't be resolved from mealLogId alone.
  meal: z
    .object({
      mealName: z.string().trim().min(1).max(300),
      restaurantName: z.string().max(300).optional(),
      calories: z.number().min(0).max(20000),
      protein: z.number().min(0).max(2000),
      carbs: z.number().min(0).max(2000),
      fats: z.number().min(0).max(2000),
    })
    .optional(),
});

export async function addFavorite(req: Request, res: Response): Promise<void> {
  const userId = req.user!.id;
  const parsed = AddFavoriteSchema.safeParse(req.body);
  if (!parsed.success) return invalid(res, parsed.error);

  try {
    const stored = await prisma.mealLog.findFirst({
      where: { id: parsed.data.mealLogId, userId },
      select: MEAL_FIELDS,
    });
    const sent = parsed.data.meal;
    const meal: MealNutrition | null = sent
      ? { restaurantName: "", ingredientsBreakdown: [], source: "text", mealType: "other", ...stored, ...sent }
      : stored;
    if (!meal) {
      res.status(404).json({ success: false, error: "Meal not found.", code: "NOT_FOUND" });
      return;
    }
    if ((await prisma.favoriteMeal.count({ where: { userId } })) >= MAX_FAVORITES) {
      res.status(400).json({ success: false, error: `You can save up to ${MAX_FAVORITES} favorites.`, code: "FAVORITES_FULL" });
      return;
    }

    // One favorite per meal name: starring it again refreshes it
    const favorite = await prisma.favoriteMeal.upsert({
      where: { userId_mealName: { userId, mealName: meal.mealName } },
      create: { userId, ...forWrite(meal) },
      update: forWrite(meal),
      select: { id: true, ...MEAL_FIELDS },
    });
    res.status(201).json({ success: true, data: { favorite } });
  } catch (err) {
    serverError(res, "addFavorite", err);
  }
}

export async function deleteFavorite(req: Request, res: Response): Promise<void> {
  try {
    const { count } = await prisma.favoriteMeal.deleteMany({
      where: { id: req.params.id, userId: req.user!.id },
    });
    if (count === 0) {
      res.status(404).json({ success: false, error: "Favorite not found.", code: "NOT_FOUND" });
      return;
    }
    res.json({ success: true });
  } catch (err) {
    serverError(res, "deleteFavorite", err);
  }
}

const RelogSchema = z
  .object({
    mealLogId: z.string().min(1).optional(),
    favoriteId: z.string().min(1).optional(),
    mealType: MealTypeSchema.optional(),
  })
  .refine((v) => Boolean(v.mealLogId) !== Boolean(v.favoriteId), {
    message: "Provide exactly one of mealLogId or favoriteId",
  });

/** Log a past meal or a favorite again, as of now. */
export async function relogMeal(req: Request, res: Response): Promise<void> {
  const userId = req.user!.id;
  const parsed = RelogSchema.safeParse(req.body);
  if (!parsed.success) return invalid(res, parsed.error);
  const { mealLogId, favoriteId, mealType } = parsed.data;

  try {
    const source = mealLogId
      ? await prisma.mealLog.findFirst({ where: { id: mealLogId, userId }, select: MEAL_FIELDS })
      : await prisma.favoriteMeal.findFirst({ where: { id: favoriteId, userId }, select: MEAL_FIELDS });
    if (!source) {
      res.status(404).json({ success: false, error: "Meal not found.", code: "NOT_FOUND" });
      return;
    }

    const log = await prisma.mealLog.create({
      data: { ...forWrite(source), userId, mealType: mealType ?? source.mealType },
      select: { id: true, ...MEAL_FIELDS, loggedAt: true },
    });
    res.status(201).json({ success: true, data: { log } });
  } catch (err) {
    serverError(res, "relogMeal", err);
  }
}

const CopyDaySchema = z.object({
  from: z.coerce.date(),
  to: z.coerce.date(),
});

/**
 * Copy everything logged in [from, to) to now, foods added from Search included. The app sends the exact
 * start and end of the user's local day, so no timezone math is needed here.
 */
export async function copyDay(req: Request, res: Response): Promise<void> {
  const userId = req.user!.id;
  const parsed = CopyDaySchema.safeParse(req.body);
  if (!parsed.success) return invalid(res, parsed.error);
  const { from, to } = parsed.data;

  const span = to.getTime() - from.getTime();
  if (!(span > 0 && span <= MAX_COPY_RANGE_MS)) {
    res.status(400).json({ success: false, error: "Choose a range of one day or less." });
    return;
  }

  try {
    const thatDay = {
      where: { userId, loggedAt: { gte: from, lt: to } },
      orderBy: { loggedAt: "asc" as const },
      take: MAX_COPIED_MEALS,
    };
    const [meals, foods] = await Promise.all([
      prisma.mealLog.findMany({ ...thatDay, select: MEAL_FIELDS }),
      prisma.foodLog.findMany({ ...thatDay, select: { foodItemId: true, servings: true, mealType: true } }),
    ]);
    // Together, so a failure never leaves half a day that a retry would double.
    await prisma.$transaction([
      prisma.mealLog.createMany({ data: meals.map((m) => ({ ...forWrite(m), userId })) }),
      prisma.foodLog.createMany({ data: foods.map((f) => ({ ...f, userId })) }),
    ]);
    res.json({ success: true, data: { copied: meals.length + foods.length } });
  } catch (err) {
    serverError(res, "copyDay", err);
  }
}
