// ============================================================
//  src/controllers/creator-code.controller.ts
//  "Have a creator code?" on the Premium screen
// ============================================================

import { Request, Response } from "express";
import prisma from "../services/prisma.service";
import { normalizeCode } from "../services/creator-code.service";

// POST /creator-codes/redeem  { code }
// The price itself lives in the store's offer; this only unlocks it in the app.
export async function redeemCreatorCode(req: Request, res: Response): Promise<void> {
  const userId = req.user!.id;
  try {
    const code = normalizeCode(req.body?.code);
    const found = code ? await prisma.creatorCode.findUnique({ where: { code } }) : null;
    if (!found || !found.isActive) {
      res.status(404).json({ success: false, error: "That code isn't valid. Check the spelling and try again." });
      return;
    }

    const [user, use] = await Promise.all([
      prisma.user.findUnique({ where: { id: userId }, select: { isPremium: true } }),
      prisma.creatorCodeUse.findUnique({ where: { userId } }),
    ]);
    // Someone who already paid was not brought in by this creator.
    if (user?.isPremium || use?.paidAt) {
      res.status(409).json({ success: false, error: "Creator codes are only for people new to Premium." });
      return;
    }

    await prisma.creatorCodeUse.upsert({
      where: { userId },
      create: { userId, codeId: found.id },
      update: { codeId: found.id },
    });
    res.json({ success: true, data: { code: found.code, creatorName: found.creatorName } });
  } catch (err) {
    console.error("❌ [redeemCreatorCode]", err);
    res.status(500).json({ success: false, error: "Could not check the code. Please try again." });
  }
}
