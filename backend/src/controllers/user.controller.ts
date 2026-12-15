// ============================================================
//  src/controllers/user.controller.ts
//  Aura — User Auth & Profile endpoints
//  POST /api/v1/auth/register
//  POST /api/v1/auth/login
//  GET  /api/v1/users/me
//  PUT  /api/v1/users/me/goals
// ============================================================

import { Request, Response } from "express";
import { randomInt } from "crypto";
import bcrypt from "bcryptjs";
import { z } from "zod";
import jwt from "jsonwebtoken";
import prisma from "../services/prisma.service";
import { generateToken } from "../middleware/auth.middleware";
import { sendPasswordResetEmail } from "../services/email.service";
import {
  invalidatePremiumCache,
  syncUserPremiumStatus,
} from "../services/subscription.service";

// ── User Controller ──────────────────────────────────────────

const MAX_OTP_ATTEMPTS = 5;

export async function upgradeUser(req: Request, res: Response): Promise<void> {
  const userId = req.user!.id;
  const isProduction = process.env.NODE_ENV === "production";
  const secretKey = process.env.REVENUECAT_SECRET_KEY;

  try {
    // Development fallback for local simulation (strictly forbidden in production)
    if (!isProduction && (!secretKey || secretKey === "goog_mock_key_123456")) {
      console.log(`ℹ️ [User] Mock upgrade allowed in development/test for user: ${userId}`);
      const updated = await prisma.user.update({
        where: { id: userId },
        data: { isPremium: true },
      });
      res.json({
        success: true,
        data: { user: userPublicProfile(updated) },
      });
      return;
    }

    if (!secretKey) {
      console.error("❌ [RevenueCat] REVENUECAT_SECRET_KEY is not configured.");
      res.status(500).json({ success: false, error: "Payment verification service is not configured." });
      return;
    }

    // Server-to-server call to RevenueCat to check subscriber data
    const response = await fetch(`https://api.revenuecat.com/v1/subscribers/${userId}`, {
      method: "GET",
      headers: {
        Authorization: `Bearer ${secretKey}`,
        "Content-Type": "application/json",
      },
    });

    if (!response.ok) {
      const errText = await response.text();
      console.error(`❌ [RevenueCat] API Error: ${response.status} - ${errText}`);
      res.status(400).json({ success: false, error: "Failed to verify subscription with RevenueCat." });
      return;
    }

    const json = await response.json() as any;
    const subscriber = json?.subscriber;
    const entitlements = subscriber?.entitlements || {};
    
    // Check if the "premium" entitlement is active
    const premiumEntitlement = entitlements["premium"];
    const isActive = premiumEntitlement
      ? premiumEntitlement.expires_date
        ? new Date(premiumEntitlement.expires_date) > new Date()
        : true
      : false;

    if (!isActive) {
      console.warn(`⚠️ [RevenueCat] User ${userId} requested premium upgrade, but entitlement is inactive.`);
      // Sync status back to false in DB just in case
      await prisma.user.update({
        where: { id: userId },
        data: { isPremium: false },
      });
      invalidatePremiumCache(userId);
      res.status(403).json({ success: false, error: "No active premium subscription found." });
      return;
    }

    const updated = await prisma.user.update({
      where: { id: userId },
      data: { isPremium: true },
    });
    invalidatePremiumCache(userId);
    res.json({
      success: true,
      data: { user: userPublicProfile(updated) },
    });
  } catch (err) {
    console.error("❌ [Workout] upgradeUser verification error:", err);
    res.status(500).json({ success: false, error: "Upgrade verification failed." });
  }
}

export async function unsubscribeUser(req: Request, res: Response): Promise<void> {
  const userId = req.user!.id;
  try {
    const updated = await prisma.user.update({
      where: { id: userId },
      data: { isPremium: false },
    });
    invalidatePremiumCache(userId);
    res.json({
      success: true,
      data: { user: userPublicProfile(updated) },
    });
  } catch (err) {
    console.error("❌ [User] unsubscribeUser error:", err);
    res.status(500).json({ success: false, error: "Failed to remove premium membership." });
  }
}

export async function syncSubscription(req: Request, res: Response): Promise<void> {
  const userId = req.user!.id;
  try {
    const user = await prisma.user.findUnique({
      where: { id: userId },
      select: {
        id: true,
        name: true,
        email: true,
        dailyCalorieGoal: true,
        proteinGoal: true,
        carbsGoal: true,
        fatsGoal: true,
        isPremium: true,
        createdAt: true,
        age: true,
        weightKg: true,
        heightCm: true,
        targetWeightKg: true,
        gender: true,
        activityLevel: true,
        goal: true,
        language: true,
      },
    });

    if (!user) {
      res.status(404).json({ success: false, error: "User not found." });
      return;
    }

    const isPremium = await syncUserPremiumStatus(user.id, user.isPremium, { force: true });
    res.json({
      success: true,
      data: {
        isPremium,
        user: userPublicProfile({ ...user, isPremium }),
      },
    });
  } catch (err) {
    console.error("❌ [User] syncSubscription error:", err);
    res.status(500).json({ success: false, error: "Failed to synchronize subscription status." });
  }
}

// ── Zod Validation Schemas ─────────────────────────────────

const RegisterSchema = z.object({
  name: z.string().min(2, "Name must be at least 2 characters").max(100),
  email: z.string().email("Invalid email address").toLowerCase(),
  password: z
    .string()
    .min(6, "Password must be at least 6 characters")
    .max(128),
  dailyCalorieGoal: z.number().int().min(500).max(10000).optional(),
});

const LoginSchema = z.object({
  email: z.string().email("Invalid email address").toLowerCase(),
  password: z.string().min(1, "Password is required"),
});

const UpdateGoalsSchema = z.object({
  dailyCalorieGoal: z.number().int().min(500).max(10000).optional(),
  proteinGoal: z.number().int().min(0).max(1000).optional(),
  carbsGoal: z.number().int().min(0).max(2000).optional(),
  fatsGoal: z.number().int().min(0).max(500).optional(),
});

const ForgotPasswordSchema = z.object({
  email: z.string().email("Invalid email address").toLowerCase(),
});

const ResetPasswordSchema = z.object({
  email: z.string().email("Invalid email address").toLowerCase(),
  otp: z.string().length(6, "OTP must be 6 digits"),
  newPassword: z.string().min(6, "Password must be at least 6 characters").max(128),
});

// ── Helper ─────────────────────────────────────────────────

function userPublicProfile(user: {
  id: string;
  name: string;
  email: string;
  dailyCalorieGoal: number;
  proteinGoal: number;
  carbsGoal: number;
  fatsGoal: number;
  isPremium: boolean;
  createdAt: Date;
  age?: number | null;
  weightKg?: number | null;
  heightCm?: number | null;
  targetWeightKg?: number | null;
  gender?: string | null;
  activityLevel?: string | null;
  goal?: string | null;
  language?: string | null;
}) {
  return {
    id: user.id,
    name: user.name,
    email: user.email,
    isPremium: user.isPremium,
    age: user.age,
    weightKg: user.weightKg,
    heightCm: user.heightCm,
    targetWeightKg: user.targetWeightKg,
    gender: user.gender,
    activityLevel: user.activityLevel,
    goal: user.goal,
    language: user.language,
    dailyCalorieGoal: user.dailyCalorieGoal,
    proteinGoal: user.proteinGoal,
    carbsGoal: user.carbsGoal,
    fatsGoal: user.fatsGoal,
    goals: {
      dailyCalories: user.dailyCalorieGoal,
      protein: user.proteinGoal,
      carbs: user.carbsGoal,
      fats: user.fatsGoal,
    },
    createdAt: user.createdAt,
  };
}

// ── Controllers ────────────────────────────────────────────

export async function register(req: Request, res: Response): Promise<void> {
  const parsed = RegisterSchema.safeParse(req.body);
  if (!parsed.success) {
    res.status(400).json({
      success: false,
      error: "Validation failed",
      details: parsed.error.flatten().fieldErrors,
    });
    return;
  }

  const { name, email, password, dailyCalorieGoal } = parsed.data;

  try {
    const existing = await prisma.user.findUnique({ where: { email } });
    if (existing) {
      res.status(409).json({
        success: false,
        error: "An account with this email already exists.",
        code: "EMAIL_TAKEN",
      });
      return;
    }

    const SALT_ROUNDS = 10;
    const passwordHash = await bcrypt.hash(password, SALT_ROUNDS);

    const user = await prisma.user.create({
      data: {
        name,
        email,
        passwordHash,
        dailyCalorieGoal: dailyCalorieGoal ?? 2000,
      },
      select: {
        id: true,
        name: true,
        email: true,
        dailyCalorieGoal: true,
        proteinGoal: true,
        carbsGoal: true,
        fatsGoal: true,
        isPremium: true,
        createdAt: true,
      },
    });

    const token = generateToken(user.id, user.email);

    console.log(`✅ [Auth] New user registered: ${email}`);
    res.status(201).json({
      success: true,
      data: {
        user: userPublicProfile(user),
        token,
      },
    });
  } catch (err: unknown) {
    const msg = err instanceof Error ? err.message : "Unknown error";
    console.error("❌ [Auth] Register error:", err);
    res.status(500).json({
      success: false,
      error: `Failed to create account: ${msg}`,
      code: "REGISTER_ERROR",
    });
  }
}

export async function login(req: Request, res: Response): Promise<void> {
  const parsed = LoginSchema.safeParse(req.body);
  if (!parsed.success) {
    res.status(400).json({
      success: false,
      error: "Validation failed",
      details: parsed.error.flatten().fieldErrors,
    });
    return;
  }

  const { email, password } = parsed.data;

  try {
    const user = await prisma.user.findUnique({
      where: { email },
      select: {
        id: true,
        name: true,
        email: true,
        passwordHash: true,
        isActive: true,
        dailyCalorieGoal: true,
        proteinGoal: true,
        carbsGoal: true,
        fatsGoal: true,
        isPremium: true,
        createdAt: true,
        age: true,
        weightKg: true,
        heightCm: true,
        targetWeightKg: true,
        gender: true,
        activityLevel: true,
        goal: true,
        language: true,
      },
    });

    if (!user || !user.isActive) {
      res.status(401).json({
        success: false,
        error: "Invalid email or password.",
        code: "INVALID_CREDENTIALS",
      });
      return;
    }

    if (!user.passwordHash) {
      res.status(401).json({
        success: false,
        error: "This account is configured for social sign-in. Please log in with Google or Apple.",
        code: "SOCIAL_ONLY_ACCOUNT",
      });
      return;
    }

    const isPasswordValid = await bcrypt.compare(password, user.passwordHash);
    if (!isPasswordValid) {
      res.status(401).json({
        success: false,
        error: "Invalid email or password.",
        code: "INVALID_CREDENTIALS",
      });
      return;
    }

    const liveIsPremium = user.isPremium
      ? await syncUserPremiumStatus(user.id, user.isPremium, { force: true })
      : false;
    const token = generateToken(user.id, user.email);

    console.log(`✅ [Auth] User logged in: ${email}`);
    res.json({
      success: true,
      data: {
        user: userPublicProfile({ ...user, isPremium: liveIsPremium }),
        token,
      },
    });
  } catch (err: unknown) {
    const msg = err instanceof Error ? err.message : "Unknown error";
    console.error("❌ [Auth] Login error:", msg);
    res.status(500).json({
      success: false,
      error: "Login service temporarily unavailable.",
      code: "LOGIN_ERROR",
    });
  }
}

export async function forgotPassword(req: Request, res: Response): Promise<void> {
  const parsed = ForgotPasswordSchema.safeParse(req.body);
  if (!parsed.success) {
    res.status(400).json({
      success: false,
      error: "Validation failed",
      details: parsed.error.flatten().fieldErrors,
    });
    return;
  }

  const { email } = parsed.data;

  try {
    const user = await prisma.user.findUnique({ where: { email } });
    if (!user) {
      // Return success to avoid email enumeration
      res.json({
        success: true,
        message: "If an account with that email exists, a verification code has been sent.",
      });
      return;
    }

    // Invalidate old active OTPs for this email
    await prisma.passwordResetOtp.updateMany({
      where: { email, used: false },
      data: { used: true },
    });

    // Generate random 6-digit OTP
    const otp = randomInt(100000, 1000000).toString();
    const expiresAt = new Date(Date.now() + 15 * 60 * 1000); // 15 minutes

    await prisma.passwordResetOtp.create({
      data: {
        email,
        otp,
        expiresAt,
      },
    });

    // Send email via email service
    await sendPasswordResetEmail(email, otp);

    res.json({
      success: true,
      message: "If an account with that email exists, a verification code has been sent.",
    });
  } catch (err: unknown) {
    const msg = err instanceof Error ? err.message : "Unknown error";
    console.error("❌ [Auth] forgotPassword error:", msg);
    res.status(500).json({
      success: false,
      error: "Failed to process password reset request.",
      code: "FORGOT_PASSWORD_ERROR",
    });
  }
}

export async function resetPassword(req: Request, res: Response): Promise<void> {
  const parsed = ResetPasswordSchema.safeParse(req.body);
  if (!parsed.success) {
    res.status(400).json({
      success: false,
      error: "Validation failed",
      details: parsed.error.flatten().fieldErrors,
    });
    return;
  }

  const { email, otp, newPassword } = parsed.data;

  try {
    const activeOtp = await prisma.passwordResetOtp.findFirst({
      where: { email, used: false, expiresAt: { gt: new Date() } },
      orderBy: { createdAt: "desc" },
    });

    // Every guess counts, right or wrong, so a code can't be brute-forced
    let validOtp = null;
    if (activeOtp) {
      const counted = await prisma.passwordResetOtp.updateMany({
        where: { id: activeOtp.id, attempts: { lt: MAX_OTP_ATTEMPTS } },
        data: { attempts: { increment: 1 } },
      });
      if (counted.count === 0) {
        await prisma.passwordResetOtp.updateMany({ where: { id: activeOtp.id }, data: { used: true } });
      } else if (activeOtp.otp === otp) {
        validOtp = activeOtp;
      }
    }

    if (!validOtp) {
      res.status(400).json({
        success: false,
        error: "Invalid or expired verification code.",
        code: "INVALID_OTP",
      });
      return;
    }

    const user = await prisma.user.findUnique({ where: { email } });
    if (!user) {
      res.status(404).json({
        success: false,
        error: "User account not found.",
        code: "USER_NOT_FOUND",
      });
      return;
    }

    // Hash new password
    const SALT_ROUNDS = 10;
    const passwordHash = await bcrypt.hash(newPassword, SALT_ROUNDS);

    // Update password
    await prisma.user.update({
      where: { id: user.id },
      data: { passwordHash },
    });

    // Mark OTP as used
    await prisma.passwordResetOtp.update({
      where: { id: validOtp.id },
      data: { used: true },
    });

    console.log(`✅ [Auth] Successfully reset password for user: ${email}`);

    res.json({
      success: true,
      message: "Password has been successfully reset. You can now log in.",
    });
  } catch (err: unknown) {
    const msg = err instanceof Error ? err.message : "Unknown error";
    console.error("❌ [Auth] resetPassword error:", msg);
    res.status(500).json({
      success: false,
      error: "Failed to reset password.",
      code: "RESET_PASSWORD_ERROR",
    });
  }
}

export async function getMe(req: Request, res: Response): Promise<void> {
  const userId = req.user!.id;

  try {
    // Get user + today's meal logs for daily summary
    const today = new Date();
    today.setHours(0, 0, 0, 0);
    const tomorrow = new Date(today);
    tomorrow.setDate(tomorrow.getDate() + 1);

    const [user, todayLogs] = await Promise.all([
      prisma.user.findUnique({
        where: { id: userId },
        select: {
          id: true,
          name: true,
          email: true,
          dailyCalorieGoal: true,
          proteinGoal: true,
          carbsGoal: true,
          fatsGoal: true,
          isPremium: true,
          createdAt: true,
          age: true,
          weightKg: true,
          heightCm: true,
          targetWeightKg: true,
          gender: true,
          activityLevel: true,
          goal: true,
          language: true,
        },
      }),
      prisma.mealLog.findMany({
        where: {
          userId,
          createdAt: { gte: today, lt: tomorrow },
        },
        select: { calories: true, protein: true, carbs: true, fats: true },
      }),
    ]);

    if (!user) {
      res.status(404).json({ success: false, error: "User not found." });
      return;
    }

    const liveIsPremium = user.isPremium
      ? await syncUserPremiumStatus(user.id, user.isPremium, { force: true })
      : false;

    const todayTotals = todayLogs.reduce(
      (acc, log) => ({
        calories: acc.calories + log.calories,
        protein: acc.protein + log.protein,
        carbs: acc.carbs + log.carbs,
        fats: acc.fats + log.fats,
      }),
      { calories: 0, protein: 0, carbs: 0, fats: 0 }
    );

    res.json({
      success: true,
      data: {
        user: userPublicProfile({ ...user, isPremium: liveIsPremium }),
        todaySummary: {
          consumed: todayTotals,
          remaining: {
            calories: Math.max(0, user.dailyCalorieGoal - todayTotals.calories),
            protein: Math.max(0, user.proteinGoal - todayTotals.protein),
            carbs: Math.max(0, user.carbsGoal - todayTotals.carbs),
            fats: Math.max(0, user.fatsGoal - todayTotals.fats),
          },
          mealsLogged: todayLogs.length,
        },
      },
    });
  } catch (err: unknown) {
    const msg = err instanceof Error ? err.message : "Unknown error";
    console.error("❌ [User] getMe error:", msg);
    res.status(500).json({ success: false, error: "Failed to load profile." });
  }
}

export async function updateGoals(req: Request, res: Response): Promise<void> {
  const userId = req.user!.id;

  const parsed = UpdateGoalsSchema.safeParse(req.body);
  if (!parsed.success) {
    res.status(400).json({
      success: false,
      error: "Validation failed",
      details: parsed.error.flatten().fieldErrors,
    });
    return;
  }

  if (Object.keys(parsed.data).length === 0) {
    res.status(400).json({
      success: false,
      error: "No goals provided to update.",
    });
    return;
  }

  try {
    const updated = await prisma.user.update({
      where: { id: userId },
      data: parsed.data,
      select: {
        id: true,
        name: true,
        email: true,
        dailyCalorieGoal: true,
        proteinGoal: true,
        carbsGoal: true,
        fatsGoal: true,
        isPremium: true,
        createdAt: true,
      },
    });

    res.json({
      success: true,
      data: { user: userPublicProfile(updated) },
    });
  } catch (err: unknown) {
    const msg = err instanceof Error ? err.message : "Unknown error";
    console.error("❌ [User] updateGoals error:", msg);
    res.status(500).json({ success: false, error: "Failed to update goals." });
  }
}

// ── Social Auth Controllers ────────────────────────────────

const GoogleLoginSchema = z.object({
  idToken: z.string().optional(),
  email: z.string().email("Invalid email address").toLowerCase(),
  name: z.string().optional(),
  googleId: z.string().min(1, "Google ID is required"),
});

const AppleLoginSchema = z.object({
  identityToken: z.string().optional(),
  email: z.string().email("Invalid email address").toLowerCase(),
  name: z.string().min(2, "Name must be at least 2 characters").max(100),
  appleId: z.string().min(1, "Apple ID is required"),
});

export async function googleLogin(req: Request, res: Response): Promise<void> {
  const parsed = GoogleLoginSchema.safeParse(req.body);
  if (!parsed.success) {
    res.status(400).json({
      success: false,
      error: "Validation failed",
      details: parsed.error.flatten().fieldErrors,
    });
    return;
  }

  const { idToken, email, name, googleId } = parsed.data;
  let verifiedEmail = email;
  let verifiedGoogleId = googleId;

  if (idToken) {
    try {
      const response = await fetch(`https://oauth2.googleapis.com/tokeninfo?id_token=${idToken}`);
      if (response.ok) {
        const ticket = (await response.json()) as any;
        if (ticket.email) {
          verifiedEmail = ticket.email.toLowerCase();
        }
        if (ticket.sub) {
          verifiedGoogleId = ticket.sub;
        }
      } else {
        console.warn("⚠️ [Auth] Google Token verification returned status:", response.status);
      }
    } catch (err) {
      console.error("❌ [Auth] Google token verification error:", err);
    }
  }

  try {
    let user = await prisma.user.findUnique({
      where: { googleId: verifiedGoogleId },
    });

    if (!user) {
      user = await prisma.user.findUnique({
        where: { email: verifiedEmail },
      });

      if (user) {
        user = await prisma.user.update({
          where: { id: user.id },
          data: { googleId: verifiedGoogleId },
        });
        console.log(`🔗 [Auth] Linked Google account to existing user: ${verifiedEmail}`);
      } else {
        const displayName = (name && name.trim().length > 0) ? name : verifiedEmail.split('@')[0];
        user = await prisma.user.create({
          data: {
            name: displayName,
            email: verifiedEmail,
            googleId: verifiedGoogleId,
            dailyCalorieGoal: 2000,
          },
        });
        console.log(`✅ [Auth] Created new user via Google: ${verifiedEmail}`);
      }
    }

    if (!user.isActive) {
      res.status(401).json({
        success: false,
        error: "This account has been deactivated.",
        code: "USER_DEACTIVATED",
      });
      return;
    }

    const liveIsPremium = user.isPremium
      ? await syncUserPremiumStatus(user.id, user.isPremium, { force: true })
      : false;
    const token = generateToken(user.id, user.email);

    res.json({
      success: true,
      data: {
        user: userPublicProfile({ ...user, isPremium: liveIsPremium }),
        token,
      },
    });
  } catch (err: unknown) {
    const msg = err instanceof Error ? err.message : "Unknown error";
    console.error("❌ [Auth] Google login error:", err);
    res.status(500).json({
      success: false,
      error: `Google login failed: ${msg}`,
      code: "GOOGLE_LOGIN_ERROR",
    });
  }
}

export async function appleLogin(req: Request, res: Response): Promise<void> {
  const parsed = AppleLoginSchema.safeParse(req.body);
  if (!parsed.success) {
    res.status(400).json({
      success: false,
      error: "Validation failed",
      details: parsed.error.flatten().fieldErrors,
    });
    return;
  }

  const { identityToken, email, name, appleId } = parsed.data;
  let verifiedEmail = email;
  let verifiedAppleId = appleId;

  if (identityToken) {
    try {
      const decoded = jwt.decode(identityToken) as any;
      if (decoded) {
        if (decoded.email) {
          verifiedEmail = decoded.email.toLowerCase();
        }
        if (decoded.sub) {
          verifiedAppleId = decoded.sub;
        }
      }
    } catch (err) {
      console.error("❌ [Auth] Apple token decoding failed:", err);
    }
  }

  try {
    let user = await prisma.user.findUnique({
      where: { appleId: verifiedAppleId },
    });

    if (!user) {
      user = await prisma.user.findUnique({
        where: { email: verifiedEmail },
      });

      if (user) {
        user = await prisma.user.update({
          where: { id: user.id },
          data: { appleId: verifiedAppleId },
        });
        console.log(`🔗 [Auth] Linked Apple account to existing user: ${verifiedEmail}`);
      } else {
        user = await prisma.user.create({
          data: {
            name,
            email: verifiedEmail,
            appleId: verifiedAppleId,
            dailyCalorieGoal: 2000,
          },
        });
        console.log(`✅ [Auth] Created new user via Apple: ${verifiedEmail}`);
      }
    }

    if (!user.isActive) {
      res.status(401).json({
        success: false,
        error: "This account has been deactivated.",
        code: "USER_DEACTIVATED",
      });
      return;
    }

    const liveIsPremium = user.isPremium
      ? await syncUserPremiumStatus(user.id, user.isPremium, { force: true })
      : false;
    const token = generateToken(user.id, user.email);

    res.json({
      success: true,
      data: {
        user: userPublicProfile({ ...user, isPremium: liveIsPremium }),
        token,
      },
    });
  } catch (err: unknown) {
    const msg = err instanceof Error ? err.message : "Unknown error";
    console.error("❌ [Auth] Apple login error:", msg);
    res.status(500).json({
      success: false,
      error: "Apple login service temporarily unavailable.",
      code: "APPLE_LOGIN_ERROR",
    });
  }
}

// ── RevenueCat Webhook ─────────────────────────────────────
export async function revenueCatWebhook(req: Request, res: Response): Promise<void> {
  const webhookSecret = process.env.REVENUECAT_WEBHOOK_SECRET;
  const authHeader = req.headers.authorization;

  // Authorization token verification (must be set and match in production)
  if (!webhookSecret || authHeader !== `Bearer ${webhookSecret}`) {
    console.warn("⚠️ [RevenueCat Webhook] Rejected unauthorized request: invalid or missing webhook secret.");
    res.status(401).json({ success: false, error: "Unauthorized webhook caller." });
    return;
  }

  const event = req.body?.event;
  if (!event) {
    res.status(400).json({ success: false, error: "Missing event payload." });
    return;
  }

  const type = event.type;
  const entitlementId = event.entitlement_id;
  const entitlementIds = Array.isArray(event.entitlement_ids) ? event.entitlement_ids : [];

  // Verify this event pertains to our "premium" entitlement
  const hasPremiumEntitlement = entitlementId === "premium" || entitlementIds.includes("premium");
  if (!hasPremiumEntitlement) {
    res.json({ success: true, message: "Ignored: Event not related to premium entitlement." });
    return;
  }

  // Resolve Aura user ID across app_user_id, original_app_user_id, and aliases
  const candidateIds = Array.from(
    new Set(
      [
        event.app_user_id,
        event.original_app_user_id,
        ...(Array.isArray(event.aliases) ? event.aliases : []),
      ].filter((id): id is string => typeof id === "string" && id.trim().length > 0 && !id.startsWith("$RCAnonymousID:"))
    )
  );

  if (candidateIds.length === 0) {
    console.warn(`⚠️ [RevenueCat Webhook] No valid Aura user ID in ${type} event.`);
    res.json({ success: true, message: "Ignored: Anonymous RevenueCat user." });
    return;
  }

  try {
    const targetUser = await prisma.user.findFirst({
      where: { id: { in: candidateIds } },
      select: { id: true },
    });

    if (!targetUser) {
      console.warn(`⚠️ [RevenueCat Webhook] User not found for IDs [${candidateIds.join(", ")}] on ${type}.`);
      res.json({ success: true, message: "Ignored: User not found." });
      return;
    }

    const expirationAtMs = event.expiration_at_ms ? Number(event.expiration_at_ms) : null;
    const isAlreadyExpired = expirationAtMs !== null && !Number.isNaN(expirationAtMs) && expirationAtMs <= Date.now();

    switch (type) {
      case "INITIAL_PURCHASE":
      case "RENEWAL":
      case "UNCANCELLATION":
      case "NON_RENEWING_PURCHASE":
      case "SUBSCRIPTION_EXTENDED":
      case "TEMPORARY_ENTITLEMENT_GRANT":
        await prisma.user.update({
          where: { id: targetUser.id },
          data: { isPremium: !isAlreadyExpired },
        });
        invalidatePremiumCache(targetUser.id);
        console.log(`✅ [RevenueCat Webhook] Set user ${targetUser.id} isPremium=${!isAlreadyExpired} via ${type}.`);
        break;

      case "EXPIRATION":
      case "REVOCATION":
      case "SUBSCRIPTION_PAUSED":
        await prisma.user.update({
          where: { id: targetUser.id },
          data: { isPremium: false },
        });
        invalidatePremiumCache(targetUser.id);
        console.log(`⚠️ [RevenueCat Webhook] Revoked premium for user ${targetUser.id} due to ${type}.`);
        break;

      case "CANCELLATION":
      case "BILLING_ISSUE":
        if (isAlreadyExpired) {
          await prisma.user.update({
            where: { id: targetUser.id },
            data: { isPremium: false },
          });
          invalidatePremiumCache(targetUser.id);
          console.log(`⚠️ [RevenueCat Webhook] Revoked expired trial/subscription for user ${targetUser.id} on ${type}.`);
        } else {
          invalidatePremiumCache(targetUser.id);
          console.log(`ℹ️ [RevenueCat Webhook] ${type} recorded for user ${targetUser.id}; access ends at ${expirationAtMs ? new Date(expirationAtMs).toISOString() : "expiration"}.`);
        }
        break;

      default:
        console.log(`ℹ️ [RevenueCat Webhook] Event ${type} processed (no db action needed).`);
        break;
    }

    res.json({ success: true });
  } catch (err) {
    console.error("❌ [RevenueCat Webhook] Database update failed:", err);
    res.status(500).json({ success: false, error: "Database transaction failed." });
  }
}

