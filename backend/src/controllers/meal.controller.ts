// ============================================================
//  src/controllers/meal.controller.ts
//  Aura — Multimodal Meal Analysis endpoint
//  POST /api/v1/meals/analyze
// ============================================================

import { Request, Response } from "express";
import { z } from "zod";
import { processUpload } from "../middleware/upload.middleware";
import { analyzeMeal } from "../services/ai.service";
import { checkUsage, recordUsage, sendLimitResponse } from "../services/usage.service";
import prisma from "../services/prisma.service";
import redis, { isRedisReady } from "../services/redis.service";

const CACHE_TTL_SECONDS = 60 * 60 * 24; // 24 hours

// ── Zod Validation Schema ──────────────────────────────────

const TextAnalyzeSchema = z.object({
  restaurantName: z
    .string()
    .max(200)
    .trim()
    .optional()
    .default("Homemade"),
  mealDescription: z
    .string()
    .min(2, "Meal description is required")
    .max(1000)
    .trim(),
});

// ── Cache Key Builder ──────────────────────────────────────

function buildCacheKey(restaurantName: string, mealDescription: string): string {
  const normalized = `${restaurantName.toLowerCase().trim()}::${mealDescription.toLowerCase().trim()}`;
  return `calc:meal:${Buffer.from(normalized).toString("base64").slice(0, 80)}`;
}

// ── Main Controller ────────────────────────────────────────

/**
 * POST /api/v1/meals/analyze
 *
 * Accepts either:
 *   - multipart/form-data with an "image" file field (screenshot analysis)
 *   - application/json with { restaurantName, mealDescription } (text analysis)
 *
 * Flow:
 *   1. Parse & validate input
 *   2. Check Redis cache (text-only)
 *   3. Call Gemini multimodal AI
 *   4. Save MealLog to PostgreSQL
 *   5. Update Redis cache
 *   6. Return structured response
 */
export async function analyzeMealHandler(
  req: Request,
  res: Response
): Promise<void> {
  const userId = req.user!.id;
  const contentType = req.headers["content-type"] ?? "";
  const isMultipart = contentType.includes("multipart/form-data");

  // ── Step 1: Handle file upload if multipart ──────────────
  if (isMultipart) {
    try {
      await processUpload(req, res);
    } catch (err: unknown) {
      console.error("❌ [Meal] Upload error:", err);
      res.status(400).json({
        success: false,
        error: "Unable to upload image. Please try again with a valid photo.",
        code: "UPLOAD_ERROR",
      });
      return;
    }
  }

  // ── Step 2: Determine input mode & validate ──────────────
  const hasImage = !!req.file;

  if (!hasImage) {
    // Text mode: validate JSON body
    const parsed = TextAnalyzeSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({
        success: false,
        error: "Validation failed",
        details: parsed.error.flatten().fieldErrors,
        code: "VALIDATION_ERROR",
      });
      return;
    }
  } else {
    // Image mode: restaurantName is optional
    if (req.body.restaurantName && typeof req.body.restaurantName !== "string") {
      res.status(400).json({
        success: false,
        error: "restaurantName must be a string",
        code: "VALIDATION_ERROR",
      });
      return;
    }
  }

  const restaurantName: string = (req.body.restaurantName ?? "").trim();
  const mealDescription: string = (req.body.mealDescription ?? "").trim();

  // ── Step 3: Check Redis cache (text queries only) ────────
  const cacheKey =
    !hasImage && restaurantName && mealDescription
      ? buildCacheKey(restaurantName, mealDescription)
      : null;

  if (cacheKey && isRedisReady()) {
    try {
      const cached = await redis.get(cacheKey);
      if (cached) {
        const cachedResult = JSON.parse(cached);
        console.log(`✅ [Meal] Cache HIT: ${restaurantName} — ${mealDescription}`);

        // Still save to MealLog even for cache hits
        await logMealToDb(userId, cachedResult, "text", null, true);

        res.json({
          success: true,
          source: "cache",
          data: cachedResult,
        });
        return;
      }
    } catch (err: unknown) {
      // Cache miss or Redis error — proceed with AI call
      console.warn("⚠️  [Meal] Cache check failed:", err instanceof Error ? err.message : err);
    }
  }

  // ── Step 4: Shared daily AI-scan quota + cost cap ────────
  // (Cache hits above cost nothing and are not counted.)
  let usageDay: Date | undefined;
  try {
    const decision = await checkUsage(userId, req.user?.isPremium ?? false, "scan");
    if (!decision.allowed) {
      sendLimitResponse(res, decision, "scan");
      return;
    }
    usageDay = decision.day;
  } catch (err: unknown) {
    console.error("❌ [Meal] Quota check failed:", err);
  }

  // ── Step 4b: Call Gemini AI ──────────────────────────────
  let aiResult;
  try {
    if (hasImage) {
      const file = req.file!;
      aiResult = await analyzeMeal({
        type: "image",
        imageBuffer: file.buffer,
        mimeType: file.mimetype as "image/jpeg" | "image/png" | "image/webp",
        restaurantName: restaurantName || undefined,
      });
    } else {
      aiResult = await analyzeMeal({
        type: "text",
        restaurantName,
        mealDescription,
      });
    }
  } catch (err: unknown) {
    const msg = err instanceof Error ? err.message : "AI analysis failed";
    console.error("❌ [Meal] Gemini error:", msg);

    if (msg.includes("NO_FOOD_DETECTED")) {
      res.status(422).json({
        success: false,
        error: "No food or beverage was detected in the image. Please take a clear photo of your meal.",
        code: "NO_FOOD_DETECTED",
      });
      return;
    }

    const isQuota = msg.includes("429") || msg.toLowerCase().includes("quota") || msg.toLowerCase().includes("exceeded");
    res.status(isQuota ? 429 : 502).json({
      success: false,
      error: isQuota
        ? "Daily AI analysis limit reached. Please wait a moment and try again."
        : "Unable to analyze meal. Please check your connection or try again with a clearer description.",
      code: isQuota ? "QUOTA_EXCEEDED" : "AI_ERROR",
    });
    return;
  }

  await recordUsage(userId, hasImage ? "camera" : "text", usageDay);

  // ── Step 5: Save MealLog to PostgreSQL ───────────────────
  let mealLog;
  try {
    mealLog = await logMealToDb(userId, aiResult, hasImage ? "image" : "text", aiResult, false);
  } catch (err: unknown) {
    const msg = err instanceof Error ? err.message : "DB error";
    console.error("❌ [Meal] DB save error:", msg);
    // Don't fail the request — return AI result even if DB write fails
  }

  // ── Step 6: Update Redis cache (text only) ───────────────
  if (cacheKey && isRedisReady()) {
    try {
      await redis.setex(cacheKey, CACHE_TTL_SECONDS, JSON.stringify(aiResult));
    } catch {
      // Non-critical — cache write failure doesn't affect response
    }
  }

  console.log(
    `✅ [Meal] Analyzed (${hasImage ? "image" : "text"}): ${aiResult.mealName} — ${aiResult.calories} kcal`
  );

  res.status(201).json({
    success: true,
    source: "ai",
    data: {
      ...aiResult,
      logId: mealLog?.id,
      analyzedAt: new Date().toISOString(),
    },
  });
}

async function logMealToDb(
  userId: string,
  result: {
    mealName: string;
    restaurantName: string;
    calories: number;
    protein: number;
    carbs: number;
    fats: number;
    ingredientsBreakdown: Array<{ ingredient: string; estimatedWeightGrams: number }>;
  },
  source: "text" | "image",
  rawAiResponse: object | null,
  fromCache: boolean
) {
  return prisma.mealLog.create({
    data: {
      userId,
      restaurantName: result.restaurantName,
      mealName: result.mealName,
      calories: result.calories,
      protein: result.protein,
      carbs: result.carbs,
      fats: result.fats,
      ingredientsBreakdown: result.ingredientsBreakdown as any,
      rawAiResponse: rawAiResponse as any,
      source,
    },
    select: { id: true },
  });
}

// ── Update Meal Log ────────────────────────────────────────

const UpdateMealLogSchema = z.object({
  mealName: z.string().min(1).max(200).trim().optional(),
  calories: z.number().min(0).max(10000).optional(),
  protein:  z.number().min(0).max(1000).optional(),
  carbs:    z.number().min(0).max(1000).optional(),
  fats:     z.number().min(0).max(1000).optional(),
  mealType: z.enum(["breakfast", "lunch", "dinner", "snack"]).optional(),
});

/**
 * PUT /api/v1/meals/:id
 * Update a meal log entry (any source — manual, text, image).
 * Only the fields provided in the request body are updated.
 */
export async function updateMealLog(req: Request, res: Response): Promise<void> {
  const userId = req.user!.id;
  const { id } = req.params;

  if (!id) {
    res.status(400).json({ success: false, error: "Meal log ID is required." });
    return;
  }

  const parsed = UpdateMealLogSchema.safeParse(req.body);
  if (!parsed.success) {
    res.status(400).json({ success: false, error: "Invalid input", details: parsed.error.flatten() });
    return;
  }

  try {
    const existing = await prisma.mealLog.findUnique({
      where:  { id },
      select: { userId: true },
    });

    if (!existing) {
      res.status(404).json({ success: false, error: "Meal log not found.", code: "NOT_FOUND" });
      return;
    }

    if (existing.userId !== userId) {
      res.status(403).json({ success: false, error: "You do not have permission to edit this meal log.", code: "FORBIDDEN" });
      return;
    }

    const updated = await prisma.mealLog.update({
      where: { id },
      data:  parsed.data,
      select: {
        id:        true,
        mealName:  true,
        calories:  true,
        protein:   true,
        carbs:     true,
        fats:      true,
        source:    true,
        loggedAt:  true,
      },
    });

    console.log(`✅ [Meal] Updated log ${id}: ${updated.mealName}`);
    res.status(200).json({ success: true, data: updated });
  } catch (err: unknown) {
    const msg = err instanceof Error ? err.message : "Unknown error";
    console.error("❌ [Meal] updateMealLog error:", msg);
    res.status(500).json({ success: false, error: "Failed to update meal log.", code: "UPDATE_ERROR" });
  }
}

// ── Manual Meal Log ────────────────────────────────────────

const ManualLogSchema = z.object({
  mealName: z.string().min(1).max(200).trim().default("Custom meal"),
  calories: z.number().min(0).max(10000),
  protein: z.number().min(0).max(1000),
  carbs: z.number().min(0).max(1000),
  fats: z.number().min(0).max(1000),
  mealType: z.enum(["breakfast", "lunch", "dinner", "snack"]).optional().default("snack"),
  source: z.string().optional().default("text"),
  rawAiResponse: z.any().optional(),
});

/**
 * POST /api/v1/meals/manual
 * Log a meal with manually entered macros (no AI) or external food search result.
 */
export async function manualLogMealHandler(req: Request, res: Response): Promise<void> {
  const userId = req.user!.id;

  const parsed = ManualLogSchema.safeParse(req.body);
  if (!parsed.success) {
    res.status(400).json({ success: false, error: "Invalid input", details: parsed.error.flatten() });
    return;
  }

  const { mealName, calories, protein, carbs, fats, mealType, source, rawAiResponse } = parsed.data;

  const restaurantName = source === "food-search" ? "Food Search" : source === "image" ? "AI Scan" : "Manual entry";

  const mealLog = await prisma.mealLog.create({
    data: {
      userId,
      mealName,
      restaurantName,
      calories,
      protein,
      carbs,
      fats,
      mealType,
      ingredientsBreakdown: [],
      rawAiResponse: rawAiResponse ?? (null as any),
      source: source || "text",
    },
    select: { id: true },
  });

  console.log(`✅ [Meal] Manual log (${source}): ${mealName} — ${calories} kcal`);

  res.status(201).json({
    success: true,
    source: source || "manual",
    data: {
      logId: mealLog.id,
      mealName,
      calories,
      protein,
      carbs,
      fats,
      mealType,
      loggedAt: new Date().toISOString(),
    },
  });
}

// ── Voice Meal Logging Handler ─────────────────────────────

const VoiceLogSchema = z.object({
  transcript: z
    .string()
    .min(2, "Spoken meal description is required")
    .max(1000)
    .trim(),
  mealType: z.string().optional(),
});

/**
 * POST /api/v1/meals/voice-log
 * Accepts a spoken natural language transcript, analyzes it with Google Gemini,
 * and automatically persists the parsed multi-item meal to MealLog.
 */
export async function voiceLogMealHandler(
  req: Request,
  res: Response
): Promise<void> {
  const userId = req.user!.id;

  const parsed = VoiceLogSchema.safeParse(req.body);
  if (!parsed.success) {
    res.status(400).json({
      success: false,
      error: "Spoken transcript is required",
      details: parsed.error.flatten(),
    });
    return;
  }

  const { transcript, mealType } = parsed.data;
  const isPremium = req.user?.isPremium ?? false;

  // ── Step 0: Shared daily AI-scan quota + cost cap ────────
  let usageDay: Date | undefined;
  try {
    const decision = await checkUsage(userId, isPremium, "scan");
    if (!decision.allowed) {
      sendLimitResponse(res, decision, "scan");
      return;
    }
    usageDay = decision.day;
  } catch (err: unknown) {
    console.error("❌ [VoiceLog] Quota check failed:", err);
  }

  try {
    console.log(`🎙️ [VoiceLog] Analyzing spoken meal: "${transcript}"`);
    const aiResult = await analyzeMeal({
      type: "text",
      restaurantName: "Voice Log",
      mealDescription: transcript,
    });

    const mealLog = await prisma.mealLog.create({
      data: {
        userId,
        mealName: aiResult.mealName,
        restaurantName: "Voice Log",
        calories: aiResult.calories,
        protein: aiResult.protein,
        carbs: aiResult.carbs,
        fats: aiResult.fats,
        mealType: mealType || undefined,
        ingredientsBreakdown: aiResult.ingredientsBreakdown as any,
        rawAiResponse: { ...aiResult, transcript } as any,
        source: "voice",
      },
      select: { id: true, createdAt: true },
    });

    await recordUsage(userId, "voice", usageDay);

    console.log(`✅ [VoiceLog] Logged: "${aiResult.mealName}" (${aiResult.calories} kcal)`);

    res.status(201).json({
      success: true,
      source: "voice",
      data: {
        logId: mealLog.id,
        mealName: aiResult.mealName,
        calories: aiResult.calories,
        protein: aiResult.protein,
        carbs: aiResult.carbs,
        fats: aiResult.fats,
        mealType,
        ingredientsBreakdown: aiResult.ingredientsBreakdown,
        loggedAt: mealLog.createdAt.toISOString(),
      },
    });
  } catch (err: unknown) {
    const msg = err instanceof Error ? err.message : "Voice meal analysis failed";
    console.error("❌ [VoiceLog] Error:", msg);
    res.status(500).json({
      success: false,
      error: `Could not analyze spoken meal: ${msg}`,
      code: "VOICE_ANALYSIS_ERROR",
    });
  }
}

// ── Text Meal Estimate (no persistence) ─────────────────────

const EstimateTextSchema = z.object({
  description: z
    .string()
    .min(2, "Meal description is required")
    .max(1000)
    .trim(),
});

/**
 * POST /api/v1/meals/estimate-text
 * Accepts a typed natural-language meal description (e.g. "2 eggs, toast and a latte"),
 * analyzes it with Gemini and returns estimated calories & macros WITHOUT saving.
 * Used by the manual log sheet to auto-fill the macro fields; the user reviews
 * and saves via POST /meals/manual.
 */
export async function estimateTextMealHandler(
  req: Request,
  res: Response
): Promise<void> {
  const parsed = EstimateTextSchema.safeParse(req.body);
  if (!parsed.success) {
    res.status(400).json({
      success: false,
      error: "Meal description is required",
      details: parsed.error.flatten(),
    });
    return;
  }

  const { description } = parsed.data;
  const userId = req.user!.id;
  const isPremium = req.user?.isPremium ?? false;

  let usageDay: Date | undefined;
  try {
    const decision = await checkUsage(userId, isPremium, "scan");
    if (!decision.allowed) {
      sendLimitResponse(res, decision, "scan");
      return;
    }
    usageDay = decision.day;
  } catch (err: unknown) {
    console.error("❌ [EstimateText] Quota check failed:", err);
  }

  try {
    const aiResult = await analyzeMeal({
      type: "text",
      restaurantName: "Manual Log",
      mealDescription: description,
    });
    await recordUsage(userId, "text", usageDay);

    res.status(200).json({
      success: true,
      data: {
        mealName: aiResult.mealName,
        calories: aiResult.calories,
        protein: aiResult.protein,
        carbs: aiResult.carbs,
        fats: aiResult.fats,
        ingredientsBreakdown: aiResult.ingredientsBreakdown,
      },
    });
  } catch (err: unknown) {
    const msg = err instanceof Error ? err.message : "Meal estimation failed";
    console.error("❌ [EstimateText] Error:", msg);
    res.status(500).json({
      success: false,
      error: "Could not calculate this meal. Please try again or enter macros manually.",
      code: "TEXT_ESTIMATE_ERROR",
    });
  }
}

