// ============================================================
//  src/services/creator-code.service.ts
//  Codes creators share: who came from whom, and who paid
// ============================================================

import prisma from "./prisma.service";

/** "  sara 30 " and "SARA30" are the same code; null when it cannot be one. */
export function normalizeCode(input: unknown): string | null {
  if (typeof input !== "string") return null;
  const code = input.replace(/\s+/g, "").toUpperCase();
  return /^[A-Z0-9]{3,20}$/.test(code) ? code : null;
}

/** The first real money from a user: not a trial, a gift, a test or a later renewal. */
export function isFirstPayment(event: {
  type?: string;
  price?: number | null;
  environment?: string;
  is_trial_conversion?: boolean;
}): boolean {
  if (event.environment === "SANDBOX" || !(Number(event.price) > 0)) return false;
  return event.type === "INITIAL_PURCHASE" || (event.type === "RENEWAL" && event.is_trial_conversion === true);
}

/** Credits the creator whose code this user entered, if any. Safe to repeat. */
export async function markCreatorSale(userId: string): Promise<void> {
  await prisma.creatorCodeUse.updateMany({
    where: { userId, paidAt: null },
    data: { paidAt: new Date() },
  });
}
