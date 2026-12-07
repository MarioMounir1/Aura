// ============================================================
//  src/services/usage.service.ts
//  Aura — Daily AI usage limits (free tier) + per-user cost cap
//
//  Usage is stored in AiUsageLog with `date` = the user's LOCAL
//  calendar day (from User.timezone), so limits reset at the
//  user's local midnight. Enforced server-side on every AI route.
// ============================================================

import { Response } from "express";
import prisma from "./prisma.service";
import { USAGE_LIMITS } from "../config";

export type UsageKind = "scan" | "coach";

/** AiUsageLog.scanType values that count toward the free AI food-scan bucket. */
export const FOOD_SCAN_TYPES = ["camera", "gallery", "voice", "text"] as const;
export const COACH_USAGE_TYPE = "coach";

export interface UsageDecision {
  allowed: boolean;
  /** Why the request was blocked (only set when allowed === false). */
  reason?: "scan_limit" | "coach_limit" | "cost_cap";
  used: number;
  /** null = unlimited (subscriber) */
  limit: number | null;
  remaining: number | null;
  /** The user's local day, as a UTC-midnight Date (matches the @db.Date column). */
  day: Date;
}

function isValidTimeZone(tz: string): boolean {
  try {
    new Intl.DateTimeFormat("en-CA", { timeZone: tz });
    return true;
  } catch {
    return false;
  }
}

/** The user's local calendar date as a UTC-midnight Date. Falls back to UTC. */
export function localDayFor(timezone: string | null | undefined, now: Date = new Date()): Date {
  const tz = timezone && isValidTimeZone(timezone) ? timezone : "UTC";
  const ymd = new Intl.DateTimeFormat("en-CA", {
    timeZone: tz,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).format(now); // "YYYY-MM-DD"
  return new Date(`${ymd}T00:00:00.000Z`);
}

export async function getUserLocalDay(userId: string): Promise<Date> {
  const user = await prisma.user.findUnique({ where: { id: userId }, select: { timezone: true } });
  return localDayFor(user?.timezone);
}

/** Counts for the user's current local day. */
export async function getDailyUsage(userId: string, day?: Date) {
  const d = day ?? (await getUserLocalDay(userId));
  const rows = await prisma.aiUsageLog.groupBy({
    by: ["scanType"],
    where: { userId, date: d },
    _count: { id: true },
  });
  let scans = 0;
  let coach = 0;
  let total = 0;
  const byType: Record<string, number> = {};
  for (const r of rows) {
    const c = r._count.id;
    byType[r.scanType] = c;
    total += c;
    if ((FOOD_SCAN_TYPES as readonly string[]).includes(r.scanType)) scans += c;
    if (r.scanType === COACH_USAGE_TYPE) coach += c;
  }
  return { day: d, scans, coach, total, byType };
}

/**
 * Decide whether the user may make one more AI request of `kind` today.
 * Call BEFORE the AI request; call recordUsage() after it succeeds.
 */
export async function checkUsage(userId: string, isPremium: boolean, kind: UsageKind): Promise<UsageDecision> {
  const usage = await getDailyUsage(userId);
  const used = kind === "scan" ? usage.scans : usage.coach;

  if (usage.total >= USAGE_LIMITS.dailyAiCallCap) {
    return { allowed: false, reason: "cost_cap", used, limit: isPremium ? null : freeLimit(kind), remaining: 0, day: usage.day };
  }

  if (isPremium) {
    return { allowed: true, used, limit: null, remaining: null, day: usage.day };
  }

  const limit = freeLimit(kind);
  const remaining = Math.max(0, limit - used);
  if (used >= limit) {
    return { allowed: false, reason: kind === "scan" ? "scan_limit" : "coach_limit", used, limit, remaining: 0, day: usage.day };
  }
  return { allowed: true, used, limit, remaining, day: usage.day };
}

function freeLimit(kind: UsageKind): number {
  return kind === "scan" ? USAGE_LIMITS.freeDailyScans : USAGE_LIMITS.freeDailyCoachMessages;
}

/** Record one AI call against the user's local day. Never throws. */
export async function recordUsage(userId: string, scanType: string, day?: Date): Promise<void> {
  try {
    const d = day ?? (await getUserLocalDay(userId));
    await prisma.aiUsageLog.create({ data: { userId, scanType, date: d } });
  } catch (err) {
    console.warn("⚠️  [Usage] Failed to record usage:", err instanceof Error ? err.message : err);
  }
}

/**
 * Send the standard "limit reached" response.
 * Keeps the legacy status/code pairs that shipped app versions already
 * understand (402 QUOTA_EXCEEDED for scans, 403 PREMIUM_REQUIRED for coach),
 * and adds `limitType` / `limit` / `used` / `remaining` for new versions.
 */
export function sendLimitResponse(res: Response, decision: UsageDecision, kind: UsageKind): void {
  if (decision.reason === "cost_cap") {
    res.status(429).json({
      success: false,
      error: "You've reached today's AI usage limit. It resets at midnight your time.",
      code: "DAILY_AI_CAP",
      limitType: "cost_cap",
      used: decision.used,
      limit: decision.limit,
      remaining: 0,
    });
    return;
  }
  if (kind === "coach") {
    res.status(403).json({
      success: false,
      error: `You've used your ${decision.limit} free AI Coach messages for today. Upgrade to Premium for an unlimited AI coach!`,
      code: "PREMIUM_REQUIRED",
      limitType: "coach",
      used: decision.used,
      limit: decision.limit,
      remaining: 0,
    });
    return;
  }
  res.status(402).json({
    success: false,
    error: `You've used your ${decision.limit} free AI scans for today. Upgrade to Premium for unlimited scans!`,
    code: "QUOTA_EXCEEDED",
    limitType: "scan",
    used: decision.used,
    limit: decision.limit,
    remaining: 0,
  });
}
