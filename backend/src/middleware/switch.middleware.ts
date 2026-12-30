// ============================================================
//  src/middleware/switch.middleware.ts
//  Stops requests for a part of the app that is switched off
// ============================================================

import { Request, Response, NextFunction } from "express";
import { getAppSwitches } from "../config";

/** Old app versions don't know the switches, so the server refuses as well. */
export function requireCoachOn(_req: Request, res: Response, next: NextFunction): void {
  if (getAppSwitches().coach) return next();
  res.status(503).json({
    success: false,
    code: "COACH_OFF",
    error: "The AI Coach is taking a short break. Please try again later.",
  });
}
