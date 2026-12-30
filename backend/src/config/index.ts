// ============================================================
//  src/config/index.ts
//  Centralized app configuration and constants
// ============================================================

export const RESTAURANT_CATEGORIES: Record<string, string> = {
  "buffalo burger": "fast-food",
  "buffalo burgers": "fast-food",
  "mcdonald's": "fast-food",
  "mcdonalds": "fast-food",
  "kfc": "fast-food",
  "hardee's": "fast-food",
  "hardees": "fast-food",
  "popeyes": "fast-food",
  "cook door": "fast-food",
  "mo'men": "fast-food",
  "gad": "fast-food",
  "burger king": "fast-food",
  "subway": "fast-food",
  "abou tarek": "koshary",
  "koshary el tahrir": "koshary",
  "kazouza": "koshary",
  "koshary": "koshary",
  "arab": "grills",
  "kababgy": "grills",
};

export const DEFAULT_RESTAURANT_CATEGORY = "restaurant";

export const BATCH_LIMITS = {
  maxItemsPerBatch: 50,
  timeoutMs: 300000,
};

export const AI_SCAN_QUOTA = {
  freeLimit: 2,
  premiumLimit: 9999,
  free: {
    camera: 2,
    gallery: 2,
    barcode: 2,
    voice: 2,
  },
  premium: {
    camera: 9999,
    gallery: 9999,
    barcode: 9999,
    voice: 9999,
  },
};

function envInt(name: string, fallback: number): number {
  const n = Number.parseInt(process.env[name] ?? "", 10);
  return Number.isFinite(n) && n >= 0 ? n : fallback;
}

/**
 * Daily AI usage limits, counted per user per *local* day (User.timezone).
 * - AI food scans (camera, gallery, voice, text estimate) share one free bucket.
 * - AI Coach messages (incl. plan swaps) have their own free bucket.
 * - dailyAiCallCap is a hard cost ceiling for EVERY user, subscribers included,
 *   across all AI calls recorded in AiUsageLog.
 * All values are overridable via env vars.
 */
export const USAGE_LIMITS = {
  freeDailyScans: envInt("FREE_DAILY_SCANS", 3),
  freeDailyCoachMessages: envInt("FREE_DAILY_COACH_MESSAGES", 3),
  dailyAiCallCap: envInt("DAILY_AI_CALL_CAP", 100),
};

/**
 * Switches that turn a part of the app off without an app update. Each is on
 * unless its env var says off, false, no or 0. The app asks for them through
 * GET /app-switches when it opens; see HOTFIX.md.
 */
const isOn = (name: string): boolean =>
  !["off", "false", "no", "0"].includes((process.env[name] ?? "").trim().toLowerCase());

export function getAppSwitches(): { coach: boolean; ads: boolean; trial: boolean } {
  return {
    coach: isOn("SWITCH_COACH"),
    ads: isOn("SWITCH_ADS"),
    trial: isOn("SWITCH_TRIAL"),
  };
}

export function getScanLimit(scanType: "camera" | "gallery" | "barcode" | "voice" | string, isPremium: boolean): number {
  const tier = isPremium ? AI_SCAN_QUOTA.premium : AI_SCAN_QUOTA.free;
  return (tier as Record<string, number>)[scanType] ?? (isPremium ? 9999 : 2);
}

export function getAiScanLimit(isPremium: boolean): number {
  return isPremium ? AI_SCAN_QUOTA.premiumLimit : AI_SCAN_QUOTA.freeLimit;
}


export function resolveGeminiModelName(modelSetting?: string): string {
  const raw = (modelSetting ?? process.env.GEMINI_MODEL ?? "gemini-3.1-flash-lite").trim();
  if (!raw) {
    return "gemini-3.1-flash-lite";
  }
  return raw.replace(/^models\//, "");
}

export const GEMINI_CONFIG = {
  get model(): string {
    return resolveGeminiModelName(process.env.GEMINI_MODEL ?? "gemini-3.1-flash-lite");
  },
  temperature: 0.1,
  topP: 0.95,
  topK: 40,
};

export const OLLAMA_CONFIG = {
  baseUrl: process.env.OLLAMA_BASE_URL ?? "http://localhost:11434",
  model: process.env.OLLAMA_MODEL ?? "llama3",
  temperature: 0.1,
};

export const MACRO_BOUNDS = {
  calories: { min: 10, max: 5000 },
  protein: { min: 0, max: 500 },
  carbs: { min: 0, max: 500 },
  fats: { min: 0, max: 500 },
};

export const CACHE_TTL_DAYS = null;

export const LOG_LEVELS = {
  development: ["query", "warn", "error"],
  production: ["error"],
};

export const ERROR_MESSAGES = {
  MISSING_RESTAURANT_NAME: "restaurantName is required and must be a non-empty string",
  MISSING_ITEM_NAME: "itemName is required and must be a non-empty string",
  EMPTY_BATCH: "items array cannot be empty",
  BATCH_TOO_LARGE: `items array cannot exceed ${BATCH_LIMITS.maxItemsPerBatch} items per batch`,
  GEMINI_PARSE_ERROR: "Gemini returned invalid JSON response",
  INVALID_MACRO_RANGE: "Invalid macro range returned (min > max)",
  DATABASE_ERROR: "Database operation failed",
};

export const SUCCESS_MESSAGES = {
  CALCULATION_COMPLETE: "Nutrition calculation complete",
  CACHE_PURGED: "Cache purged successfully",
  CACHE_RESET: "Cache reset successfully",
};

export function inferRestaurantCategory(
  restaurantName: string,
  overrideCategory?: string
): string {
  if (overrideCategory) {
    return overrideCategory.toLowerCase();
  }

  const normalized = restaurantName.toLowerCase().trim();
  return RESTAURANT_CATEGORIES[normalized] ?? DEFAULT_RESTAURANT_CATEGORY;
}
