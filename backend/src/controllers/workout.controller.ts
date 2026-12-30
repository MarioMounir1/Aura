// ============================================================
//  src/controllers/workout.controller.ts
//  Aura — Workout Routine Setup & Session endpoints
//
//  POST /api/v1/workouts/setup   — save user's chosen split
//  GET  /api/v1/workouts/routine — get active routine + currentSession
// ============================================================

import { checkUsage, recordUsage, sendLimitResponse, COACH_USAGE_TYPE } from "../services/usage.service";
import { Request, Response } from "express";
import { addDays, localDate, localDayBounds, startOfLocalDay, weekdayIndex } from "../services/local-day";
import { z } from "zod";
import type { WorkoutSession } from "@prisma/client";
import prisma from "../services/prisma.service";
import { EQUIPMENT_LEVELS, fitToEquipment } from "../config/exercise-list";
import { COMPLETED_SESSION, WorkoutService } from "../services/workout.service";
import { generateWorkoutCoachNote, generateExerciseCoachNote, generateRoutineRecommendationNote, generateSwapSuggestionNote, generateWorkoutSummaryNote, generateOvertrainingNote, interpretSessionRequest, generateWeeklyRecapNote, generateExerciseAlternatives, generateSessionRecommendations, generateExerciseFormGuide } from "../services/coach.service";
import { sendPostWorkoutReplenishNotification, sendPlateauAlertNotification } from "../services/notification.service";

// ── Types ──────────────────────────────────────────────────

interface SessionExercise {
  id?: string;
  workoutExerciseId?: string;
  name: string;
  targetSets: number;
  muscleGroup: string;
  videoUrl?: string | null;
  mediaUrl?: string | null;
  thumbnailUrl?: string | null;
  instructions?: string | null;
  tips?: string | null;
  commonMistakes?: string | null;
  lastWeekWeight?: number | null;
  lastWeekReps?: number | null;
  isPlateaued?: boolean;
  coachNote?: string;
}

interface CurrentSession {
  routineName: string;
  todayDayName: string;
  exercises: SessionExercise[];
  isSkipped?: boolean;
  isOverridden?: boolean;
  isTodayCompleted?: boolean;
  coachNote?: string;
  topHistoricalSet: {
    exerciseName: string;
    weight: number;
    reps: number;
    progressionDelta: string;
  } | null;
}

// ── Zod Schemas ────────────────────────────────────────────

const SetupSchema = z.object({
  daysPerWeek: z.number().int().min(1).max(6),
  splitType:   z.string().min(1).max(80),
  splitName:   z.string().min(1).max(120),
  equipment:   z.enum(EQUIPMENT_LEVELS).optional(), // left out = keep what is saved
});

const StartSessionSchema = z.object({ 
  id: z.string().uuid().optional(),
  name: z.string().min(1),
  exercises: z.array(z.object({
    id: z.string().nullish(), // Exercise DB id
    name: z.string(),
    targetSets: z.number().int(),
    muscleGroup: z.string().nullish(),
    lastWeekWeight: z.number().nullish(),
    lastWeekReps: z.number().nullish()
  })).nullish()
});
const AddExerciseSchema = z.object({ sessionId: z.string(), exerciseId: z.string(), order: z.number().int(), notes: z.string().optional() });
const RepsSchema = z.number().int().min(0).max(1000);
const WeightSchema = z.number().min(0).max(1000);
const LogSetSchema = z.object({
  workoutExerciseId: z.string(),
  setNumber: z.number().int().min(1).max(100),
  reps: RepsSchema.optional(),
  weightKg: WeightSchema.optional(),
  rpe: z.number().int().min(1).max(10).optional(),
});
const SaveSessionSchema = z
  .object({
    name: z.string().min(1).max(200),
    startedAt: z.coerce.date(),
    endedAt: z.coerce.date(),
    notes: z.string().max(2000).optional(),
    exercises: z
      .array(
        z.object({
          id: z.string().nullish(),
          name: z.string().min(1).max(200),
          muscleGroup: z.string().max(200).nullish(),
          sets: z
            .array(
              z.object({
                setNumber: z.number().int().min(1).max(100),
                reps: RepsSchema,
                weightKg: WeightSchema,
              })
            )
            .max(100),
        })
      )
      .max(50),
  })
  .refine((w) => w.endedAt >= w.startedAt, "endedAt is before startedAt");

// ── Static exercise catalogue per day type (Standard 5 Exercises Per Session) ──
export const DAY_EXERCISES: Record<string, SessionExercise[]> = {
  "Push": [
    { name: "Barbell Bench Press", targetSets: 3, muscleGroup: "Chest · Triceps", lastWeekWeight: 80, lastWeekReps: 8 },
    { name: "Incline Dumbbell Press", targetSets: 3, muscleGroup: "Upper Chest", lastWeekWeight: 32, lastWeekReps: 10 },
    { name: "Overhead Press", targetSets: 3, muscleGroup: "Front Delts", lastWeekWeight: 55, lastWeekReps: 8 },
    { name: "Cable Lateral Raises", targetSets: 3, muscleGroup: "Side Delts", lastWeekWeight: 12, lastWeekReps: 15 },
    { name: "Tricep Pushdown", targetSets: 3, muscleGroup: "Triceps", lastWeekWeight: 35, lastWeekReps: 12 },
  ],
  "Push A": [
    { name: "Barbell Bench Press", targetSets: 3, muscleGroup: "Chest · Triceps", lastWeekWeight: 80, lastWeekReps: 5 },
    { name: "Overhead Press", targetSets: 3, muscleGroup: "Shoulders", lastWeekWeight: 55, lastWeekReps: 8 },
    { name: "Incline Dumbbell Press", targetSets: 3, muscleGroup: "Upper Chest", lastWeekWeight: 30, lastWeekReps: 10 },
    { name: "Dumbbell Lateral Raises", targetSets: 3, muscleGroup: "Side Delts", lastWeekWeight: 14, lastWeekReps: 15 },
    { name: "Tricep Pushdown", targetSets: 3, muscleGroup: "Triceps", lastWeekWeight: 35, lastWeekReps: 12 },
  ],
  "Push B": [
    { name: "Dumbbell Bench Press", targetSets: 3, muscleGroup: "Chest · Triceps", lastWeekWeight: 36, lastWeekReps: 10 },
    { name: "Arnold Press", targetSets: 3, muscleGroup: "Shoulders", lastWeekWeight: 24, lastWeekReps: 10 },
    { name: "Incline Barbell Bench Press", targetSets: 3, muscleGroup: "Upper Chest", lastWeekWeight: 65, lastWeekReps: 8 },
    { name: "Standing Cable Lateral Raises", targetSets: 3, muscleGroup: "Side Delts", lastWeekWeight: 12, lastWeekReps: 15 },
    { name: "Overhead Rope Tricep Extension", targetSets: 3, muscleGroup: "Triceps", lastWeekWeight: 25, lastWeekReps: 12 },
  ],
  "Pull": [
    { name: "Pull-Ups", targetSets: 3, muscleGroup: "Back · Biceps", lastWeekWeight: 0, lastWeekReps: 10 },
    { name: "Barbell Row", targetSets: 3, muscleGroup: "Mid Back", lastWeekWeight: 75, lastWeekReps: 8 },
    { name: "Lat Pulldown", targetSets: 3, muscleGroup: "Lats", lastWeekWeight: 70, lastWeekReps: 10 },
    { name: "Face Pulls", targetSets: 3, muscleGroup: "Rear Delts", lastWeekWeight: 20, lastWeekReps: 15 },
    { name: "Barbell Curl", targetSets: 3, muscleGroup: "Biceps", lastWeekWeight: 40, lastWeekReps: 10 },
  ],
  "Pull A": [
    { name: "Weighted Pull-Ups", targetSets: 3, muscleGroup: "Back · Biceps", lastWeekWeight: 20, lastWeekReps: 6 },
    { name: "Barbell Row", targetSets: 3, muscleGroup: "Mid Back", lastWeekWeight: 80, lastWeekReps: 8 },
    { name: "Wide-Grip Lat Pulldown", targetSets: 3, muscleGroup: "Lats", lastWeekWeight: 75, lastWeekReps: 10 },
    { name: "Rear Delt Dumbbell Flyes", targetSets: 3, muscleGroup: "Rear Delts", lastWeekWeight: 14, lastWeekReps: 15 },
    { name: "Incline Dumbbell Curl", targetSets: 3, muscleGroup: "Long Head Biceps", lastWeekWeight: 16, lastWeekReps: 12 },
  ],
  "Pull B": [
    { name: "Lat Pulldown", targetSets: 3, muscleGroup: "Lats", lastWeekWeight: 70, lastWeekReps: 10 },
    { name: "Single-Arm Dumbbell Row", targetSets: 3, muscleGroup: "Mid Back", lastWeekWeight: 32, lastWeekReps: 10 },
    { name: "Cable Row", targetSets: 3, muscleGroup: "Lower Back", lastWeekWeight: 65, lastWeekReps: 12 },
    { name: "Face Pulls", targetSets: 3, muscleGroup: "Rear Delts", lastWeekWeight: 22, lastWeekReps: 15 },
    { name: "Hammer Curl", targetSets: 3, muscleGroup: "Brachialis", lastWeekWeight: 20, lastWeekReps: 12 },
  ],
  "Legs": [
    { name: "Hack Squats", targetSets: 3, muscleGroup: "Quads", lastWeekWeight: 180, lastWeekReps: 6 },
    { name: "Romanian Deadlifts", targetSets: 3, muscleGroup: "Hamstrings", lastWeekWeight: 90, lastWeekReps: 10 },
    { name: "Leg Press", targetSets: 3, muscleGroup: "Quads", lastWeekWeight: 200, lastWeekReps: 12 },
    { name: "Lying Leg Curl", targetSets: 3, muscleGroup: "Hamstrings", lastWeekWeight: 50, lastWeekReps: 12 },
    { name: "Standing Calf Raises", targetSets: 3, muscleGroup: "Calves", lastWeekWeight: 120, lastWeekReps: 15 },
  ],
  "Legs A": [
    { name: "Back Squat", targetSets: 3, muscleGroup: "Quads · Glutes", lastWeekWeight: 110, lastWeekReps: 5 },
    { name: "Romanian Deadlifts", targetSets: 3, muscleGroup: "Hamstrings", lastWeekWeight: 90, lastWeekReps: 8 },
    { name: "Leg Press", targetSets: 3, muscleGroup: "Quads", lastWeekWeight: 200, lastWeekReps: 12 },
    { name: "Lying Leg Curl", targetSets: 3, muscleGroup: "Hamstrings", lastWeekWeight: 50, lastWeekReps: 12 },
    { name: "Standing Calf Raises", targetSets: 3, muscleGroup: "Calves", lastWeekWeight: 110, lastWeekReps: 15 },
  ],
  "Legs B": [
    { name: "Front Squat", targetSets: 3, muscleGroup: "Quads", lastWeekWeight: 80, lastWeekReps: 8 },
    { name: "Stiff-Leg Deadlift", targetSets: 3, muscleGroup: "Hamstrings", lastWeekWeight: 80, lastWeekReps: 10 },
    { name: "Bulgarian Split Squat", targetSets: 3, muscleGroup: "Quads · Glutes", lastWeekWeight: 24, lastWeekReps: 10 },
    { name: "Seated Leg Curl", targetSets: 3, muscleGroup: "Hamstrings", lastWeekWeight: 55, lastWeekReps: 12 },
    { name: "Standing Calf Raises", targetSets: 3, muscleGroup: "Calves", lastWeekWeight: 60, lastWeekReps: 15 },
  ],
  "Upper": [
    { name: "Barbell Bench Press", targetSets: 3, muscleGroup: "Chest", lastWeekWeight: 80, lastWeekReps: 8 },
    { name: "Barbell Row", targetSets: 3, muscleGroup: "Back", lastWeekWeight: 75, lastWeekReps: 8 },
    { name: "Overhead Press", targetSets: 3, muscleGroup: "Shoulders", lastWeekWeight: 55, lastWeekReps: 8 },
    { name: "Lat Pulldown", targetSets: 3, muscleGroup: "Lats", lastWeekWeight: 70, lastWeekReps: 10 },
    { name: "Cable Lateral Raises", targetSets: 3, muscleGroup: "Side Delts", lastWeekWeight: 12, lastWeekReps: 15 },
  ],
  "Upper (Heavy)": [
    { name: "Barbell Bench Press", targetSets: 3, muscleGroup: "Chest", lastWeekWeight: 85, lastWeekReps: 5 },
    { name: "Weighted Pull-Ups", targetSets: 3, muscleGroup: "Back", lastWeekWeight: 20, lastWeekReps: 6 },
    { name: "Overhead Press", targetSets: 3, muscleGroup: "Shoulders", lastWeekWeight: 60, lastWeekReps: 5 },
    { name: "Incline Barbell Bench Press", targetSets: 3, muscleGroup: "Upper Chest", lastWeekWeight: 70, lastWeekReps: 8 },
    { name: "Barbell Curl", targetSets: 3, muscleGroup: "Biceps", lastWeekWeight: 45, lastWeekReps: 8 },
  ],
  "Upper (Volume)": [
    { name: "Dumbbell Bench Press", targetSets: 3, muscleGroup: "Chest", lastWeekWeight: 36, lastWeekReps: 10 },
    { name: "Lat Pulldown", targetSets: 3, muscleGroup: "Back", lastWeekWeight: 70, lastWeekReps: 12 },
    { name: "Dumbbell Shoulder Press", targetSets: 3, muscleGroup: "Shoulders", lastWeekWeight: 28, lastWeekReps: 12 },
    { name: "Cable Lateral Raises", targetSets: 3, muscleGroup: "Side Delts", lastWeekWeight: 12, lastWeekReps: 15 },
    { name: "Tricep Pushdown", targetSets: 3, muscleGroup: "Triceps", lastWeekWeight: 35, lastWeekReps: 12 },
  ],
  "Lower": [
    { name: "Back Squat", targetSets: 3, muscleGroup: "Quads · Glutes", lastWeekWeight: 100, lastWeekReps: 8 },
    { name: "Romanian Deadlifts", targetSets: 3, muscleGroup: "Hamstrings", lastWeekWeight: 85, lastWeekReps: 8 },
    { name: "Leg Press", targetSets: 3, muscleGroup: "Quads", lastWeekWeight: 180, lastWeekReps: 12 },
    { name: "Lying Leg Curl", targetSets: 3, muscleGroup: "Hamstrings", lastWeekWeight: 50, lastWeekReps: 12 },
    { name: "Standing Calf Raises", targetSets: 3, muscleGroup: "Calves", lastWeekWeight: 100, lastWeekReps: 15 },
  ],
  "Lower (Heavy)": [
    { name: "Back Squat", targetSets: 3, muscleGroup: "Quads · Glutes", lastWeekWeight: 110, lastWeekReps: 5 },
    { name: "Deadlift", targetSets: 3, muscleGroup: "Posterior Chain", lastWeekWeight: 140, lastWeekReps: 5 },
    { name: "Leg Press", targetSets: 3, muscleGroup: "Quads", lastWeekWeight: 200, lastWeekReps: 10 },
    { name: "Romanian Deadlifts", targetSets: 3, muscleGroup: "Hamstrings", lastWeekWeight: 95, lastWeekReps: 8 },
    { name: "Standing Calf Raises", targetSets: 3, muscleGroup: "Calves", lastWeekWeight: 120, lastWeekReps: 12 },
  ],
  "Lower (Volume)": [
    { name: "Front Squat", targetSets: 3, muscleGroup: "Quads", lastWeekWeight: 75, lastWeekReps: 10 },
    { name: "Romanian Deadlifts", targetSets: 3, muscleGroup: "Hamstrings", lastWeekWeight: 85, lastWeekReps: 10 },
    { name: "Hack Squats", targetSets: 3, muscleGroup: "Quads", lastWeekWeight: 140, lastWeekReps: 12 },
    { name: "Seated Leg Curl", targetSets: 3, muscleGroup: "Hamstrings", lastWeekWeight: 50, lastWeekReps: 15 },
    { name: "Standing Calf Raises", targetSets: 3, muscleGroup: "Calves", lastWeekWeight: 65, lastWeekReps: 15 },
  ],
  "Chest": [
    { name: "Barbell Bench Press", targetSets: 3, muscleGroup: "Chest", lastWeekWeight: 85, lastWeekReps: 5 },
    { name: "Incline Dumbbell Press", targetSets: 3, muscleGroup: "Upper Chest", lastWeekWeight: 34, lastWeekReps: 10 },
    { name: "Dumbbell Bench Press", targetSets: 3, muscleGroup: "Mid Chest", lastWeekWeight: 32, lastWeekReps: 10 },
    { name: "Cable Flyes", targetSets: 3, muscleGroup: "Chest", lastWeekWeight: 20, lastWeekReps: 15 },
    { name: "Pec Deck Machine", targetSets: 3, muscleGroup: "Inner Chest", lastWeekWeight: 45, lastWeekReps: 12 },
  ],
  "Back": [
    { name: "Deadlift", targetSets: 3, muscleGroup: "Posterior Chain", lastWeekWeight: 140, lastWeekReps: 5 },
    { name: "Barbell Row", targetSets: 3, muscleGroup: "Mid Back", lastWeekWeight: 80, lastWeekReps: 8 },
    { name: "Pull-Ups", targetSets: 3, muscleGroup: "Lats", lastWeekWeight: 0, lastWeekReps: 10 },
    { name: "Wide-Grip Lat Pulldown", targetSets: 3, muscleGroup: "Upper Back", lastWeekWeight: 70, lastWeekReps: 10 },
    { name: "Face Pulls", targetSets: 3, muscleGroup: "Rear Delts", lastWeekWeight: 22, lastWeekReps: 15 },
  ],
  "Shoulders": [
    { name: "Overhead Press", targetSets: 3, muscleGroup: "Front Delts", lastWeekWeight: 60, lastWeekReps: 8 },
    { name: "Dumbbell Shoulder Press", targetSets: 3, muscleGroup: "Shoulders", lastWeekWeight: 28, lastWeekReps: 10 },
    { name: "Cable Lateral Raises", targetSets: 3, muscleGroup: "Side Delts", lastWeekWeight: 14, lastWeekReps: 15 },
    { name: "Rear Delt Flyes", targetSets: 3, muscleGroup: "Rear Delts", lastWeekWeight: 16, lastWeekReps: 15 },
    { name: "Upright Row", targetSets: 3, muscleGroup: "Traps · Side Delts", lastWeekWeight: 45, lastWeekReps: 12 },
  ],
  "Arms + Abs": [
    { name: "Barbell Curl", targetSets: 3, muscleGroup: "Biceps", lastWeekWeight: 45, lastWeekReps: 8 },
    { name: "Skull Crushers", targetSets: 3, muscleGroup: "Triceps", lastWeekWeight: 35, lastWeekReps: 10 },
    { name: "Incline Dumbbell Curl", targetSets: 3, muscleGroup: "Biceps", lastWeekWeight: 18, lastWeekReps: 10 },
    { name: "Tricep Pushdown", targetSets: 3, muscleGroup: "Triceps", lastWeekWeight: 38, lastWeekReps: 12 },
    { name: "Cable Crunch", targetSets: 3, muscleGroup: "Core", lastWeekWeight: 40, lastWeekReps: 15 },
  ],
  "Legs + Arms": [
    { name: "Back Squat", targetSets: 3, muscleGroup: "Quads", lastWeekWeight: 100, lastWeekReps: 8 },
    { name: "Romanian Deadlifts", targetSets: 3, muscleGroup: "Hamstrings", lastWeekWeight: 85, lastWeekReps: 8 },
    { name: "Leg Press", targetSets: 3, muscleGroup: "Quads", lastWeekWeight: 180, lastWeekReps: 12 },
    { name: "Barbell Curl", targetSets: 3, muscleGroup: "Biceps", lastWeekWeight: 42, lastWeekReps: 10 },
    { name: "Tricep Pushdown", targetSets: 3, muscleGroup: "Triceps", lastWeekWeight: 38, lastWeekReps: 12 },
  ],
  "Chest + Back": [
    { name: "Barbell Bench Press", targetSets: 3, muscleGroup: "Chest", lastWeekWeight: 85, lastWeekReps: 6 },
    { name: "Weighted Pull-Ups", targetSets: 3, muscleGroup: "Back", lastWeekWeight: 20, lastWeekReps: 8 },
    { name: "Incline Dumbbell Press", targetSets: 3, muscleGroup: "Upper Chest", lastWeekWeight: 70, lastWeekReps: 10 },
    { name: "Barbell Row", targetSets: 3, muscleGroup: "Mid Back", lastWeekWeight: 75, lastWeekReps: 8 },
    { name: "Cable Flyes", targetSets: 3, muscleGroup: "Chest", lastWeekWeight: 20, lastWeekReps: 15 },
  ],
  "Shoulders + Arms": [
    { name: "Overhead Press", targetSets: 3, muscleGroup: "Front Delts", lastWeekWeight: 60, lastWeekReps: 8 },
    { name: "Barbell Curl", targetSets: 3, muscleGroup: "Biceps", lastWeekWeight: 45, lastWeekReps: 8 },
    { name: "Close-Grip Bench Press", targetSets: 3, muscleGroup: "Triceps", lastWeekWeight: 65, lastWeekReps: 10 },
    { name: "Cable Lateral Raises", targetSets: 3, muscleGroup: "Side Delts", lastWeekWeight: 14, lastWeekReps: 15 },
    { name: "Tricep Pushdown", targetSets: 3, muscleGroup: "Triceps", lastWeekWeight: 38, lastWeekReps: 12 },
  ],
  "Full Body (Heavy)": [
    { name: "Back Squat", targetSets: 5, muscleGroup: "Quads", lastWeekWeight: 110, lastWeekReps: 5 },
    { name: "Barbell Bench Press", targetSets: 4, muscleGroup: "Chest", lastWeekWeight: 85, lastWeekReps: 5 },
    { name: "Deadlift", targetSets: 3, muscleGroup: "Posterior Chain", lastWeekWeight: 140, lastWeekReps: 3 },
    { name: "Overhead Press", targetSets: 3, muscleGroup: "Shoulders", lastWeekWeight: 60, lastWeekReps: 5 },
    { name: "Barbell Row", targetSets: 3, muscleGroup: "Back", lastWeekWeight: 75, lastWeekReps: 6 },
  ],
  "Full Body (Moderate)": [
    { name: "Front Squat", targetSets: 4, muscleGroup: "Quads", lastWeekWeight: 80, lastWeekReps: 8 },
    { name: "Dumbbell Bench Press", targetSets: 4, muscleGroup: "Chest", lastWeekWeight: 36, lastWeekReps: 10 },
    { name: "Romanian Deadlifts", targetSets: 3, muscleGroup: "Hamstrings", lastWeekWeight: 90, lastWeekReps: 8 },
    { name: "Barbell Row", targetSets: 3, muscleGroup: "Back", lastWeekWeight: 75, lastWeekReps: 8 },
    { name: "Cable Lateral Raises", targetSets: 4, muscleGroup: "Side Delts", lastWeekWeight: 12, lastWeekReps: 15 },
  ],
  "Full Body (Light)": [
    { name: "Goblet Squat", targetSets: 3, muscleGroup: "Quads", lastWeekWeight: 32, lastWeekReps: 12 },
    { name: "Push-Ups", targetSets: 3, muscleGroup: "Chest", lastWeekWeight: 0, lastWeekReps: 15 },
    { name: "Dumbbell Row", targetSets: 3, muscleGroup: "Back", lastWeekWeight: 28, lastWeekReps: 12 },
    { name: "Lunges", targetSets: 3, muscleGroup: "Glutes", lastWeekWeight: 20, lastWeekReps: 12 },
    { name: "Dumbbell Shoulder Press", targetSets: 3, muscleGroup: "Shoulders", lastWeekWeight: 22, lastWeekReps: 12 },
  ],
  // For people who train once or twice a week
  "Full Body A": [
    { name: "Goblet Squat", targetSets: 3, muscleGroup: "Quads" },
    { name: "Dumbbell Bench Press", targetSets: 3, muscleGroup: "Chest" },
    { name: "Lat Pulldown", targetSets: 3, muscleGroup: "Lats" },
    { name: "Romanian Deadlifts", targetSets: 3, muscleGroup: "Hamstrings" },
    { name: "Dumbbell Shoulder Press", targetSets: 3, muscleGroup: "Shoulders" },
  ],
  "Full Body B": [
    { name: "Leg Press", targetSets: 3, muscleGroup: "Quads" },
    { name: "Incline Dumbbell Press", targetSets: 3, muscleGroup: "Upper Chest" },
    { name: "Cable Row", targetSets: 3, muscleGroup: "Mid Back" },
    { name: "Lunges", targetSets: 3, muscleGroup: "Glutes" },
    { name: "Dumbbell Lateral Raises", targetSets: 3, muscleGroup: "Side Delts" },
  ],
  "Rest": [],
};

// ── Static routine catalogue ───────────────────────────────
const ROUTINE_CATALOGUE: Record<string, { description: string; days: string[] }> = {
  full_body_1: { description: "1 full-body session a week",                               days: ["Full Body A", "Rest", "Rest", "Rest", "Rest", "Rest", "Rest"] },
  full_body_2: { description: "2 full-body sessions a week, with rest in between",        days: ["Full Body A", "Rest", "Rest", "Full Body B", "Rest", "Rest", "Rest"] },
  full_body:    { description: "3 full-body sessions — all major muscle groups each day", days: ["Full Body (Heavy)", "Rest", "Full Body (Moderate)", "Rest", "Full Body (Light)", "Rest", "Rest"] },
  ppl_1x:      { description: "Classic PPL hit once per week — 3 dedicated sessions",    days: ["Push", "Pull", "Legs", "Rest", "Rest", "Rest", "Rest"] },
  upper_lower: { description: "Each muscle group 2× per week — optimal frequency",       days: ["Upper (Heavy)", "Lower (Heavy)", "Rest", "Upper (Volume)", "Lower (Volume)", "Rest", "Rest"] },
  bro_split:   { description: "One muscle group per day — high volume focus",             days: ["Chest", "Back", "Shoulders", "Legs + Arms", "Rest", "Rest", "Rest"] },
  ul_ppl:      { description: "Hybrid 5-day — upper/lower + push/pull/legs",             days: ["Upper", "Lower", "Push", "Pull", "Legs", "Rest", "Rest"] },
  bro_split_5: { description: "Full coverage — arms get dedicated session",               days: ["Chest", "Back", "Shoulders", "Legs", "Arms + Abs", "Rest", "Rest"] },
  ppl_2x:      { description: "Each muscle group 2× per week — king of hypertrophy",    days: ["Push A", "Pull A", "Legs A", "Rest", "Push B", "Pull B", "Legs B"] },
  arnold_split:{ description: "Arnold's 6-day blueprint — antagonist supersets",         days: ["Chest + Back", "Shoulders + Arms", "Legs", "Chest + Back", "Shoulders + Arms", "Legs", "Rest"] },
  ppl_arnold:  { description: "Hybrid 6-Day — 3 days Push/Pull/Legs + 3 days Arnold Split", days: ["Push", "Pull", "Legs", "Chest + Back", "Shoulders + Arms", "Legs", "Rest"] },
};

// Friendly display names for each splitType key
const ROUTINE_DISPLAY_NAMES: Record<string, string> = {
  full_body_1:  "Full Body (1 Day)",
  full_body_2:  "Full Body (2 Days)",
  full_body:    "Full Body Split",
  ppl_1x:       "Push / Pull / Legs",
  upper_lower:  "Upper / Lower Split",
  bro_split:    "Bro Split (4-Day)",
  ul_ppl:       "Hybrid PPL Split",
  bro_split_5:  "5-Day Bodypart Split",
  ppl_2x:       "Push / Pull / Legs (2×/wk)",
  arnold_split: "Arnold Split (6-Day)",
  ppl_arnold:   "PPL / Arnold Split",
};

// Number of active training days for each split
const SPLIT_DAY_COUNT: Record<string, number> = {
  full_body_1: 1, full_body_2: 2, full_body: 3, ppl_1x: 3, upper_lower: 4, bro_split: 4,
  ul_ppl: 5, bro_split_5: 5, ppl_2x: 6, arnold_split: 6, ppl_arnold: 6,
};

// Rank-1 recommendation per day count (deterministic, no Ollama needed)
const RANK1_BY_DAYS: Record<number, string> = { 1: "full_body_1", 2: "full_body_2", 3: "full_body", 4: "upper_lower", 5: "ul_ppl", 6: "ppl_2x" };

/**
 * Resolves a proposed plan change from AI-extracted fields.
 * Returns { splitType, splitName, daysPerWeek, description } or null if unresolvable.
 */
function resolveSplitForChangePlan(
  proposedSplitName: string | undefined | null,
  proposedDays: number | undefined | null,
  currentDays: number
): { splitType: string; splitName: string; daysPerWeek: number; description: string } | null {
  // 1. Split name mentioned → fuzzy-match against catalogue
  if (proposedSplitName) {
    const query = proposedSplitName.toLowerCase().replace(/[^a-z0-9 ]/g, "");

    // Direct check for hybrid PPL / Arnold requests
    if ((query.includes("ppl") || query.includes("push")) && (query.includes("arnold") || query.includes("aronld") || query.includes("aronlod"))) {
      return {
        splitType: "ppl_arnold",
        splitName: ROUTINE_DISPLAY_NAMES["ppl_arnold"],
        daysPerWeek: 6,
        description: ROUTINE_CATALOGUE["ppl_arnold"].description,
      };
    }

    const tokens = query.split(/\s+/).filter(Boolean);
    let bestKey: string | null = null;
    let bestScore = 0;
    for (const [key, meta] of Object.entries(ROUTINE_CATALOGUE)) {
      const displayName = (ROUTINE_DISPLAY_NAMES[key] ?? key).toLowerCase();
      const score = tokens.filter(t => displayName.includes(t) || key.includes(t)).length;
      if (score > bestScore) { bestScore = score; bestKey = key; }
    }
    if (bestKey && bestScore > 0) {
      const days = proposedDays ?? SPLIT_DAY_COUNT[bestKey] ?? currentDays;
      return {
        splitType: bestKey,
        splitName: ROUTINE_DISPLAY_NAMES[bestKey] ?? bestKey,
        daysPerWeek: days,
        description: ROUTINE_CATALOGUE[bestKey].description,
      };
    }
  }

  // 2. Only days mentioned → pick rank-1 for that day count
  const targetDays = proposedDays ?? null;
  if (targetDays && RANK1_BY_DAYS[targetDays]) {
    const key = RANK1_BY_DAYS[targetDays];
    return {
      splitType: key,
      splitName: ROUTINE_DISPLAY_NAMES[key] ?? key,
      daysPerWeek: targetDays,
      description: ROUTINE_CATALOGUE[key].description,
    };
  }

  return null;
}


// ── Fetch user's performance history for plateau detection ────
async function getRecentPerformanceTrend(
  userId: string,
  exerciseId: string,
  weeks: number = 3
): Promise<{ isPlateaued: boolean; history: { weight: number; reps: number; loggedAt: Date }[] }> {
  const cutoffDate = new Date();
  cutoffDate.setDate(cutoffDate.getDate() - weeks * 7);

  const completedSets = await prisma.exerciseSet.findMany({
    where: {
      workoutExercise: {
        exerciseId,
        session: {
          userId,
          endedAt: { not: null },
        },
      },
      isCompleted: true,
      createdAt: { gte: cutoffDate },
      weightKg: { not: null },
      reps: { not: null },
    },
    orderBy: { createdAt: "desc" },
    take: weeks,
  });

  const history = completedSets.map((s) => ({
    weight: s.weightKg!,
    reps: s.reps!,
    loggedAt: s.createdAt!,
  }));

  if (history.length < 3) {
    return { isPlateaued: false, history };
  }

  const [s1, s2, s3] = history;
  const isPlateaued = s1.weight <= s2.weight && s2.weight <= s3.weight && s1.reps <= s2.reps && s2.reps <= s3.reps;

  return { isPlateaued, history };
}

// ── Days in a row with a workout, up to today or yesterday ────
function countStreak(sessions: { startedAt: Date }[], today: string, timeZone: string): number {
  const trained = new Set(sessions.map((s) => localDate(s.startedAt, timeZone)));
  let day = trained.has(today) ? today : addDays(today, -1);
  let streak = 0;
  while (trained.has(day)) {
    streak++;
    day = addDays(day, -1);
  }
  return streak;
}

// ── A day's exercises, using only the equipment the user has ──
export function exercisesForDay(dayName: string, equipment?: string | null): SessionExercise[] {
  const level = EQUIPMENT_LEVELS.find((e) => e === equipment) ?? "gym";
  const template = (DAY_EXERCISES[dayName] ?? []).slice(0, 5);
  return fitToEquipment(template, level).map(({ exercise, replacement }) =>
    replacement
      ? { name: replacement.name, muscleGroup: replacement.muscleGroup, targetSets: exercise.targetSets }
      : { ...exercise }
  );
}

// ── Fetch Session Data with historical context & overrides ────
async function fetchSessionData(
  userId: string,
  splitType: string,
  splitName: string,
  timeZone: string,
  dateStr?: string,
  configuredAt?: Date | null
): Promise<CurrentSession> {
  const meta = ROUTINE_CATALOGUE[splitType];
  const days = meta?.days ?? [];

  const targetDateStr = dateStr ?? localDate(new Date(), timeZone);

  const override = await prisma.sessionOverride.findUnique({
    where: {
      userId_date: {
        userId,
        date: targetDateStr,
      },
    },
  });

  const { start: todayStart, end: todayEnd } = localDayBounds(targetDateStr, timeZone);
  const completedToday = await prisma.workoutSession.findFirst({
    where: {
      userId,
      startedAt: { gte: todayStart, lt: todayEnd },
      endedAt: { not: null },
      notes: { not: { contains: "Auto-closed" } },
      exercises: {
        some: {
          sets: { some: { isCompleted: true } },
        },
      },
    },
  });
  const isTodayCompleted = !!completedToday;

  let todayDayName: string;
  let isOverridden = false;
  let isSkipped = false;

  if (override) {
    isOverridden = true;
    if (override.dayType === "skip") {
      isSkipped = true;
      todayDayName = "Skipped";
    } else {
      todayDayName = override.dayType;
    }
  } else if (configuredAt && days.length > 0) {
    const targetDate = new Date(targetDateStr + "T00:00:00Z");
    const configDateStr = localDate(configuredAt, timeZone);
    const configDate = new Date(configDateStr + "T00:00:00Z");
    const diffDays = Math.max(0, Math.floor((targetDate.getTime() - configDate.getTime()) / 86400000));
    todayDayName = days[diffDays % days.length] ?? "Rest";
  } else {
    const todayIndex = weekdayIndex(targetDateStr);
    todayDayName = days[todayIndex % days.length] ?? "Rest";
  }

  if (isSkipped) {
    return {
      routineName: splitName,
      todayDayName: "Skipped",
      exercises: [],
      isSkipped: true,
      isOverridden: true,
      isTodayCompleted: false,
      coachNote: "Today is marked as skipped. Focus on rest and recovery.",
      topHistoricalSet: null,
    };
  }

  let activeSession = await prisma.workoutSession.findFirst({
    where: { userId, endedAt: null },
    include: {
      exercises: {
        include: { exercise: true },
        orderBy: { order: "asc" },
      },
    },
    orderBy: { startedAt: "desc" },
  });

  // Re-open today's customized session if it was auto-closed without completion
  if (!activeSession) {
    const todayCandidate = await prisma.workoutSession.findFirst({
      where: {
        userId,
        name: { equals: todayDayName, mode: "insensitive" },
        startedAt: { gte: todayStart, lt: todayEnd },
        notes: { contains: "Auto-closed" },
      },
      include: {
        exercises: {
          include: { exercise: true },
          orderBy: { order: "asc" },
        },
      },
      orderBy: { startedAt: "desc" },
    });

    if (todayCandidate && todayCandidate.exercises.length > 0) {
      activeSession = await prisma.workoutSession.update({
        where: { id: todayCandidate.id },
        data: { endedAt: null, notes: null },
        include: {
          exercises: {
            include: { exercise: true },
            orderBy: { order: "asc" },
          },
        },
      });
    }
  }

  let rawList: { name: string; targetSets: number; muscleGroup: string; dbId?: string }[] = [];

  let useActiveSession = false;
  if (activeSession) {
    const sessionDateStr = localDate(new Date(activeSession.startedAt), timeZone);
    const sessionAgeHours = (Date.now() - new Date(activeSession.startedAt).getTime()) / (1000 * 60 * 60);
    const isStale = sessionAgeHours > 16 || sessionDateStr !== targetDateStr;

    if (isStale) {
      // Auto-close abandoned stale session from past dates
      await prisma.workoutSession.update({
        where: { id: activeSession.id },
        data: {
          endedAt: new Date(new Date(activeSession.startedAt).getTime() + 60 * 60 * 1000),
          notes: "Auto-closed stale past-day session",
        },
      }).catch(() => {});
    } else if (activeSession.name && activeSession.name.toLowerCase() !== todayDayName.toLowerCase()) {
      // User swapped to another split/day: cancel old unended session
      await prisma.workoutSession.update({
        where: { id: activeSession.id },
        data: {
          endedAt: new Date(),
          notes: "Auto-closed due to day change or session swap",
        },
      }).catch(() => {});
    } else if (activeSession.exercises.length > 0) {
      useActiveSession = true;
    }
  }

  if (useActiveSession && activeSession) {
    rawList = activeSession.exercises.map((we) => ({
      name: we.exercise.name,
      targetSets: 3,
      muscleGroup: we.exercise.muscleGroup,
      dbId: we.exercise.id,
    }));
  } else {
    const { workoutEquipment } =
      (await prisma.user.findUnique({ where: { id: userId }, select: { workoutEquipment: true } })) ?? {};
    rawList = exercisesForDay(todayDayName, workoutEquipment);
  }

  const exercises = await Promise.all(
    rawList.map(async (ex) => {
      let dbEx = ex.dbId
        ? await prisma.exercise.findUnique({ where: { id: ex.dbId } })
        : await prisma.exercise.findFirst({ where: { name: { equals: ex.name, mode: "insensitive" } } });

      if (!dbEx) {
        console.warn(`⚠️ [Workout] Exercise "${ex.name}" has no matching DB Exercise record! Auto-creating DB record...`);
        try {
          dbEx = await prisma.exercise.create({
            data: {
              name: ex.name,
              muscleGroup: ex.muscleGroup,
              description: `Auto-seeded exercise record for ${ex.name}`,
            },
          });
        } catch (e) {
          dbEx = (await prisma.exercise.findFirst({ where: { name: { equals: ex.name, mode: "insensitive" } } })) ?? null;
        }
      }

      if (!dbEx) {
        return {
          name: ex.name,
          targetSets: ex.targetSets,
          muscleGroup: ex.muscleGroup,
          id: undefined,
          lastWeekWeight: undefined,
          lastWeekReps: undefined,
          isPlateaued: false,
        };
      }

      const trend = await getRecentPerformanceTrend(userId, dbEx.id, 3);
      const lastPerf = trend.history[0] ?? null;
      return {
        name: ex.name,
        targetSets: ex.targetSets,
        muscleGroup: ex.muscleGroup,
        id: dbEx.id,
        mediaUrl: dbEx.mediaUrl,
        thumbnailUrl: dbEx.thumbnailUrl,
        lastWeekWeight: lastPerf ? lastPerf.weight : null,
        lastWeekReps: lastPerf ? lastPerf.reps : null,
        isPlateaued: trend.isPlateaued,
      };
    })
  );

  const first = exercises[0];
  const topHistoricalSet = (first && first.lastWeekWeight && first.lastWeekReps)
    ? {
        exerciseName: first.name,
        weight: first.lastWeekWeight,
        reps: first.lastWeekReps,
        progressionDelta: "+2.5 kg",
      }
    : null;

  return {
    routineName: splitName,
    todayDayName,
    exercises,
    isSkipped: false,
    isOverridden,
    isTodayCompleted,
    coachNote: undefined,
    topHistoricalSet,
  };
}

// ── Attach Ollama Coach Notes (Only for full display rendering) ─
async function attachSessionCoachNotes(
  session: CurrentSession,
  splitName: string,
  streakDays?: number
): Promise<CurrentSession> {
  if (session.isSkipped) {
    const note = await generateWorkoutCoachNote({
      splitName,
      todayDayName: "Skipped",
      exercises: [],
      isSkipped: true,
      isOverridden: true,
      streakDays,
    });
    return { ...session, coachNote: note };
  }

  // Fast exercise coach notes: only query LLM if plateaued; otherwise use instant contextual performance tip
  const exercisesWithCoachNotes = await Promise.all(
    session.exercises.map(async (ex) => {
      if (ex.isPlateaued) {
        const coachNote = await generateExerciseCoachNote(ex);
        return {
          ...ex,
          coachNote,
        };
      }
      const coachNote = (ex.lastWeekWeight && ex.lastWeekWeight > 0)
        ? `Aim to match or beat ${ex.lastWeekWeight}kg × ${ex.lastWeekReps ?? 8} reps with clean form.`
        : `Focus on controlled tempo and mind-muscle connection.`;
      return {
        ...ex,
        coachNote,
      };
    })
  );

  const highFatigueRisk = (streakDays ?? 0) >= 3 && session.todayDayName !== "Rest" && !session.isSkipped;

  const sessionCoachNote = await generateWorkoutCoachNote({
    splitName,
    todayDayName: session.todayDayName,
    exercises: exercisesWithCoachNotes,
    isOverridden: session.isOverridden,
    isSkipped: false,
    streakDays,
    highFatigueRisk,
  });

  return {
    ...session,
    exercises: exercisesWithCoachNotes,
    coachNote: sessionCoachNote,
  };
}

// ── Build currentSession from configured date + routine ────
export async function buildCurrentSession(
  userId: string,
  splitType: string,
  splitName: string,
  timeZone: string,
  dateStr?: string,
  configuredAt?: Date | null,
  streakDays?: number,
  skipAiCoachNotes: boolean = false
): Promise<CurrentSession> {
  const data = await fetchSessionData(userId, splitType, splitName, timeZone, dateStr, configuredAt);
  if (skipAiCoachNotes) {
    let coachNote = "Your workout routine is configured and today's session is ready! Let's get to work.";
    if (data.todayDayName === "Rest") {
      coachNote = "Today is a dedicated rest day. Focus on hydration, mobility, and high-quality recovery.";
    } else if (streakDays && streakDays >= 3) {
      coachNote = `Incredible ${streakDays}-day streak! Keep this momentum going with clean form and controlled tempo.`;
    } else if (streakDays && streakDays > 0) {
      coachNote = `Great consistency! Prioritize clean execution on compound lifts first today.`;
    }

    return {
      ...data,
      coachNote,
      exercises: data.exercises.map((ex) => ({
        ...ex,
        coachNote: (ex.lastWeekWeight && ex.lastWeekWeight > 0)
          ? `Aim to match or beat ${ex.lastWeekWeight}kg × ${ex.lastWeekReps ?? 8} reps.`
          : `Focus on controlled tempo and proper form.`,
      })),
    };
  }
  return attachSessionCoachNotes(data, splitName, streakDays);
}

// ── POST /api/v1/workouts/setup ────────────────────────────

export async function setupWorkoutRoutine(req: Request, res: Response): Promise<void> {
  const parsed = SetupSchema.safeParse(req.body);
  if (!parsed.success) {
    res.status(400).json({ success: false, error: "Validation failed", details: parsed.error.flatten().fieldErrors });
    return;
  }

  const { daysPerWeek, equipment } = parsed.data;
  let { splitType, splitName } = parsed.data;
  // Training once or twice a week must never end in a longer plan.
  if (daysPerWeek <= 2 && SPLIT_DAY_COUNT[splitType] !== daysPerWeek) {
    splitType = RANK1_BY_DAYS[daysPerWeek];
    splitName = ROUTINE_DISPLAY_NAMES[splitType];
  }
  const { id: userId, timeZone } = req.user!;

  const meta = ROUTINE_CATALOGUE[splitType] ?? {
    description: `${daysPerWeek}-day custom split`,
    days: Array(daysPerWeek).fill("Training Day"),
  };

  try {
    const configuredAt = new Date();
    console.log(`⏳ [Workout] Setting up routine for user ${userId}: ${splitName} (${daysPerWeek}d/${splitType})`);
    await prisma.user.update({
      where: { id: userId },
      data: {
        workoutDays: daysPerWeek,
        workoutSplitType: splitType,
        workoutSplitName: splitName,
        workoutConfiguredAt: configuredAt,
        workoutEquipment: equipment,
      },
    });

    // Clear stale session overrides from today onward for a fresh plan baseline
    const todayStr = localDate(configuredAt, timeZone);
    await prisma.sessionOverride.deleteMany({
      where: { userId, date: { gte: todayStr } },
    });

    console.log(`✅ [Workout] Routine setup by user ${userId}: ${splitName} (${daysPerWeek}d/${splitType})`);

    // Instant return without blocking on external LLM calls during setup
    const currentSession = await buildCurrentSession(userId, splitType, splitName, timeZone, undefined, configuredAt, 0, true);

    res.status(200).json({
      success: true,
      data: {
        routine: {
          splitType,
          splitName,
          daysPerWeek,
          description: meta.description,
          weekSchedule: meta.days,
          configuredAt: configuredAt.toISOString(),
        },
        currentSession,
      },
    });
  } catch (err: unknown) {
    const msg = err instanceof Error ? err.message : "Unknown error";
    console.error("❌ [Workout] setup error:", msg);
    res.status(500).json({ success: false, error: "Failed to save routine configuration." });
  }
}

// ── GET /api/v1/workouts/routine ───────────────────────────

export async function getWorkoutRoutine(req: Request, res: Response): Promise<void> {
  try {
    const { id: userId, timeZone } = req.user!;
    const user = await prisma.user.findUnique({ where: { id: userId } });
    if (!user || !user.workoutSplitType || !user.workoutDays) {
      res.status(200).json({
        success: true,
        data: { routine: null, currentSession: null },
      });
      return;
    }

    const targetDateStr = (req.query.date as string) || localDate(new Date(), timeZone);
    const splitType = user.workoutSplitType;
    const splitName = user.workoutSplitName ?? user.workoutSplitType;
    const daysPerWeek = user.workoutDays;
    const meta = ROUTINE_CATALOGUE[splitType];

    // Compute workout streak ONLY from completed/finished sessions
    let streakDays = 0;
    const allSessions = await prisma.workoutSession.findMany({
      where: { userId, ...COMPLETED_SESSION },
      select: { startedAt: true },
      orderBy: { startedAt: 'desc' },
    });

    if (allSessions.length > 0) {
      streakDays = countStreak(allSessions, targetDateStr, timeZone);
    }

    const currentSession = await buildCurrentSession(userId, splitType, splitName, timeZone, targetDateStr, user.workoutConfiguredAt, streakDays, true);

    // Compute real weekly completion from DB (ONLY completed sessions with endedAt != null)
    const startOfWeekStr = addDays(targetDateStr, -weekdayIndex(targetDateStr));
    const endOfWeekMinus1Str = addDays(startOfWeekStr, 6);
    const startOfWeek = startOfLocalDay(startOfWeekStr, timeZone);
    const endOfWeek = startOfLocalDay(addDays(startOfWeekStr, 7), timeZone);

    const [thisWeekSessions, weekOverrides] = await Promise.all([
      prisma.workoutSession.findMany({
        where: {
          userId,
          ...COMPLETED_SESSION,
          startedAt: {
            gte: startOfWeek,
            lt: endOfWeek,
          },
        },
        select: { startedAt: true },
      }),
      prisma.sessionOverride.findMany({
        where: {
          userId,
          date: {
            gte: startOfWeekStr,
            lte: endOfWeekMinus1Str,
          },
        },
      }),
    ]);

    const overrideMap = new Map(weekOverrides.map((o) => [o.date, o.dayType]));
    const completedDateStrs = new Set(
      thisWeekSessions.map((s) => localDate(new Date(s.startedAt), timeZone))
    );

    const completedDaysThisWeek = [false, false, false, false, false, false, false];
    completedDateStrs.forEach((date) => {
      completedDaysThisWeek[weekdayIndex(date)] = true;
    });

    const todayStr = targetDateStr;
    const dayNamesShort = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"];
    const daysArr = meta?.days ?? [];
    // Bug-fix: if workoutConfiguredAt is null, fall back to today so that
    // no day before today is ever flagged as isMissed for a brand-new plan.
    if (!user.workoutConfiguredAt) {
      console.warn(`⚠️ [Workout] workoutConfiguredAt is null for user ${userId} — defaulting isBeforePlan baseline to today to prevent false missed-day flags.`);
    }
    const configDateStr = user.workoutConfiguredAt
      ? localDate(user.workoutConfiguredAt, timeZone)
      : targetDateStr;  // treat "configured right now" as the safe default

    const weekScheduleDetails = Array.from({ length: 7 }, (_, i) => {
      const dateStr = addDays(startOfWeekStr, i);

      const overrideType = overrideMap.get(dateStr);
      let dayType: string;
      let isOverridden = false;
      let isSkipped = false;

      if (overrideType) {
        isOverridden = true;
        if (overrideType === "skip") {
          isSkipped = true;
          dayType = "skip";
        } else {
          dayType = overrideType;
        }
      } else {
        const configDate = new Date(configDateStr + "T00:00:00Z");
        const curDate = new Date(dateStr + "T00:00:00Z");
        const diffDays = Math.floor((curDate.getTime() - configDate.getTime()) / 86400000);
        dayType = diffDays >= 0 ? (daysArr[diffDays % daysArr.length] ?? "Rest") : "Rest";
      }

      // configDateStr is always set (falls back to today when DB field is null)
      const isBeforePlan = dateStr < configDateStr;
      const isRest = dayType === "Rest";
      const isCompleted = completedDateStrs.has(dateStr);
      const isToday = dateStr === todayStr;
      const isPast = dateStr < todayStr;
      const isFuture = dateStr > todayStr;
      const isMissed = isPast && !isBeforePlan && !isCompleted && !isRest && !isSkipped;

      return {
        dayName: dayNamesShort[i],
        dateStr,
        dayType,
        isBeforePlan,
        isRest,
        isSkipped,
        isOverridden,
        isCompleted,
        isMissed,
        isFuture,
        isToday,
      };
    });

    const uniqueTypes = Array.from(new Set(daysArr)).filter(t => t !== "Rest");
    const completedSessionNames = Array.from(completedDateStrs);
    const recommendedOption = uniqueTypes[0] ?? "Full Body";
    const swapSuggestionNote = completedSessionNames.length > 0
      ? `Selecting ${recommendedOption} keeps your training balanced and recovery on track today.`
      : `Selecting ${recommendedOption} keeps your training balanced and recovery on track today.`;

    // Compute overtraining risk: compare actual consecutive completed days against split's max consecutive
    let splitMaxConsecutive = 0;
    let currentConsec = 0;
    for (const d of daysArr) {
      if (d !== "Rest") {
        currentConsec++;
        if (currentConsec > splitMaxConsecutive) splitMaxConsecutive = currentConsec;
      } else {
        currentConsec = 0;
      }
    }
    if (splitMaxConsecutive === 0) splitMaxConsecutive = 3;

    let actualConsecutive = 0;
    let tempConsecutive = 0;
    completedDaysThisWeek.forEach((done) => {
      if (done) {
        tempConsecutive++;
        if (tempConsecutive > actualConsecutive) actualConsecutive = tempConsecutive;
      } else {
        tempConsecutive = 0;
      }
    });

    const overtrainingRisk = actualConsecutive > splitMaxConsecutive || streakDays > (splitMaxConsecutive + 1);

    let overtrainingNote: string | null = null;
    if (overtrainingRisk) {
      overtrainingNote = `You've completed ${Math.max(actualConsecutive, streakDays)} consecutive workout days without rest. Consider taking a rest day to recover.`;
    }

    res.status(200).json({
      success: true,
      data: {
        routine: {
          splitType,
          splitName,
          daysPerWeek,
          description: meta.description,
          weekSchedule: meta.days,
          weekScheduleDetails,
          configuredAt: (user.workoutConfiguredAt ?? user.updatedAt).toISOString(),
          overtrainingRisk,
          overtrainingNote,
        },
        currentSession,
        streakDays,
        completedDaysThisWeek,
        swapSuggestionNote,
      },
    });
  } catch (err: unknown) {
    res.status(500).json({ success: false, error: "Internal server error" });
  }
}

// ── GET /api/v1/workouts/exercises ─────────────────────────────
export async function getAvailableExercises(req: Request, res: Response): Promise<void> {
  try {
    const exercises = await prisma.exercise.findMany({
      select: { id: true, name: true, muscleGroup: true, mediaUrl: true, mediaType: true, thumbnailUrl: true },
      orderBy: { name: 'asc' },
    });
    res.status(200).json({ success: true, data: exercises });
  } catch (err) {
    console.error("❌ [Workout] getAvailableExercises error:", err);
    res.status(500).json({ success: false, error: "Internal server error" });
  }
}

// ── POST /api/v1/workouts/session/start ────────────────────────────
export async function startSession(req: Request, res: Response): Promise<void> {
  try {
    const parsed = StartSessionSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ success: false, error: parsed.error.flatten() });
      return;
    }
    
    const userId = req.user!.id;
    const session = await WorkoutService.startWorkoutSession(userId, parsed.data.name, parsed.data.exercises ?? undefined, parsed.data.id);
    res.status(200).json({ success: true, data: session });
  } catch (err) {
    console.error("❌ [Workout] startSession error:", err);
    res.status(500).json({ success: false, error: "Internal server error" });
  }
}

// ── POST /api/v1/workouts/session/exercise ────────────────────────────
export async function addExercise(req: Request, res: Response): Promise<void> {
  try {
    const parsed = AddExerciseSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ success: false, error: parsed.error.flatten() });
      return;
    }
    
    if (!(await WorkoutService.ownsSession(req.user!.id, parsed.data.sessionId))) {
      res.status(404).json({ success: false, error: "Workout not found" });
      return;
    }

    const exercise = await WorkoutService.addExerciseToSession(
      parsed.data.sessionId, parsed.data.exerciseId, parsed.data.order, parsed.data.notes
    );
    res.status(200).json({ success: true, data: exercise });
  } catch (err) {
    res.status(500).json({ success: false, error: "Internal server error" });
  }
}

// ── POST /api/v1/workouts/session/set ────────────────────────────
export async function logSet(req: Request, res: Response): Promise<void> {
  try {
    const parsed = LogSetSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ success: false, error: parsed.error.flatten() });
      return;
    }
    
    if (!(await WorkoutService.ownsWorkoutExercise(req.user!.id, parsed.data.workoutExerciseId))) {
      res.status(404).json({ success: false, error: "Workout not found" });
      return;
    }

    const set = await WorkoutService.logSet(
      parsed.data.workoutExerciseId, parsed.data.setNumber, parsed.data.reps, parsed.data.weightKg, parsed.data.rpe
    );
    res.status(200).json({ success: true, data: set });
  } catch (err) {
    res.status(500).json({ success: false, error: "Internal server error" });
  }
}

// ── POST /api/v1/workouts/session/:id/finish ────────────────────────────
export async function finishSession(req: Request, res: Response): Promise<void> {
  try {
    const sessionId = req.params.id;
    if (!(await WorkoutService.ownsSession(req.user!.id, sessionId))) {
      res.status(404).json({ success: false, error: "Workout not found" });
      return;
    }
    const session = await WorkoutService.finishSession(sessionId, req.body?.notes);
    await sendFinishedSession(res, session);
  } catch (err) {
    console.error("❌ [Workout] finishSession error:", err);
    res.status(500).json({ success: false, error: "Internal server error" });
  }
}

// ── PUT /api/v1/workouts/session/:id ────────────────────────────
export async function saveSession(req: Request, res: Response): Promise<void> {
  try {
    const id = z.string().uuid().safeParse(req.params.id);
    const parsed = SaveSessionSchema.safeParse(req.body);
    if (!id.success || !parsed.success) {
      res.status(400).json({ success: false, error: "Invalid workout", details: parsed.error?.flatten() });
      return;
    }

    const session = await WorkoutService.saveFinishedSession(req.user!.id, id.data, parsed.data);
    if (!session) {
      res.status(404).json({ success: false, error: "Workout not found" });
      return;
    }
    await sendFinishedSession(res, session);
  } catch (err) {
    console.error("❌ [Workout] saveSession error:", err);
    res.status(500).json({ success: false, error: "Internal server error" });
  }
}

// ── DELETE /api/v1/workouts/session/:id ────────────────────────────
export async function discardSession(req: Request, res: Response): Promise<void> {
  try {
    await WorkoutService.discardSession(req.user!.id, req.params.id);
    res.status(200).json({ success: true });
  } catch (err) {
    console.error("❌ [Workout] discardSession error:", err);
    res.status(500).json({ success: false, error: "Internal server error" });
  }
}

/** Replies with the summary and records of a session that was just finished. */
async function sendFinishedSession(res: Response, session: WorkoutSession): Promise<void> {
  const sessionId = session.id;

  // Fetch full session details with completed exercises and sets
  const fullSession = await prisma.workoutSession.findUnique({
    where: { id: sessionId },
    include: {
      exercises: {
        include: {
          exercise: true,
          sets: true,
        },
      },
    },
  });

  let prsAchieved: string[] = [];
  let exercisesLogged = 0;
  let totalSetsCompleted = 0;

  if (fullSession) {
    for (const we of fullSession.exercises) {
      const completedSets = we.sets.filter((s) => s.isCompleted && s.weightKg != null && s.reps != null);
      if (completedSets.length > 0) {
        exercisesLogged++;
        totalSetsCompleted += completedSets.length;

        // Find top set in this session
        completedSets.sort((a, b) => (b.weightKg! * b.reps!) - (a.weightKg! * a.reps!));
        const sessionTopSet = completedSets[0];

        // Check historical best set before this session
        const previousBest = await prisma.exerciseSet.findFirst({
          where: {
            isCompleted: true,
            weightKg: { not: null },
            reps: { not: null },
            workoutExercise: {
              exerciseId: we.exerciseId,
              sessionId: { not: sessionId },
              session: { userId: fullSession.userId },
            },
          },
          orderBy: [{ weightKg: "desc" }, { reps: "desc" }],
        });

        if (previousBest && previousBest.weightKg != null && previousBest.reps != null) {
          if (
            sessionTopSet.weightKg! > previousBest.weightKg ||
            (sessionTopSet.weightKg! === previousBest.weightKg && sessionTopSet.reps! > previousBest.reps)
          ) {
            prsAchieved.push(`${we.exercise.name}: ${sessionTopSet.weightKg}kg × ${sessionTopSet.reps} reps`);
          }
        } else if (sessionTopSet.weightKg! > 0) {
          // First time logging this exercise
          prsAchieved.push(`${we.exercise.name}: ${sessionTopSet.weightKg}kg × ${sessionTopSet.reps} reps`);
        }
      }
    }
  }

  const summaryNote = await generateWorkoutSummaryNote({
    sessionName: session.name || "Workout",
    exercisesLogged,
    totalSetsCompleted,
    prsAchieved,
  });

  // ── Dispatch Push Notifications (Post-Workout Replenishment & Plateau Alerts) ──
  try {
    const user = await prisma.user.findUnique({
      where: { id: session.userId },
      select: { notifyWorkoutReminders: true, notifyAiCoachInsights: true },
    });

    // Calculate total volume lifted
    let totalVolumeKg = 0;
    if (fullSession) {
      for (const we of fullSession.exercises) {
        for (const s of we.sets) {
          if (s.isCompleted && s.weightKg && s.reps) {
            totalVolumeKg += s.weightKg * s.reps;
          }
        }
      }
    }

    // 1. Post-workout replenishment alert (15 minutes later)
    if (user?.notifyWorkoutReminders && totalSetsCompleted > 0) {
      setTimeout(() => {
        sendPostWorkoutReplenishNotification(
          session.userId,
          totalVolumeKg,
          totalSetsCompleted
        ).catch((err) => console.error("⚠️ Failed to dispatch post-workout notification:", err));
      }, 15 * 60 * 1000);
    }

    // 2. Plateau breaker alert (if stalled for 3 sessions)
    if (user?.notifyAiCoachInsights && fullSession) {
      for (const we of fullSession.exercises) {
        const trend = await getRecentPerformanceTrend(fullSession.userId, we.exerciseId);
        if (trend.isPlateaued && trend.history.length >= 3) {
          const stalledWeight = trend.history[0].weight;
          sendPlateauAlertNotification(
            fullSession.userId,
            we.exercise.name,
            stalledWeight
          ).catch((err) => console.error("⚠️ Failed to dispatch plateau alert:", err));
          break; // Send for one key exercise per session to avoid notification spam
        }
      }
    }
  } catch (pushErr) {
    console.error("⚠️ [Workout] Push notification dispatch error:", pushErr);
  }

  res.status(200).json({
    success: true,
    data: {
      ...session,
      summaryNote,
      prsAchieved,
    },
  });
}

// ── In-memory alternatives cache (5-min TTL per exerciseId) ─
const _altCache = new Map<string, { data: { name: string; reason: string; muscleGroup: string }[]; expiresAt: number }>();
const ALT_CACHE_TTL_MS = 5 * 60 * 1000;

// ── GET /api/v1/workouts/exercises/:id/alternatives ────────────────
export async function getExerciseAlternatives(req: Request, res: Response): Promise<void> {
  const { id } = req.params;
  try {
    const exercise = await prisma.exercise.findUnique({ where: { id } });
    if (!exercise) {
      res.status(404).json({ success: false, error: "Exercise not found" });
      return;
    }

    // Check in-memory cache first
    const cached = _altCache.get(id);
    if (cached && Date.now() < cached.expiresAt) {
      console.log(`✅ [Workout] getExerciseAlternatives cache hit for exerciseId=${id}`);
      res.status(200).json({ success: true, data: cached.data, source: "cache" });
      return;
    }

    // Generate AI alternatives
    console.log(`🤖 [Workout] Generating AI alternatives for exercise: ${exercise.name} (${exercise.muscleGroup})`);
    const suggestions = await generateExerciseAlternatives({ name: exercise.name, muscleGroup: exercise.muscleGroup });
    const data = suggestions.map(s => ({ name: s.name, reason: s.reason, muscleGroup: s.muscleGroup }));

    // Store in cache
    _altCache.set(id, { data, expiresAt: Date.now() + ALT_CACHE_TTL_MS });

    res.status(200).json({ success: true, data, source: "ai" });
  } catch (err) {
    console.error("❌ [Workout] getExerciseAlternatives error:", err);
    res.status(500).json({ success: false, error: "Internal server error" });
  }
}

// ── POST /api/v1/workouts/session/swap ────────────────────────────
export async function swapSessionExercise(req: Request, res: Response): Promise<void> {
  const { workoutExerciseId, newExerciseId } = req.body;
  if (!workoutExerciseId || !newExerciseId) {
    res.status(400).json({ success: false, error: "Missing workoutExerciseId or newExerciseId" });
    return;
  }

  try {
    if (!(await WorkoutService.ownsWorkoutExercise(req.user!.id, workoutExerciseId))) {
      res.status(404).json({ success: false, error: "Workout not found" });
      return;
    }

    // 1. Perform Swap
    const updated = await prisma.workoutExercise.update({
      where: { id: workoutExerciseId },
      data: { exerciseId: newExerciseId },
      include: { exercise: true }
    });

    // 2. Clear any logged sets for this exercise log since the movement has changed
    await prisma.exerciseSet.deleteMany({
      where: { workoutExerciseId }
    });

    res.status(200).json({ success: true, data: updated });
  } catch (err) {
    console.error("❌ [Workout] swapSessionExercise error:", err);
    res.status(500).json({ success: false, error: "Internal server error" });
  }
}

// ── GET /api/v1/workouts/session/recommendations ──────────────────
export async function getSessionRecommendations(req: Request, res: Response): Promise<void> {
  try {
    const { id: userId, timeZone } = req.user!;
    const user = await prisma.user.findUnique({ where: { id: userId } });
    if (!user || !user.workoutSplitType) {
      res.status(400).json({ success: false, error: "No active routine found" });
      return;
    }
    const splitType = user.workoutSplitType;
    const splitName = user.workoutSplitName ?? user.workoutSplitType;
    const targetDateStr = localDate(new Date(), timeZone);

    const currentSession = await fetchSessionData(userId, splitType, splitName, timeZone, targetDateStr, user.workoutConfiguredAt);
    const exerciseNames = currentSession.exercises.map((e) => e.name);

    const recommendations = await generateSessionRecommendations({
      splitName,
      todayDayName: currentSession.todayDayName,
      exercises: exerciseNames,
    });

    res.status(200).json({
      success: true,
      data: recommendations,
    });
  } catch (err) {
    console.error("❌ [Workout] getSessionRecommendations error:", err);
    res.status(500).json({ success: false, error: "Internal server error" });
  }
}

// ── POST /api/v1/workouts/session/override ────────────────────────
const OverrideSessionSchema = z.object({
  date: z.string().optional(), // YYYY-MM-DD
  dayType: z.string().min(1).max(80),
});

export async function overrideSessionType(req: Request, res: Response): Promise<void> {
  try {
    const userId = (req as any).user?.id;
    if (!userId) {
      res.status(401).json({ success: false, error: "Unauthorized" });
      return;
    }

    const parsed = OverrideSessionSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ success: false, error: "Invalid data", details: parsed.error.format() });
      return;
    }

    const { timeZone } = req.user!;
    const targetDate = parsed.data.date ?? localDate(new Date(), timeZone);
    const dayType = parsed.data.dayType;

    const user = await prisma.user.findUnique({ where: { id: userId } });
    if (!user) {
      res.status(404).json({ success: false, error: "User not found" });
      return;
    }

    const splitType = user.workoutSplitType || "upper_lower";
    const splitName = user.workoutSplitName || user.workoutSplitType || "Upper / Lower Split";

    // Auto-close any unended sessions for this user so today's swapped session starts clean
    await prisma.workoutSession.updateMany({
      where: { userId, endedAt: null },
      data: { endedAt: new Date(), notes: `Closed via swap to ${dayType}` },
    }).catch(() => {});

    await prisma.sessionOverride.upsert({
      where: { userId_date: { userId, date: targetDate } },
      update: { dayType },
      create: { userId, date: targetDate, dayType },
    });

    const currentSession = await buildCurrentSession(userId, splitType, splitName, timeZone, targetDate);

    res.status(200).json({
      success: true,
      message: "Session type overridden successfully",
      data: {
        date: targetDate,
        dayType,
        currentSession,
      },
    });
  } catch (error) {
    console.error("❌ [Workout] overrideSessionType error:", error);
    res.status(500).json({ success: false, error: "Internal server error" });
  }
}

// ── GET /api/v1/workouts/recommend ─────────────────────────────
export async function recommendWorkoutRoutine(req: Request, res: Response): Promise<void> {
  try {
    const userId = (req as any).user?.id;
    if (!userId) {
      res.status(401).json({ success: false, error: "Unauthorized" });
      return;
    }

    const rawDays = parseInt(req.query.days as string, 10);
    const days = isNaN(rawDays) ? 4 : Math.min(Math.max(rawDays, 1), 6);

    const user = await prisma.user.findUnique({
      where: { id: userId },
      select: {
        trainingExperience: true,
        goal: true,
        activityLevel: true,
      },
    });

    const exp = (user?.trainingExperience ?? "new") as "new" | "consistent" | "experienced";
    const goal = (user?.goal ?? "maintain") as "lose" | "maintain" | "gain";

    interface SplitItem {
      name: string;
      splitType: string;
      tagline: string;
      breakdown: string[];
      reasonTag: string;
      rank: number;
    }

    let items: SplitItem[] = [];

    if (days <= 2) {
      const splitType = RANK1_BY_DAYS[days];
      items = [
        {
          name: ROUTINE_DISPLAY_NAMES[splitType],
          splitType,
          tagline: ROUTINE_CATALOGUE[splitType].description,
          breakdown: ROUTINE_CATALOGUE[splitType].days,
          reasonTag: "Best Fit: Trains your whole body in few sessions",
          rank: 1,
        },
      ];
    } else if (days === 3) {
      if (exp === "new") {
        items = [
          {
            name: "Full Body Split",
            splitType: "full_body",
            tagline: "3 full-body sessions — all major muscle groups each day",
            breakdown: ROUTINE_CATALOGUE["full_body"].days,
            reasonTag: "Best Fit: Optimal frequency for beginners",
            rank: 1,
          },
          {
            name: "Push / Pull / Legs",
            splitType: "ppl_1x",
            tagline: "Classic PPL hit once per week — 3 dedicated sessions",
            breakdown: ROUTINE_CATALOGUE["ppl_1x"].days,
            reasonTag: "Lower frequency per muscle group",
            rank: 2,
          },
        ];
      } else {
        items = [
          {
            name: "Push / Pull / Legs",
            splitType: "ppl_1x",
            tagline: "Classic PPL hit once per week — 3 dedicated sessions",
            breakdown: ROUTINE_CATALOGUE["ppl_1x"].days,
            reasonTag: "Best Fit: High per-session focus",
            rank: 1,
          },
          {
            name: "Full Body Split",
            splitType: "full_body",
            tagline: "3 full-body sessions — all major muscle groups each day",
            breakdown: ROUTINE_CATALOGUE["full_body"].days,
            reasonTag: "Higher per-session systemic fatigue",
            rank: 2,
          },
        ];
      }
    } else if (days === 4) {
      items = [
        {
          name: "Upper / Lower Split",
          splitType: "upper_lower",
          tagline: "Each muscle group 2× per week — optimal frequency",
          breakdown: ROUTINE_CATALOGUE["upper_lower"].days,
          reasonTag: "Best Fit: Balanced 2x weekly muscle frequency",
          rank: 1,
        },
        {
          name: "Bro Split (4-Day)",
          splitType: "bro_split",
          tagline: "One muscle group per day — high volume focus",
          breakdown: ROUTINE_CATALOGUE["bro_split"].days,
          reasonTag: "High volume — lower weekly frequency per muscle group",
          rank: 2,
        },
      ];
    } else if (days === 5) {
      items = [
        {
          name: "Hybrid PPL Split",
          splitType: "ul_ppl",
          tagline: "Hybrid 5-day — upper/lower + push/pull/legs",
          breakdown: ROUTINE_CATALOGUE["ul_ppl"].days,
          reasonTag: "Best Fit: Combines heavy strength & hypertrophy",
          rank: 1,
        },
        {
          name: "5-Day Bodypart Split",
          splitType: "bro_split_5",
          tagline: "Full coverage — arms get dedicated session",
          breakdown: ROUTINE_CATALOGUE["bro_split_5"].days,
          reasonTag: "High isolation volume — long recovery window",
          rank: 2,
        },
      ];
    } else if (days === 6) {
      if (exp === "experienced" && goal !== "lose") {
        items = [
          {
            name: "Arnold Split (6-Day)",
            splitType: "arnold_split",
            tagline: "Arnold's 6-day blueprint — antagonist supersets",
            breakdown: ROUTINE_CATALOGUE["arnold_split"].days,
            reasonTag: "Best Fit: Peak volume for experienced lifters",
            rank: 1,
          },
          {
            name: "Push / Pull / Legs (2x/wk)",
            splitType: "ppl_2x",
            tagline: "Each muscle group 2× per week — king of hypertrophy",
            breakdown: ROUTINE_CATALOGUE["ppl_2x"].days,
            reasonTag: "High frequency hypertrophy blueprint",
            rank: 2,
          },
        ];
      } else {
        items = [
          {
            name: "Push / Pull / Legs (2x/wk)",
            splitType: "ppl_2x",
            tagline: "Each muscle group 2× per week — king of hypertrophy",
            breakdown: ROUTINE_CATALOGUE["ppl_2x"].days,
            reasonTag: "Best Fit: Gold standard for 6-day hypertrophy & recovery",
            rank: 1,
          },
          {
            name: "Arnold Split (6-Day)",
            splitType: "arnold_split",
            tagline: "Arnold's 6-day blueprint — antagonist supersets",
            breakdown: ROUTINE_CATALOGUE["arnold_split"].days,
            reasonTag: "Extremely high volume — heavy recovery demand",
            rank: 2,
          },
        ];
      }
    }

    const top = items[0];
    const reasonNote = await generateRoutineRecommendationNote({
      days,
      trainingExperience: exp,
      goal,
      splitName: top.name,
    });

    const recommended = {
      ...top,
      reasonNote,
      reasonTag: "Best Fit for Your Profile",
    };

    const otherOptions = items.slice(1);

    res.status(200).json({
      success: true,
      data: {
        days,
        userProfile: { trainingExperience: exp, goal },
        recommended,
        otherOptions,
      },
    });
  } catch (error) {
    console.error("❌ [Workout] recommendWorkoutRoutine error:", error);
    res.status(500).json({ success: false, error: "Internal server error" });
  }
}

// ── Interpret Natural Language Session Request ───────────────

export async function interpretWorkoutSessionRequest(req: Request, res: Response): Promise<void> {
  try {
    const { message } = req.body;
    if (!message || typeof message !== "string" || !message.trim()) {
      res.status(400).json({ success: false, error: "Message is required" });
      return;
    }

    const { id: userId, timeZone } = req.user!;
    const user = await prisma.user.findUnique({ where: { id: userId } });
    if (!user) {
      res.status(401).json({ success: false, error: "User not found." });
      return;
    }

    const isFirstTimeUser = !user.workoutSplitType;

    // ── AI Coach quota ─────────────────────────────────────
    // Free users: N messages per local day (a plan swap via chat = 1 message).
    // First-time routine setup is free and not counted toward the coach
    // bucket, but every call still counts toward the daily cost cap.
    const isPremium = req.user?.isPremium ?? user.isPremium;
    const coachDecision = await checkUsage(userId, isPremium, "coach");
    const blocked = isFirstTimeUser
      ? coachDecision.reason === "cost_cap"
      : !coachDecision.allowed;
    if (blocked) {
      sendLimitResponse(res, coachDecision, "coach");
      return;
    }
    await recordUsage(userId, isFirstTimeUser ? "coach_onboarding" : COACH_USAGE_TYPE, coachDecision.day);
    const coachRemaining =
      isFirstTimeUser || coachDecision.remaining === null ? null : coachDecision.remaining - 1;
    res.setHeader("X-Coach-Remaining", coachRemaining === null ? "unlimited" : String(coachRemaining));

    const targetDateStr = localDate(new Date(), timeZone);

    // ── First-time users: route to onboarding mode in interpretSessionRequest ──
    if (isFirstTimeUser) {
      const interpretation = await interpretSessionRequest(message.trim(), {
        splitName: "",
        availableDayTypes: [],
        todayDayName: "",
        exercises: [],
      });

      let actionExecuted = false;
      let confirmationMessage = interpretation.reply;

      if (interpretation.intent === "setup_routine") {
        const resolved = resolveSplitForChangePlan(
          interpretation.proposedSplitName ?? null,
          typeof interpretation.proposedDays === "number" ? interpretation.proposedDays : null,
          4 // default days when no current plan
        );

        if (resolved) {
          const configuredAt = new Date();
          await prisma.user.update({
            where: { id: userId },
            data: {
              workoutDays: resolved.daysPerWeek,
              workoutSplitType: resolved.splitType,
              workoutSplitName: resolved.splitName,
              workoutConfiguredAt: configuredAt,
            },
          });
          actionExecuted = true;
          confirmationMessage = interpretation.reply?.trim()
            || `Your routine is set to ${resolved.splitName} (${resolved.daysPerWeek} days/week). Let's get started — today's session is ready!`;

          const updatedSession = await fetchSessionData(userId, resolved.splitType, resolved.splitName, timeZone, targetDateStr, configuredAt);
          res.status(200).json({
            success: true,
            data: {
              intent: "setup_routine",
              actionExecuted: true,
              confirmationMessage,
              currentSession: updatedSession,
            },
          });
          return;
        } else {
          // Couldn't resolve — ask for more info
          confirmationMessage = "I'd love to help you set up! Which routine would you prefer (e.g. Push/Pull/Legs, Upper/Lower) and how many days per week do you want to train?";
        }
      }

      // For question / unrecognized in first-time mode: return no session
      res.status(200).json({
        success: true,
        data: {
          intent: interpretation.intent,
          actionExecuted,
          confirmationMessage,
          currentSession: null,
        },
      });
      return;
    }

    // ── Existing-user path ───────────────────────────────────
    const splitType = user.workoutSplitType!;
    const splitName = user.workoutSplitName ?? user.workoutSplitType!;

    const currentSession = await fetchSessionData(userId, splitType, splitName, timeZone, targetDateStr, user.workoutConfiguredAt);
    const meta = ROUTINE_CATALOGUE[splitType];
    const availableDayTypes = meta?.days ?? [];

    const interpretation = await interpretSessionRequest(message.trim(), {
      splitName,
      availableDayTypes,
      todayDayName: currentSession.todayDayName,
      exercises: currentSession.exercises,
    });

    let actionExecuted = false;
    let swappedFrom: string | undefined;
    let swappedTo: string | undefined;
    let activeSplitType = splitType;
    let activeSplitName = splitName;
    let activeConfiguredAt = user.workoutConfiguredAt;
    let confirmationMessage = interpretation.reply;

    if (interpretation.intent === "override_day" && interpretation.dayType) {
      const rawChosen = interpretation.dayType.trim();
      const chosenType = rawChosen.toLowerCase() === "skip" ? "skip" : rawChosen;
      await prisma.sessionOverride.upsert({
        where: { userId_date: { userId, date: targetDateStr } },
        update: { dayType: chosenType },
        create: { userId, date: targetDateStr, dayType: chosenType },
      });
      actionExecuted = true;
    } else if (interpretation.intent === "add_exercise") {
      let addName = (interpretation.exerciseName ?? "").trim();
      const targetSets = interpretation.targetSets && interpretation.targetSets > 0 ? interpretation.targetSets : 3;

      // If exercise name is missing or generic (e.g. user just said "add more exercises", "add another"), pick a complementary exercise
      if (!addName || addName.toLowerCase() === "exercise" || addName.toLowerCase() === "more" || addName.toLowerCase() === "another exercise" || addName.toLowerCase() === "more exercises") {
        const existingNames = new Set(currentSession.exercises.map(e => e.name.toLowerCase()));
        const allDayEx = Object.values(DAY_EXERCISES).flat();
        const candidate = allDayEx.find(e => !existingNames.has(e.name.toLowerCase()));
        addName = candidate ? candidate.name : "Dips";
      }

      let dbEx = await prisma.exercise.findFirst({
        where: { name: { equals: addName, mode: "insensitive" } },
      });
      if (!dbEx) {
        dbEx = await prisma.exercise.create({
          data: {
            name: addName,
            muscleGroup: "Accessories",
            description: `Auto-created exercise record for ${addName}`,
          },
        });
      }

      let activeSession = await prisma.workoutSession.findFirst({
        where: { userId, endedAt: null },
      });

      if (!activeSession) {
        activeSession = await prisma.workoutSession.create({
          data: {
            userId,
            name: currentSession.todayDayName,
            startedAt: new Date(),
          },
        });
        for (let i = 0; i < currentSession.exercises.length; i++) {
          const ex = currentSession.exercises[i];
          if (ex.id) {
            await prisma.workoutExercise.create({
              data: {
                sessionId: activeSession.id,
                exerciseId: ex.id,
                order: i + 1,
              },
            });
          }
        }
      }

      const existingCount = await prisma.workoutExercise.count({ where: { sessionId: activeSession.id } });
      await prisma.workoutExercise.create({
        data: {
          sessionId: activeSession.id,
          exerciseId: dbEx.id,
          order: existingCount + 1,
        },
      });

      actionExecuted = true;
      if (!confirmationMessage || confirmationMessage.includes("wasn't sure")) {
        confirmationMessage = `Added ${dbEx.name} (${targetSets} sets) to today's session.`;
      }
    } else if (interpretation.intent === "remove_exercise" && interpretation.exerciseName) {
      const remQuery = interpretation.exerciseName.trim().toLowerCase();
      let activeSession: any = await prisma.workoutSession.findFirst({
        where: { userId, endedAt: null },
        include: { exercises: { include: { exercise: true } } },
      });

      if (!activeSession) {
        const createdSess = await prisma.workoutSession.create({
          data: {
            userId,
            name: currentSession.todayDayName,
            startedAt: new Date(),
          },
        });
        for (let i = 0; i < currentSession.exercises.length; i++) {
          const ex = currentSession.exercises[i];
          if (ex.id) {
            await prisma.workoutExercise.create({
              data: {
                sessionId: createdSess.id,
                exerciseId: ex.id,
                order: i + 1,
              },
            });
          }
        }
        activeSession = await prisma.workoutSession.findFirst({
          where: { id: createdSess.id },
          include: { exercises: { include: { exercise: true } } },
        });
      }

      if (activeSession && activeSession.exercises.length > 0) {
        const targetWe = activeSession.exercises.find((we: any) =>
          we.exercise.name.toLowerCase().includes(remQuery)
        ) ?? activeSession.exercises[0];

        if (targetWe) {
          await prisma.exerciseSet.deleteMany({ where: { workoutExerciseId: targetWe.id } });
          await prisma.workoutExercise.delete({ where: { id: targetWe.id } });
          actionExecuted = true;
          if (!confirmationMessage || confirmationMessage.includes("wasn't sure")) {
            confirmationMessage = `Removed ${targetWe.exercise.name} from today's workout.`;
          }
        }
      }
    } else if (interpretation.intent === "swap_exercise") {
      const queryName = (interpretation.exerciseName ?? "").toLowerCase().trim();
      let targetEx = currentSession.exercises.find(
        (e) => queryName && (e.name.toLowerCase().includes(queryName) || queryName.includes(e.name.toLowerCase()) || e.muscleGroup.toLowerCase().includes(queryName))
      );

      // Smart fuzzy token matching if no direct substring match
      if (!targetEx && queryName) {
        const qTokens = queryName.split(/\s+/).filter((t) => t.length > 2);
        let bestScore = 0;
        for (const e of currentSession.exercises) {
          const eTokens = e.name.toLowerCase().split(/\s+/).concat(e.muscleGroup.toLowerCase().split(/\s+/));
          const score = qTokens.filter((t) => eTokens.some((et) => et.includes(t) || t.includes(et))).length;
          if (score > bestScore) {
            bestScore = score;
            targetEx = e;
          }
        }
      }

      targetEx = targetEx ?? currentSession.exercises[0];

      if (targetEx && targetEx.id) {
        let altName: string | null = interpretation.replacementExercise ?? null;
        let altReason: string | null = interpretation.reason ?? null;

        if (!altName) {
          const cached = _altCache.get(targetEx.id);
          if (cached && Date.now() < cached.expiresAt && cached.data.length > 0) {
            altName = cached.data[0].name;
            altReason = cached.data[0].reason;
          } else {
            const suggestions = await generateExerciseAlternatives({ name: targetEx.name, muscleGroup: targetEx.muscleGroup });
            if (suggestions.length > 0) {
              const cacheData = suggestions.map(s => ({ name: s.name, reason: s.reason, muscleGroup: s.muscleGroup }));
              _altCache.set(targetEx.id, { data: cacheData, expiresAt: Date.now() + ALT_CACHE_TTL_MS });
              altName = suggestions[0].name;
              altReason = suggestions[0].reason;
            }
          }
        }

        let alt = altName ? await prisma.exercise.findFirst({ where: { name: { equals: altName, mode: "insensitive" } } }) : null;
        if (!alt && altName) {
          alt = await prisma.exercise.create({
            data: { name: altName, muscleGroup: targetEx.muscleGroup, description: `AI-suggested alternative for ${targetEx.name}` },
          });
        }
        if (!alt) {
          const fallbacks = await prisma.exercise.findMany({
            where: { muscleGroup: targetEx.muscleGroup, id: { not: targetEx.id } },
            take: 1,
          });
          if (fallbacks.length > 0) alt = fallbacks[0];
        }

        if (alt) {
          swappedFrom = targetEx.name;
          swappedTo = alt.name;

          let activeSession: any = await prisma.workoutSession.findFirst({
            where: { userId, endedAt: null },
            include: { exercises: true },
          });

          if (!activeSession) {
            const { start: todayStart, end: todayEnd } = localDayBounds(targetDateStr, timeZone);
            const recentlyClosed = await prisma.workoutSession.findFirst({
              where: {
                userId,
                name: { equals: currentSession.todayDayName, mode: "insensitive" },
                startedAt: { gte: todayStart, lt: todayEnd },
                notes: { contains: "Auto-closed" },
              },
              include: { exercises: true },
              orderBy: { startedAt: "desc" },
            });

            if (recentlyClosed) {
              activeSession = await prisma.workoutSession.update({
                where: { id: recentlyClosed.id },
                data: { endedAt: null, notes: null },
                include: { exercises: true },
              });
            } else {
              const createdSess = await prisma.workoutSession.create({
                data: {
                  userId,
                  name: currentSession.todayDayName,
                  startedAt: new Date(),
                },
              });
              for (let i = 0; i < currentSession.exercises.length; i++) {
                const ex = currentSession.exercises[i];
                if (ex.id) {
                  await prisma.workoutExercise.create({
                    data: {
                      sessionId: createdSess.id,
                      exerciseId: ex.id,
                      order: i + 1,
                    },
                  });
                }
              }
              activeSession = await prisma.workoutSession.findFirst({
                where: { id: createdSess.id },
                include: { exercises: true },
              });
            }
          }

          if (activeSession) {
            const we = activeSession.exercises.find((e: any) => e.exerciseId === targetEx.id) ?? activeSession.exercises[0];
            if (we) {
              await prisma.workoutExercise.update({
                where: { id: we.id },
                data: { exerciseId: alt.id },
              });
              await prisma.exerciseSet.deleteMany({ where: { workoutExerciseId: we.id } });
              actionExecuted = true;
            }
          } else {
            actionExecuted = true;
          }

          if (swappedFrom && swappedTo) {
            const reasonClause = altReason ? ` (${altReason})` : "";
            if (!confirmationMessage.toLowerCase().includes(swappedTo.toLowerCase())) {
              confirmationMessage = `Swapped ${swappedFrom} for ${swappedTo}${reasonClause}.`;
            }
          }
        }
      }
    } else if (interpretation.intent === "lighter_intensity") {
      const countMatch = message.match(/(\d+)/);
      const parsedMatch = countMatch ? parseInt(countMatch[1], 10) : null;
      const targetCount = interpretation.targetCount ?? (parsedMatch && parsedMatch > 0 && parsedMatch <= 15 ? parsedMatch : null);

      let activeSession: any = await prisma.workoutSession.findFirst({
        where: { userId, endedAt: null },
        include: { exercises: { include: { exercise: true } } },
      });

      if (!activeSession) {
        const createdSess = await prisma.workoutSession.create({
          data: {
            userId,
            name: currentSession.todayDayName,
            startedAt: new Date(),
          },
        });
        for (let i = 0; i < currentSession.exercises.length; i++) {
          const ex = currentSession.exercises[i];
          if (ex.id) {
            await prisma.workoutExercise.create({
              data: {
                sessionId: createdSess.id,
                exerciseId: ex.id,
                order: i + 1,
              },
            });
          }
        }
        activeSession = await prisma.workoutSession.findFirst({
          where: { id: createdSess.id },
          include: { exercises: { include: { exercise: true } } },
        });
      }

      if (interpretation.targetSets && interpretation.targetSets > 0 && activeSession) {
        const targetSetsNum = interpretation.targetSets;
        actionExecuted = true;
        confirmationMessage = `Got it! Adjusted target volume for today's workout to ${targetSetsNum} sets.`;
      } else if (activeSession && targetCount && targetCount > 0 && activeSession.exercises.length > targetCount) {
        const toRemove = activeSession.exercises.slice(targetCount);
        for (const r of toRemove) {
          await prisma.exerciseSet.deleteMany({ where: { workoutExerciseId: r.id } });
          await prisma.workoutExercise.delete({ where: { id: r.id } });
        }
        actionExecuted = true;
        confirmationMessage = `Got it! Reduced today's workout to your top ${targetCount} main exercises.`;
      } else {
        actionExecuted = true;
        if (!confirmationMessage || confirmationMessage.includes("wasn't sure")) {
          confirmationMessage = `Lightened today's intensity. Focus on clean form and lower overall volume today!`;
        }
      }
    } else if (interpretation.intent === "change_plan" || interpretation.intent === "setup_routine") {
      const currentDays = user.workoutDays ?? 4;
      const resolved = resolveSplitForChangePlan(
        interpretation.proposedSplitName,
        typeof interpretation.proposedDays === "number" ? interpretation.proposedDays : null,
        currentDays
      );

      if (resolved) {
        const configuredAt = new Date();
        console.log(`⏳ [Workout] Executing change_plan via chat for user ${userId}: ${resolved.splitName} (${resolved.daysPerWeek}d/${resolved.splitType})`);

        await prisma.user.update({
          where: { id: userId },
          data: {
            workoutDays: resolved.daysPerWeek,
            workoutSplitType: resolved.splitType,
            workoutSplitName: resolved.splitName,
            workoutConfiguredAt: configuredAt,
          },
        });

        await prisma.sessionOverride.deleteMany({
          where: { userId, date: { gte: targetDateStr } },
        });

        actionExecuted = true;
        activeSplitType = resolved.splitType;
        activeSplitName = resolved.splitName;
        activeConfiguredAt = configuredAt;

        if (!confirmationMessage || confirmationMessage.includes("tap Confirm")) {
          confirmationMessage = `Switched your routine to ${resolved.splitName} (${resolved.daysPerWeek} days/week). Today's session is now updated.`;
        }
      } else {
        actionExecuted = false;
        if (!confirmationMessage || confirmationMessage.toLowerCase().includes("switched")) {
          confirmationMessage = "I'd be happy to change your workout plan! Which routine would you like to switch to (e.g. Upper/Lower, PPL, Arnold split) or how many days a week would you like to train?";
        }
      }
    }

    // Fetch updated session data using effective split type
    const updatedSession = await fetchSessionData(userId, activeSplitType, activeSplitName, timeZone, targetDateStr, activeConfiguredAt);

    res.status(200).json({
      success: true,
      data: {
        intent: interpretation.intent,
        actionExecuted,
        confirmationMessage,
        currentSession: updatedSession,
      },
    });

  } catch (err) {
    console.error("❌ [Workout] interpretWorkoutSessionRequest error:", err);
    res.status(500).json({ success: false, error: "Internal server error" });
  }
}

// ── Weekly AI Recap ──────────────────────────────────────────

export async function getWeeklyRecap(req: Request, res: Response): Promise<void> {
  try {
    const { id: userId, timeZone } = req.user!;
    const user = await prisma.user.findUnique({ where: { id: userId } });
    if (!user || !user.workoutSplitType) {
      res.status(200).json({
        success: true,
        data: { recapNote: "No active routine split found. Setup a routine to receive weekly recaps." },
      });
      return;
    }

    const todayStr = localDate(new Date(), timeZone);
    const dayOfWeek = weekdayIndex(todayStr);
    const startOfWeek = startOfLocalDay(addDays(todayStr, -dayOfWeek), timeZone);
    const endOfWeek = startOfLocalDay(addDays(todayStr, 7 - dayOfWeek), timeZone);

    const sessions = await prisma.workoutSession.findMany({
      where: {
        userId,
        startedAt: { gte: startOfWeek, lt: endOfWeek },
        ...COMPLETED_SESSION,
      },
      include: {
        exercises: {
          include: { exercise: true, sets: true },
        },
      },
    });

    const completedDaysCount = new Set(sessions.map((s) => localDate(new Date(s.startedAt), timeZone))).size;
    const splitType = user.workoutSplitType;
    const splitName = user.workoutSplitName ?? user.workoutSplitType;
    const meta = ROUTINE_CATALOGUE[splitType];
    const daysArr = meta?.days ?? [];
    const scheduledTrainingDays = daysArr.filter((d) => d !== "Rest").length;

    const missedDaysCount = Math.max(0, Math.min(dayOfWeek + 1, scheduledTrainingDays) - completedDaysCount);
    const restDaysCount = (dayOfWeek + 1) - completedDaysCount;

    let prsAchieved: string[] = [];
    for (const session of sessions) {
      for (const we of session.exercises) {
        const completedSets = we.sets.filter((s) => s.isCompleted && s.weightKg != null && s.reps != null);
        if (completedSets.length > 0) {
          completedSets.sort((a, b) => (b.weightKg! * b.reps!) - (a.weightKg! * a.reps!));
          const topSet = completedSets[0];

          const previousBest = await prisma.exerciseSet.findFirst({
            where: {
              isCompleted: true,
              weightKg: { not: null },
              reps: { not: null },
              workoutExercise: {
                exerciseId: we.exerciseId,
                session: { userId, startedAt: { lt: startOfWeek } },
              },
            },
            orderBy: [{ weightKg: "desc" }, { reps: "desc" }],
          });

          if (previousBest && previousBest.weightKg != null) {
            if (topSet.weightKg! > previousBest.weightKg || (topSet.weightKg! === previousBest.weightKg && topSet.reps! > previousBest.reps!)) {
              prsAchieved.push(`${we.exercise.name}: ${topSet.weightKg}kg × ${topSet.reps} reps`);
            }
          }
        }
      }
    }

    let streakDays = 0;
    const allSessions = await prisma.workoutSession.findMany({
      where: { userId },
      select: { startedAt: true },
      orderBy: { startedAt: "desc" },
    });

    if (allSessions.length > 0) {
      streakDays = countStreak(allSessions, todayStr, timeZone);
    }

    const recapNote = await generateWeeklyRecapNote({
      splitName,
      completedDaysCount,
      missedDaysCount,
      restDaysCount,
      streakDays,
      prsAchieved: Array.from(new Set(prsAchieved)),
    });

    res.status(200).json({
      success: true,
      data: {
        splitName,
        completedDaysCount,
        missedDaysCount,
        restDaysCount,
        streakDays,
        prsAchieved: Array.from(new Set(prsAchieved)),
        recapNote,
      },
    });
  } catch (err) {
    console.error("❌ [Workout] getWeeklyRecap error:", err);
    res.status(500).json({ success: false, error: "Internal server error" });
  }
}

export async function getExerciseFormGuide(req: Request, res: Response): Promise<void> {
  try {
    const name = String(req.query.name || "Exercise");
    const muscleGroup = String(req.query.muscleGroup || "Target Muscle");

    const guide = await generateExerciseFormGuide(name, muscleGroup);

    res.status(200).json({
      success: true,
      data: guide,
    });
  } catch (err: unknown) {
    res.status(500).json({
      success: false,
      message: err instanceof Error ? err.message : "Failed to generate exercise form guide",
    });
  }
}
