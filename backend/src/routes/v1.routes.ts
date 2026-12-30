// ============================================================
//  src/routes/v1.routes.ts
//  Aura — API v1 Router
//  All mobile app endpoints live here under /api/v1
// ============================================================

import { Router } from "express";
import { register, login, getMe, deleteAccount, updateGoals, googleLogin, appleLogin, upgradeUser, unsubscribeUser, syncSubscription, revenueCatWebhook, forgotPassword, resetPassword } from "../controllers/user.controller";
import { analyzeMealHandler, manualLogMealHandler, updateMealLog, voiceLogMealHandler, estimateTextMealHandler } from "../controllers/meal.controller";
import { getDailyBriefingHandler, getWeeklyInsightsHandler } from "../controllers/coach.controller";
import { scanLocalHandler, getAiUsageHandler } from "../controllers/local-llama.controller";
import { scanBarcodeHandler, logBarcodeHandler, estimateBarcodeHandler } from "../controllers/barcode.controller";
import { listFavorites, addFavorite, deleteFavorite, relogMeal, copyDay } from "../controllers/meal-shortcuts.controller";
import { redeemCreatorCode } from "../controllers/creator-code.controller";
import { getMealHistory, deleteMealLog, getNutritionHistory } from "../controllers/history.controller";
import { getCalorieSuggestion } from "../controllers/calorie-suggestion.controller";
import { getSuggestions } from "../controllers/suggestion.controller";
import { updateProfile, getTdee } from "../controllers/profile.controller";
import { searchFoods, getFoodById, getFoodCategories } from "../controllers/food.controller";
import { logFood, getTodayFoodLogs, deleteFoodLog, updateFoodLog } from "../controllers/food-log.controller";
import { logWater, getTodayWater, deleteWaterLog } from "../controllers/water.controller";
import { logWeight, importWeights, getWeightHistory, deleteWeightLog } from "../controllers/weight.controller";
import { getTodayMealPlan, getWeekMealPlan, generateMealPlan, markAsEaten } from "../controllers/meal-plan.controller";
import { setupWorkoutRoutine, getWorkoutRoutine, startSession, addExercise, logSet, finishSession, saveSession, discardSession, getAvailableExercises, getExerciseAlternatives, swapSessionExercise, overrideSessionType, recommendWorkoutRoutine, interpretWorkoutSessionRequest, getWeeklyRecap, getExerciseFormGuide } from "../controllers/workout.controller";
import { registerDeviceToken, unregisterDeviceToken, getNotificationPreferences, updateNotificationPreferences } from "../controllers/notification.controller";
import { requireAuth } from "../middleware/auth.middleware";
import { requireCoachOn } from "../middleware/switch.middleware";
import { getAppSwitches } from "../config";
import { analyzeMealLimiter, authLimiter, barcodeLimiter, aiCoachLimiter, creatorCodeLimiter } from "../middleware/rateLimit.middleware";

const router = Router();

/**
 * @route   GET /api/v1/app-switches
 * @desc    Which parts of the app are on: { coach, ads, trial }
 * @access  Public (asked before sign-in)
 */
router.get("/app-switches", (_req, res) => {
  res.set("Cache-Control", "no-store").json({ success: true, data: getAppSwitches() });
});

// ── Auth Routes ────────────────────────────────────────────

/**
 * @route   POST /api/v1/auth/register
 * @desc    Create a new Aura user account
 * @access  Public
 * @body    { name, email, password, dailyCalorieGoal? }
 */
router.post("/auth/register", authLimiter, register);
router.post("/auth/signup", authLimiter, register);

/**
 * @route   POST /api/v1/auth/login
 * @desc    Authenticate and receive a JWT token
 * @access  Public
 * @body    { email, password }
 */
router.post("/auth/login", authLimiter, login);
router.post("/auth/google", authLimiter, googleLogin);
router.post("/auth/apple", authLimiter, appleLogin);

/**
 * @route   POST /api/v1/auth/forgot-password
 * @desc    Request a 6-digit OTP code to reset password
 * @access  Public
 * @body    { email }
 */
router.post("/auth/forgot-password", authLimiter, forgotPassword);

/**
 * @route   POST /api/v1/auth/reset-password
 * @desc    Verify OTP and set a new password
 * @access  Public
 * @body    { email, otp, newPassword }
 */
router.post("/auth/reset-password", authLimiter, resetPassword);

// ── User Routes ────────────────────────────────────────────

/**
 * @route   GET /api/v1/users/me
 * @desc    Get current user profile + today's macro summary
 * @access  Private (JWT required)
 */
router.get("/users/me", requireAuth, getMe);

/**
 * @route   DELETE /api/v1/users/me
 * @desc    Permanently delete the signed-in user and all of their data
 * @access  Private (JWT required)
 */
router.delete("/users/me", requireAuth, deleteAccount);

/**
 * @route   POST /api/v1/users/me/upgrade
 * @desc    Mock upgrade user to premium
 * @access  Private
 */
router.post("/users/me/upgrade", requireAuth, upgradeUser);
router.post("/users/subscribe", requireAuth, upgradeUser);
router.patch("/users/subscribe", requireAuth, upgradeUser);
router.delete("/users/subscribe", requireAuth, unsubscribeUser);
router.post("/users/unsubscribe", requireAuth, unsubscribeUser);
router.post("/users/sync-subscription", requireAuth, syncSubscription);

/**
 * @route   POST /api/v1/revenuecat/webhook
 * @desc    RevenueCat webhook for syncing subscription status
 * @access  Public (protected via webhook token check)
 */
router.post("/revenuecat/webhook", revenueCatWebhook);

/**
 * @route   POST /api/v1/creator-codes/redeem
 * @desc    Check a creator's discount code and remember who sent this user
 * @access  Private
 */
router.post("/creator-codes/redeem", requireAuth, creatorCodeLimiter, redeemCreatorCode);

/**
 * @route   PUT /api/v1/users/me/goals
 * @desc    Update daily calorie and macro goals
 * @access  Private (JWT required)
 * @body    { dailyCalorieGoal?, proteinGoal?, carbsGoal?, fatsGoal? }
 */
router.put("/users/me/goals", requireAuth, updateGoals);

/**
 * @route   PUT /api/v1/users/profile
 * @desc    Update user physical profile (age, weight, height, gender, goal, language)
 *          Automatically recalculates daily calorie + macro goals via TDEE
 * @access  Private (JWT required)
 * @body    { name?, age?, weightKg?, heightCm?, gender?, activityLevel?, goal?, language? }
 */
router.put("/users/profile", requireAuth, updateProfile);

/**
 * @route   GET /api/v1/users/tdee
 * @desc    Calculate and return TDEE breakdown using Mifflin-St Jeor formula
 * @access  Private (JWT required)
 */
router.get("/users/tdee", requireAuth, getTdee);

// ── Food Database Routes ───────────────────────────────────

/**
 * @route   GET /api/v1/foods/search
 * @desc    Search Egyptian food database by name (Arabic or English)
 * @access  Private (JWT required)
 * @query   q (required), lang? (en|ar), category?, limit?, page?
 */
router.get("/foods/search", requireAuth, searchFoods);

/**
 * @route   GET /api/v1/foods/categories
 * @desc    List all food categories with bilingual labels and item counts
 * @access  Private (JWT required)
 */
router.get("/foods/categories", requireAuth, getFoodCategories);

/**
 * @route   GET /api/v1/foods/:id
 * @desc    Get a single food item by ID with full nutritional details
 * @access  Private (JWT required)
 */
router.get("/foods/:id", requireAuth, getFoodById);

// ── Food Log Routes ─────────────────────────────────────────

/**
 * @route   POST /api/v1/food-logs
 * @desc    Log a food item from the database for today
 * @access  Private (JWT required)
 * @body    { foodItemId, servings?, mealType?, loggedAt? }
 */
router.post("/food-logs", requireAuth, logFood);

/**
 * @route   GET /api/v1/food-logs/today
 * @desc    Get today's combined food log summary (DB entries + AI scans) with totals vs goals
 * @access  Private (JWT required)
 * @query   date? (YYYY-MM-DD, defaults to today)
 */
router.get("/food-logs/today", requireAuth, getTodayFoodLogs);

/**
 * @route   DELETE /api/v1/food-logs/:id
 * @desc    Delete a specific food log entry
 * @access  Private (JWT required, ownership enforced)
 */
router.delete("/food-logs/:id", requireAuth, deleteFoodLog);

/**
 * @route   PUT /api/v1/food-logs/:id
 * @desc    Update a food log entry (servings and/or mealType)
 * @access  Private (JWT required, ownership enforced)
 * @body    { servings?, mealType? }
 */
router.put("/food-logs/:id", requireAuth, updateFoodLog);

// ── Water Tracking Routes ──────────────────────────────────

/**
 * @route   POST /api/v1/water
 * @desc    Log water intake (in ml)
 * @access  Private (JWT required)
 * @body    { amountMl, loggedAt? }
 */
router.post("/water", requireAuth, logWater);

/**
 * @route   GET /api/v1/water/today
 * @desc    Get today's water intake total, progress vs goal, and hourly breakdown
 * @access  Private (JWT required)
 * @query   date? (YYYY-MM-DD, defaults to today)
 */
router.get("/water/today", requireAuth, getTodayWater);

/**
 * @route   DELETE /api/v1/water/:id
 * @desc    Delete a specific water log entry
 * @access  Private (JWT required, ownership enforced)
 */
router.delete("/water/:id", requireAuth, deleteWaterLog);

// ── Weight Tracking Routes ──────────────────────────────────

/**
 * @route   POST /api/v1/weight
 * @desc    Log today's weight (also updates user profile for TDEE accuracy)
 * @access  Private (JWT required)
 * @body    { weightKg, loggedAt? }
 */
router.post("/weight", requireAuth, logWeight);

/**
 * @route   POST /api/v1/weight/import
 * @desc    Bulk-import weigh-ins from a health app (idempotent by timestamp)
 * @access  Private (JWT required)
 * @body    { entries: [{ weightKg, loggedAt }] }  (max 200)
 */
router.post("/weight/import", requireAuth, importWeights);

/**
 * @route   GET /api/v1/weight/history
 * @desc    Get weight history with stats (delta, trend, min/max/avg)
 * @access  Private (JWT required)
 * @query   days? (7–365, default 30)
 */
router.get("/weight/history", requireAuth, getWeightHistory);

/**
 * @route   DELETE /api/v1/weight/:id
 * @desc    Delete a specific weight log entry
 * @access  Private (JWT required, ownership enforced)
 */
router.delete("/weight/:id", requireAuth, deleteWeightLog);

// ── Meal Plan Routes ─────────────────────────────────────────

/**
 * @route   GET /api/v1/meal-plans/today
 * @desc    Get today's meal plan entries with totals
 * @access  Private (JWT required)
 */
router.get("/meal-plans/today", requireAuth, getTodayMealPlan);

/**
 * @route   GET /api/v1/meal-plans/week
 * @desc    Get full week meal plan grouped by day
 * @access  Private (JWT required)
 */
router.get("/meal-plans/week", requireAuth, getWeekMealPlan);

/**
 * @route   POST /api/v1/meal-plans/generate
 * @desc    Auto-generate a weekly meal plan based on user calorie goal
 *          (replaces existing plan for the current week)
 * @access  Private (JWT required)
 */
router.post("/meal-plans/generate", requireAuth, generateMealPlan);

/**
 * @route   PUT /api/v1/meal-plans/:id/eaten
 * @desc    Toggle a meal plan entry as eaten / not eaten
 * @access  Private (JWT required, ownership enforced)
 * @body    { isEaten?: boolean } (defaults to true)
 */
router.put("/meal-plans/:id/eaten", requireAuth, markAsEaten);

// ── Meal Analysis Routes ───────────────────────────────────

/**
 * @route   POST /api/v1/meals/analyze
 * @desc    Analyze a meal via text description OR image screenshot
 * @access  Private (JWT required)
 * @body    multipart/form-data: { restaurantName?, mealDescription?, image? }
 *          OR application/json: { restaurantName, mealDescription }
 * @rateLimit 30 requests per minute per user
 */
router.post("/meals/analyze", requireAuth, analyzeMealLimiter, analyzeMealHandler);

/**
 * @route   GET /api/v1/meals/usage
 * @desc    Get today's AI usage quotas (camera vs gallery)
 * @access  Private
 */
router.get("/meals/usage", requireAuth, getAiUsageHandler);

/**
 * @route   POST /api/v1/meals/scan-local
 * @desc    Analyze a meal image using the local Llama vision model (Ollama)
 *          Returns structured macros + contextual AI recommendation
 * @access  Private (JWT required)
 * @body    multipart/form-data: { image (file), scanType (string) }
 * @rateLimit 30 requests per minute per user
 */
router.post("/meals/scan-local", requireAuth, analyzeMealLimiter, scanLocalHandler);

router.post("/meals/manual", requireAuth, manualLogMealHandler);

// ── Meal shortcuts (no AI, never counted against free scans) ──
router.get("/meals/favorites", requireAuth, listFavorites);
router.post("/meals/favorites", requireAuth, addFavorite);
router.delete("/meals/favorites/:id", requireAuth, deleteFavorite);
router.post("/meals/relog", requireAuth, relogMeal);
router.post("/meals/copy-day", requireAuth, copyDay);

/**
 * @route   POST /api/v1/meals/estimate-text
 * @desc    Estimate calories & macros from a typed meal description (no save)
 * @access  Private (JWT required)
 * @body    { description }
 */
router.post("/meals/estimate-text", requireAuth, analyzeMealLimiter, estimateTextMealHandler);

/**
 * @route   POST /api/v1/meals/voice-log
 * @desc    Log spoken meal description with instant Gemini NLP macro extraction
 * @access  Private (JWT required)
 * @body    { transcript, mealType? }
 */
router.post("/meals/voice-log", requireAuth, analyzeMealLimiter, voiceLogMealHandler);

// ── AI Coach Ecosystem Briefing & Insights ─────────────────

/**
 * @route   GET /api/v1/coach/daily-briefing
 * @desc    Personalized holistic daily health & fitness briefing
 * @access  Private (JWT required)
 */
router.get("/coach/daily-briefing", requireAuth, requireCoachOn, getDailyBriefingHandler);

/**
 * @route   GET /api/v1/coach/weekly-insights
 * @desc    7-day progress review with consistency score & milestone insights
 * @access  Private (JWT required)
 */
router.get("/coach/weekly-insights", requireAuth, requireCoachOn, getWeeklyInsightsHandler);

/**
 * @route   POST /api/v1/meals/scan-barcode
 * @desc    Look up a product by barcode via Open Food Facts (no API key needed).
 *          Returns per-100g nutrition. HTTP 200 with status:0 is treated as NOT FOUND.
 *          Uses in-memory 6-hour cache — barcode scans do NOT count against AI quota.
 * @access  Private (JWT required)
 * @body    { barcode: string }
 */
router.post("/meals/scan-barcode", requireAuth, barcodeLimiter, scanBarcodeHandler);

/**
 * @route   POST /api/v1/meals/estimate-barcode
 * @desc    Estimate nutrition for a missing barcode product using text AI
 *          and map the barcode to FoodItem in database.
 * @access  Private (JWT required)
 * @body    { barcode: string, productName: string }
 */
router.post("/meals/estimate-barcode", requireAuth, barcodeLimiter, estimateBarcodeHandler);

/**
 * @route   POST /api/v1/meals/log-barcode
 * @desc    Persist a confirmed barcode meal to MealLog (source: "barcode").
 *          Does NOT touch aiUsageLog — barcode logging is always unlimited.
 * @access  Private (JWT required)
 * @body    { barcode, productName, calories, protein, carbs, fats, servingGrams }
 */
router.post("/meals/log-barcode", requireAuth, barcodeLimiter, logBarcodeHandler);

/**
 * @route   GET /api/v1/nutrition/history
 * @desc    Get daily nutrition history with aggregated stats
 * @access  Private (JWT required)
 * @query   days? (7–30, default 7)
 */
router.get("/nutrition/history", requireAuth, getNutritionHistory);

/**
 * @route   GET /api/v1/nutrition/calorie-suggestion
 * @desc    Suggest a daily calorie goal from the user's 4-week weight trend and logged intake
 * @access  Private (JWT required)
 */
router.get("/nutrition/calorie-suggestion", requireAuth, getCalorieSuggestion);

/**
 * @route   GET /api/v1/meals/history
 * @desc    Get paginated meal log history
 * @access  Private (JWT required)
 * @query   page?, limit?, date? (YYYY-MM-DD)
 */
router.get("/meals/history", requireAuth, getMealHistory);

/**
 * @route   GET /api/v1/meals/suggestions
 * @desc    Get macro suggestions and recommended protein products
 * @access  Private (JWT required)
 */
router.get("/meals/suggestions", requireAuth, getSuggestions);

/**
 * @route   DELETE /api/v1/meals/:id
 * @desc    Delete a specific meal log entry
 * @access  Private (JWT required, ownership enforced)
 */
router.delete("/meals/:id", requireAuth, deleteMealLog);

/**
 * @route   PUT /api/v1/meals/:id
 * @desc    Update a meal log entry (mealName, calories, protein, carbs, fats)
 * @access  Private (JWT required, ownership enforced)
 * @body    { mealName?, calories?, protein?, carbs?, fats? }
 */
router.put("/meals/:id", requireAuth, updateMealLog);

// ── Workout Routes ──────────────────────────────────────────

/**
 * @route   GET /api/v1/workouts/exercises
 * @desc    Get all available exercises from the database
 * @access  Private (JWT required)
 */
router.get("/workouts/exercises", requireAuth, getAvailableExercises);

/**
 * @route   POST /api/v1/workouts/setup
 * @desc    Save the user's chosen training split configuration
 * @access  Private (JWT required)
 * @body    { daysPerWeek, splitType, splitName }
 */
router.post("/workouts/setup", requireAuth, setupWorkoutRoutine);
router.post("/workouts/routine/setup", requireAuth, setupWorkoutRoutine);

/**
 * @route   GET /api/v1/workouts/routine
 * @desc    Get the user's active workout routine config
 * @access  Private (JWT required)
 */
router.get("/workouts/routine", requireAuth, getWorkoutRoutine);

/**
 * @route   GET /api/v1/workouts/exercise-guide
 * @desc    Generate a dynamic Gemini AI exercise form guide
 * @access  Private (JWT required)
 */
router.get("/workouts/exercise-guide", requireAuth, getExerciseFormGuide);

/**
 * @route   POST /api/v1/workouts/session/start
 * @desc    Start a new workout session
 * @access  Private (JWT required)
 */
router.post("/workouts/session/start", requireAuth, startSession);

/**
 * @route   POST /api/v1/workouts/session/exercise
 * @desc    Add an exercise to a session
 * @access  Private (JWT required)
 */
router.post("/workouts/session/exercise", requireAuth, addExercise);

/**
 * @route   POST /api/v1/workouts/session/set
 * @desc    Log a set for an exercise in a session
 * @access  Private (JWT required)
 */
router.post("/workouts/session/set", requireAuth, logSet);

/**
 * @route   POST /api/v1/workouts/session/:id/finish
 * @desc    Finish a workout session
 * @access  Private (JWT required)
 */
router.post("/workouts/session/:id/finish", requireAuth, finishSession);

/**
 * @route   PUT /api/v1/workouts/session/:id
 * @desc    Save a finished workout in full. Safe to send again, so the app can
 *          keep a workout done offline and send it later.
 * @access  Private (JWT required)
 */
router.put("/workouts/session/:id", requireAuth, saveSession);

/**
 * @route   DELETE /api/v1/workouts/session/:id
 * @desc    Discard a workout session and everything logged in it
 * @access  Private (JWT required)
 */
router.delete("/workouts/session/:id", requireAuth, discardSession);

/**
 * @route   GET /api/v1/workouts/exercises/:id/alternatives
 * @desc    Get alternatives or similar exercises for a given exercise
 * @access  Private (JWT required)
 */
router.get("/workouts/exercises/:id/alternatives", requireAuth, getExerciseAlternatives);

/**
 * @route   POST /api/v1/workouts/session/swap
 * @desc    Swap an exercise in the active session with an alternative
 * @access  Private (JWT required)
 */
router.post("/workouts/session/swap", requireAuth, swapSessionExercise);

/**
 * @route   POST /api/v1/workouts/session/override
 * @desc    Override day session type for a specific calendar date (e.g., Legs A, Rest, skip)
 * @access  Private (JWT required)
 * @body    { date?, dayType }
 */
router.post("/workouts/session/override", requireAuth, overrideSessionType);

/**
 * @route   POST /api/v1/workouts/session/interpret
 * @desc    Interpret natural language message to control/swap today's workout session
 * @access  Private (JWT required)
 * @body    { message: string }
 */
router.post("/workouts/session/interpret", requireAuth, requireCoachOn, aiCoachLimiter, interpretWorkoutSessionRequest);

/**
 * @route   GET /api/v1/workouts/weekly-recap
 * @desc    Get AI-generated weekly workout recap summarizing completion, PRs, and next week focus
 * @access  Private (JWT required)
 */
router.get("/workouts/weekly-recap", requireAuth, getWeeklyRecap);

/**
 * @route   GET /api/v1/workouts/recommend
 * @desc    Get ranked workout routine recommendations based on user profile (experience, goal, days)
 * @access  Private (JWT required)
 * @query   days (number, 3-6)
 */
router.get("/workouts/recommend", requireAuth, recommendWorkoutRoutine);

// ── Notification Routes ───────────────────────────────────

/**
 * @route   POST /api/v1/notifications/register-token
 * @desc    Register or update an FCM device token for push notifications
 * @access  Private (JWT required)
 */
router.post("/notifications/register-token", requireAuth, registerDeviceToken);

/**
 * @route   POST /api/v1/notifications/unregister-token
 * @desc    Unregister an FCM device token on logout
 * @access  Private (JWT required)
 */
router.post("/notifications/unregister-token", requireAuth, unregisterDeviceToken);

/**
 * @route   GET /api/v1/notifications/preferences
 * @desc    Get user notification preferences
 * @access  Private (JWT required)
 */
router.get("/notifications/preferences", requireAuth, getNotificationPreferences);

/**
 * @route   PATCH /api/v1/notifications/preferences
 * @desc    Update user notification preferences
 * @access  Private (JWT required)
 */
router.patch("/notifications/preferences", requireAuth, updateNotificationPreferences);

export default router;
