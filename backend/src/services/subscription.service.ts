// ============================================================
//  src/services/subscription.service.ts
//  Aura — RevenueCat Subscription Verification & DB Sync
//
//  Ensures expired free trials and lapsed subscriptions are
//  revoked promptly even if a webhook is delayed or missed.
// ============================================================

import prisma from "./prisma.service";

interface CachedPremiumCheck {
  isActive: boolean;
  expiresDate: Date | null;
  checkedAt: number;
}

export interface RevenueCatCheckResult {
  verified: boolean;
  isActive: boolean;
  expiresDate: Date | null;
}

const CACHE_TTL_MS = 5 * 60 * 1000; // 5 minutes
const premiumCache = new Map<string, CachedPremiumCheck>();

/**
 * Invalidate cached RevenueCat status for a user (call after upgrades,
 * unsubscribes, or webhook updates).
 */
export function invalidatePremiumCache(userId: string): void {
  premiumCache.delete(userId);
}

/**
 * Query RevenueCat REST API for the user's current "premium" entitlement.
 * Returns `verified: false` if RevenueCat cannot be reached so transient
 * outages never falsely downgrade paying users.
 */
export async function verifyRevenueCatPremium(userId: string): Promise<RevenueCatCheckResult> {
  const secretKey = process.env.REVENUECAT_SECRET_KEY;
  if (!secretKey || secretKey === "goog_mock_key_123456") {
    return { verified: false, isActive: false, expiresDate: null };
  }

  try {
    const response = await fetch(
      `https://api.revenuecat.com/v1/subscribers/${encodeURIComponent(userId)}`,
      {
        method: "GET",
        headers: {
          Authorization: `Bearer ${secretKey}`,
          "Content-Type": "application/json",
        },
      }
    );

    if (response.status === 404) {
      // Subscriber does not exist in RevenueCat -> no active subscription
      return { verified: true, isActive: false, expiresDate: null };
    }

    if (!response.ok) {
      const errText = await response.text().catch(() => "");
      console.warn(
        `⚠️ [RevenueCat] Verification returned HTTP ${response.status} for user ${userId}: ${errText}`
      );
      return { verified: false, isActive: false, expiresDate: null };
    }

    const json = (await response.json()) as {
      subscriber?: {
        entitlements?: Record<
          string,
          {
            expires_date?: string | null;
          }
        >;
      };
    };

    const premiumEntitlement = json?.subscriber?.entitlements?.["premium"];
    if (!premiumEntitlement) {
      return { verified: true, isActive: false, expiresDate: null };
    }

    const expiresDate = premiumEntitlement.expires_date
      ? new Date(premiumEntitlement.expires_date)
      : null;

    const isActive = expiresDate ? expiresDate.getTime() > Date.now() : true;

    return { verified: true, isActive, expiresDate };
  } catch (err) {
    const msg = err instanceof Error ? err.message : String(err);
    console.warn(`⚠️ [RevenueCat] Network error verifying user ${userId}: ${msg}`);
    return { verified: false, isActive: false, expiresDate: null };
  }
}

/**
 * Verify and synchronize a user's `isPremium` flag in PostgreSQL against RevenueCat.
 *
 * - For non-premium users (when `force` is false), returns `false` immediately.
 * - For premium users, checks an in-memory 5-minute cache (and auto-invalidates
 *   immediately if the cached `expiresDate` has already passed).
 * - If RevenueCat confirms the trial or subscription has expired, immediately
 *   updates `user.isPremium = false` in PostgreSQL.
 */
export async function syncUserPremiumStatus(
  userId: string,
  currentDbIsPremium: boolean,
  options: { force?: boolean } = {}
): Promise<boolean> {
  const { force = false } = options;

  if (!currentDbIsPremium && !force) {
    return false;
  }

  const secretKey = process.env.REVENUECAT_SECRET_KEY;
  if (!secretKey || secretKey === "goog_mock_key_123456") {
    return currentDbIsPremium;
  }

  if (!force) {
    const cached = premiumCache.get(userId);
    if (cached) {
      const now = Date.now();
      const isWithinTtl = now - cached.checkedAt < CACHE_TTL_MS;
      const hasExpired =
        cached.expiresDate !== null && cached.expiresDate.getTime() <= now;

      if (isWithinTtl && !hasExpired) {
        return cached.isActive;
      }
    }
  }

  const result = await verifyRevenueCatPremium(userId);
  if (!result.verified) {
    // Keep current DB state on transient RevenueCat errors
    return currentDbIsPremium;
  }

  premiumCache.set(userId, {
    isActive: result.isActive,
    expiresDate: result.expiresDate,
    checkedAt: Date.now(),
  });

  if (result.isActive !== currentDbIsPremium) {
    try {
      await prisma.user.update({
        where: { id: userId },
        data: { isPremium: result.isActive },
      });
      console.log(
        result.isActive
          ? `✅ [RevenueCat Sync] Restored premium for user ${userId}.`
          : `⚠️ [RevenueCat Sync] Revoked expired trial/subscription for user ${userId}.`
      );
    } catch (err) {
      console.error(`❌ [RevenueCat Sync] Failed to update DB for user ${userId}:`, err);
    }
  }

  return result.isActive;
}
