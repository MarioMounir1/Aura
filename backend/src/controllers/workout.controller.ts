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
import { canDoWith, EQUIPMENT_LEVELS, EquipmentLevel, EXERCISE_LIST, findListedExercise, findSubstitute, fitToEquipment, ListedExercise, nameWords } from "../config/exercise-list";
import { EquipmentRequest, isForToday, matchExercise, namedExercises, readEquipment, readExerciseCount, readSetCount, readSwap, saysTaken } from "../services/coach-request";
import { COMPLETED_SESSION, WorkoutService } from "../services/workout.service";
import { generateWorkoutCoachNote, generateExerciseCoachNote, generateRoutineRecommendationNote, generateSwapSuggestionNote, generateWorkoutSummaryNote, generateOvertrainingNote, interpretSessionRequest, generateWeeklyRecapNote, extractPlanInfoFromMessage, generateSessionRecommendations, generateExerciseFormGuide } from "../services/coach.service";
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

interface ResolvedPlan {
  splitType: string;
  splitName: string;
  daysPerWeek: number;
}

/**
 * The plan for a split and/or a number of days, or null if neither is known.
 * The days the user can train always win over the split's name, so someone
 * who trains twice a week never ends up with a longer plan.
 */
export function resolvePlan(
  splitName: string | undefined | null,
  days: number | undefined | null
): ResolvedPlan | null {
  const plan = (key: string): ResolvedPlan => ({
    splitType: key,
    splitName: ROUTINE_DISPLAY_NAMES[key] ?? key,
    daysPerWeek: SPLIT_DAY_COUNT[key],
  });
  const wantedDays = days && RANK1_BY_DAYS[days] ? days : null;

  if (splitName) {
    const query = splitName.toLowerCase().replace(/[^a-z0-9 ]/g, " ");
    const tokens = query.split(/\s+/).filter(Boolean);
    const score = (key: string) => {
      const label = `${key} ${ROUTINE_DISPLAY_NAMES[key] ?? ""}`.toLowerCase();
      return tokens.filter((t) => label.includes(t)).length;
    };
    const wantsBoth = /ppl|push/.test(query) && /arn?old|aronld|aronlod/.test(query);
    const keys = wantsBoth ? ["ppl_arnold"] : Object.keys(ROUTINE_CATALOGUE);
    const matches = keys
      .filter((key) => wantsBoth || score(key) > 0)
      .filter((key) => !wantedDays || SPLIT_DAY_COUNT[key] === wantedDays)
      // Without days, a plain "full body" is the usual three-day one.
      .sort((x, y) => score(y) - score(x) || Number(/_\d$/.test(x)) - Number(/_\d$/.test(y)));
    if (matches.length > 0) return plan(matches[0]);
  }
  return wantedDays ? plan(RANK1_BY_DAYS[wantedDays]) : null;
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
    // Workouts from before sets were kept fall back to the plan's.
    const planned = DAY_EXERCISES[todayDayName] ?? [];
    rawList = activeSession.exercises.map((we) => ({
      name: we.exercise.name,
      targetSets: we.targetSets ?? planned.find((e) => e.name === we.exercise.name)?.targetSets ?? 3,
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
      select: { id: true, name: true, muscleGroup: true, mediaUrl: true, mediaType: true, thumbnailUrl: true, description: true },
      orderBy: { name: 'asc' },
    });
    // The coach used to save its own wording ("Dumbbell equivalents") as exercises.
    const real = exercises.filter(
      (e) => !/^(AI-suggested|Auto-created)/.test(e.description ?? "") || findListedExercise(e.name)?.name === e.name
    );
    res.status(200).json({ success: true, data: real.map(({ description, ...e }) => e) });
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

const KIT_REASON: Record<ListedExercise["kit"], string> = {
  bodyweight: "with just your body weight",
  dumbbells: "with dumbbells",
  bench: "with dumbbells and a bench",
  bar: "on a bar",
  barbell: "with a barbell",
  cable: "on a cable machine",
  machine: "on a machine",
};

// ── GET /api/v1/workouts/exercises/:id/alternatives ────────────────
export async function getExerciseAlternatives(req: Request, res: Response): Promise<void> {
  try {
    const [exercise, user] = await Promise.all([
      prisma.exercise.findUnique({ where: { id: req.params.id } }),
      prisma.user.findUnique({ where: { id: req.user!.id }, select: { workoutEquipment: true } }),
    ]);
    if (!exercise) {
      res.status(404).json({ success: false, error: "Exercise not found" });
      return;
    }

    const equipment = equipmentLevel(user?.workoutEquipment) ?? "gym";
    const picked: ListedExercise[] = [];
    while (picked.length < 3) {
      const next = findSubstitute(exercise, equipment, picked.map((e) => e.name));
      if (!next) break;
      picked.push(next);
    }
    const data = await Promise.all(
      picked.map(async (listed) => ({
        id: (await exerciseRecord(listed)).id,
        name: listed.name,
        muscleGroup: listed.muscleGroup,
        reason: `A similar exercise ${KIT_REASON[listed.kit]}.`,
      }))
    );
    res.status(200).json({ success: true, data });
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

    const equipment = equipmentLevel(user.workoutEquipment) ?? "gym";
    const allowed = EXERCISE_LIST.filter((e) => canDoWith(e, equipment) && !exerciseNames.includes(e.name));
    const suggested = await generateSessionRecommendations({
      splitName,
      todayDayName: currentSession.todayDayName,
      exercises: exerciseNames,
      allowed: allowed.map((e) => e.name),
    });
    const recommendations = suggested.flatMap((r) => {
      const listed = allowed.find((e) => e.name.toLowerCase() === r.name.trim().toLowerCase());
      return listed ? [{ name: listed.name, reason: r.reason, muscleGroup: listed.muscleGroup }] : [];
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

// ── What the coach can do to today's workout and the plan ─────
// Every action reports what it really did. The AI only reads the request:
// it never writes exercises, and its wording is never proof of a change.

interface CoachResult {
  done: boolean;
  reply: string;
}
type Say = (en: string, ar: string) => string;

interface CoachContext {
  userId: string;
  message: string;
  session: CurrentSession;
  equipment: EquipmentLevel;
  say: Say;
}

const equipmentLevel = (value: unknown): EquipmentLevel | null =>
  EQUIPMENT_LEVELS.find((e) => e === value) ?? null;

/** The catalogue record of a listed exercise. */
async function exerciseRecord(listed: ListedExercise) {
  return (
    (await prisma.exercise.findFirst({ where: { name: { equals: listed.name, mode: "insensitive" } } })) ??
    (await prisma.exercise.create({ data: { name: listed.name, muscleGroup: listed.muscleGroup } }))
  );
}

/** Today's workout as something that can be edited, started if need be. */
async function openTodaySession({ userId, session }: CoachContext) {
  const include = {
    exercises: { include: { exercise: true, sets: true }, orderBy: { order: "asc" as const } },
  };
  const open = await prisma.workoutSession.findFirst({
    where: { userId, endedAt: null },
    include,
    orderBy: { startedAt: "desc" },
  });
  if (open && (open.exercises.length > 0 || session.exercises.length === 0)) return open;

  const exercises = {
    create: session.exercises.flatMap((ex, order) =>
      ex.id ? [{ exerciseId: ex.id, order, targetSets: ex.targetSets }] : []
    ),
  };
  return open
    ? prisma.workoutSession.update({ where: { id: open.id }, data: { exercises }, include })
    : prisma.workoutSession.create({ data: { userId, name: session.todayDayName, exercises }, include });
}

const setsOf = (session: CurrentSession, name: string): number =>
  session.exercises.find((e) => e.name === name)?.targetSets ?? 3;

const todayList = (session: CurrentSession) => session.exercises.map((e) => e.name).join(", ");

function askWhich({ session, say }: CoachContext): CoachResult {
  return {
    done: false,
    reply:
      session.exercises.length === 0
        ? say("There are no exercises in today's workout, so I didn't change anything.", "لا توجد تمارين في تمرين اليوم، لذلك لم أغيّر شيئاً.")
        : say(
            `Which exercise do you mean? Today you have: ${todayList(session)}.`,
            `أي تمرين تقصد؟ تمارين اليوم: ${todayList(session)}.`
          ),
  };
}

async function swapExercise(
  ctx: CoachContext,
  target: SessionExercise,
  wantedName?: string | null
): Promise<CoachResult> {
  const { message, session, equipment, say } = ctx;
  const inMessage = new Set(nameWords(message));
  const userNamedIt = !!wantedName && nameWords(wantedName).every((w) => inMessage.has(w));
  let wanted = findListedExercise(wantedName);
  if (wanted && !userNamedIt && !canDoWith(wanted, equipment)) wanted = null;

  const today = session.exercises.map((e) => e.name);
  if (wanted && today.includes(wanted.name)) {
    if (userNamedIt) {
      return {
        done: false,
        reply: say(
          `${wanted.name} is already in today's workout, so I didn't change anything.`,
          `${wanted.name} موجود بالفعل في تمرين اليوم، لذلك لم أغيّر شيئاً.`
        ),
      };
    }
    wanted = null;
  }

  const replacement = wanted ?? findSubstitute(target, equipment, today);
  if (!replacement) {
    return {
      done: false,
      reply: say(
        `I couldn't find a good swap for ${target.name}, so I left it in.`,
        `لم أجد بديلاً مناسباً لتمرين ${target.name}، لذلك تركته كما هو.`
      ),
    };
  }

  const open = await openTodaySession(ctx);
  const row = open.exercises.find((e) => e.exercise.name === target.name);
  if (!row) return askWhich(ctx);
  const sets = row.targetSets ?? target.targetSets;
  const logged = row.sets.filter((s) => s.isCompleted).length;
  const record = await exerciseRecord(replacement);
  await prisma.workoutExercise.update({
    where: { id: row.id },
    data: { exerciseId: record.id, targetSets: sets },
  });
  await prisma.exerciseSet.deleteMany({ where: { workoutExerciseId: row.id } });

  const notListed =
    userNamedIt && !wanted
      ? say(`"${wantedName}" isn't one exercise from our list, so I picked the closest one. `, `"${wantedName}" ليس تمريناً من قائمتنا، لذلك اخترت الأقرب. `)
      : "";
  const lost = logged > 0
    ? say(` The ${logged} set(s) you logged for ${target.name} are gone.`, ` تم حذف ${logged} من المجموعات المسجلة لتمرين ${target.name}.`)
    : "";
  return {
    done: true,
    reply:
      notListed +
      say(
        `Swapped ${target.name} for ${replacement.name}. Still ${sets} sets.`,
        `تم استبدال ${target.name} بتمرين ${replacement.name}. ما زالت ${sets} مجموعات.`
      ) +
      lost,
  };
}

/** "The leg press is taken": swaps the exercise the message is about, or asks. */
async function swapTaken(ctx: CoachContext): Promise<CoachResult> {
  const { message, session } = ctx;
  const kitSaid = (["machine", "cable", "barbell"] as const).find((k) => message.toLowerCase().includes(k));
  const onThatKit = session.exercises.filter((e) => findListedExercise(e.name)?.kit === kitSaid);
  const target = matchExercise(session.exercises, message) ?? (kitSaid && onThatKit.length === 1 ? onThatKit[0] : null);
  if (!target) return askWhich(ctx);
  const suggested = namedExercises(message).find((e) => !session.exercises.some((s) => s.name === e.name));
  return swapExercise(ctx, target, suggested?.name);
}

async function addToToday(ctx: CoachContext, name: string | null, sets: number): Promise<CoachResult> {
  const { session, equipment, say } = ctx;
  const today = session.exercises.map((e) => e.name);
  const generic = !name || /^(an?\s+)?(another|more|new|extra|some)?\s*(exercises?|one|more)?$/i.test(name.trim());
  const last = session.exercises[session.exercises.length - 1] ?? { name: "", muscleGroup: "Core" };
  const listed = generic ? findSubstitute(last, equipment, today) : findListedExercise(name);
  if (!listed) {
    return {
      done: false,
      reply: say(
        `I couldn't find ${name ? `"${name}"` : "another exercise"} in our exercise list, so I didn't add anything. Try one exercise, like "add Goblet Squat".`,
        `لم أجد ${name ? `"${name}"` : "تمريناً آخر"} في قائمة التمارين، لذلك لم أضف شيئاً. جرّب تمريناً واحداً مثل Goblet Squat.`
      ),
    };
  }
  if (today.includes(listed.name)) {
    return {
      done: false,
      reply: say(`${listed.name} is already in today's workout.`, `${listed.name} موجود بالفعل في تمرين اليوم.`),
    };
  }
  const open = await openTodaySession(ctx);
  const record = await exerciseRecord(listed);
  await prisma.workoutExercise.create({
    data: {
      sessionId: open.id,
      exerciseId: record.id,
      order: Math.max(-1, ...open.exercises.map((e) => e.order)) + 1,
      targetSets: sets,
    },
  });
  return {
    done: true,
    reply: say(`Added ${listed.name} (${sets} sets) to today's workout.`, `تمت إضافة ${listed.name} (${sets} مجموعات) إلى تمرين اليوم.`),
  };
}

async function removeFromToday(ctx: CoachContext, names: string[]): Promise<CoachResult> {
  const open = await openTodaySession(ctx);
  const ids = open.exercises.filter((e) => names.includes(e.exercise.name)).map((e) => e.id);
  await prisma.workoutExercise.deleteMany({ where: { id: { in: ids } } });
  return {
    done: ids.length > 0,
    reply: ctx.say(
      `Removed ${names.join(", ")} from today's workout. The other exercises keep their sets.`,
      `تمت إزالة ${names.join("، ")} من تمرين اليوم. بقية التمارين تحتفظ بمجموعاتها.`
    ),
  };
}

/** An easier day. Whatever is cut is said, exercise by exercise. */
async function lightenToday(
  ctx: CoachContext,
  request: { exercises: number | null; sets: number | null; only: SessionExercise | null }
): Promise<CoachResult> {
  const { session, say } = ctx;
  if (session.exercises.length === 0) return askWhich(ctx);

  if (request.exercises && !request.sets) {
    const cut = session.exercises.slice(request.exercises).map((e) => e.name);
    return cut.length > 0
      ? removeFromToday(ctx, cut)
      : {
          done: false,
          reply: say(
            `Today's workout already has only ${session.exercises.length} exercises, so I didn't change anything.`,
            `تمرين اليوم يحتوي بالفعل على ${session.exercises.length} تمارين فقط، لذلك لم أغيّر شيئاً.`
          ),
        };
  }

  const open = await openTodaySession(ctx);
  const changes: string[] = [];
  for (const row of open.exercises) {
    const name = row.exercise.name;
    if (request.only && request.only.name !== name) continue;
    const before = row.targetSets ?? setsOf(session, name);
    const after = request.sets ?? (before > 2 ? before - 1 : before);
    if (after === before) continue;
    await prisma.workoutExercise.update({ where: { id: row.id }, data: { targetSets: after } });
    changes.push(`• ${name}: ${before} → ${after}`);
  }
  return changes.length > 0
    ? {
        done: true,
        reply: say(
          `I changed the sets for today only:\n${changes.join("\n")}`,
          `غيّرت عدد المجموعات لتمرين اليوم فقط:\n${changes.join("\n")}`
        ),
      }
    : {
        done: false,
        reply: say("The sets are already like that, so I didn't change anything.", "عدد المجموعات كذلك بالفعل، لذلك لم أغيّر شيئاً."),
      };
}

/** Goes through every exercise, today's and the whole plan's. */
async function changeEquipment(
  ctx: CoachContext,
  splitType: string,
  { equipment, todayOnly }: EquipmentRequest
): Promise<CoachResult> {
  const { userId, session, say } = ctx;
  const wholePlan = !todayOnly || equipment === "gym";
  if (wholePlan) {
    await prisma.user.update({ where: { id: userId }, data: { workoutEquipment: equipment } });
  }

  const planChanges = (day: string) => {
    const after = exercisesForDay(day, equipment);
    return exercisesForDay(day, ctx.equipment).flatMap((before, i) =>
      before.name === after[i].name ? [] : [{ from: before.name, to: after[i].name }]
    );
  };
  const started = await prisma.workoutSession.count({
    where: { userId, endedAt: null, exercises: { some: {} } },
  });

  let changes: { from: string; to: string }[] = [];
  const stuck: string[] = [];
  const alreadyDone: string[] = [];
  if (equipment !== "gym" && (todayOnly || started > 0)) {
    const open = await openTodaySession(ctx);
    const rows = open.exercises.map((row) => ({ row, name: row.exercise.name, muscleGroup: row.exercise.muscleGroup }));
    const isDone = (e: (typeof rows)[number]) => e.row.sets.some((s) => s.isCompleted);
    for (const { exercise, replacement } of fitToEquipment(rows, equipment, isDone)) {
      const listed = findListedExercise(exercise.name);
      if (!replacement) {
        if (listed && canDoWith(listed, equipment)) continue;
        (isDone(exercise) ? alreadyDone : stuck).push(exercise.name);
        continue;
      }
      const record = await exerciseRecord(replacement);
      await prisma.workoutExercise.update({
        where: { id: exercise.row.id },
        data: { exerciseId: record.id, targetSets: exercise.row.targetSets ?? setsOf(session, exercise.name) },
      });
      changes.push({ from: exercise.name, to: replacement.name });
    }
  } else if (started === 0) {
    changes = planChanges(session.todayDayName);
  }

  const otherDays = [...new Set(ROUTINE_CATALOGUE[splitType]?.days ?? [])].filter((d) => d !== session.todayDayName);
  const others = wholePlan ? otherDays.flatMap(planChanges).length : 0;

  const what = {
    gym: say("a full gym", "نادٍ كامل"),
    dumbbells: say("only dumbbells", "دمبلز فقط"),
    none: say("no equipment", "بدون معدات"),
  }[equipment];
  const parts = [
    say(`Got it: ${what}.`, `حسناً: ${what}.`),
    changes.length > 0
      ? say("I checked every exercise and changed these today:", "راجعت كل التمارين وغيّرت هذه اليوم:") +
        `\n${changes.map((c) => `• ${c.from} → ${c.to}`).join("\n")}\n` +
        say("The sets stay the same.", "عدد المجموعات لم يتغيّر.")
      : session.exercises.length > 0
        ? say("I checked every exercise and nothing had to change today.", "راجعت كل التمارين ولا حاجة لأي تغيير اليوم.")
        : "",
    stuck.length > 0 ? say(`I have no swap for ${stuck.join(", ")}: skip it.`, `لا بديل لدي لتمرين ${stuck.join("، ")}: يمكنك تخطيه.`) : "",
    alreadyDone.length > 0
      ? say(`I left ${alreadyDone.join(", ")} because you already logged sets for it.`, `تركت ${alreadyDone.join("، ")} لأنك سجلت مجموعات له.`)
      : "",
    others > 0
      ? say(`On your other days I changed ${others} exercise${others === 1 ? "" : "s"} the same way.`, `وغيّرت ${others} من تمارين أيامك الأخرى بالطريقة نفسها.`)
      : "",
    wholePlan ? "" : say("This is for today only.", "هذا لليوم فقط."),
  ];
  return { done: true, reply: parts.filter(Boolean).join(" ") };
}

async function savePlan(userId: string, plan: ResolvedPlan, equipment?: EquipmentLevel): Promise<Date> {
  const configuredAt = new Date();
  await prisma.user.update({
    where: { id: userId },
    data: {
      workoutDays: plan.daysPerWeek,
      workoutSplitType: plan.splitType,
      workoutSplitName: plan.splitName,
      workoutConfiguredAt: configuredAt,
      workoutEquipment: equipment,
    },
  });
  return configuredAt;
}

function planReply(say: Say, plan: ResolvedPlan, equipment?: EquipmentLevel): string {
  const days = plan.daysPerWeek;
  const kit = !equipment || equipment === "gym"
    ? ""
    : equipment === "dumbbells"
      ? say(" Every exercise can be done with only dumbbells.", " كل التمارين يمكن أداؤها بالدمبلز فقط.")
      : say(" Every exercise can be done with no equipment.", " كل التمارين يمكن أداؤها بدون معدات.");
  return (
    say(
      `Your plan is now ${plan.splitName}, ${days} day${days === 1 ? "" : "s"} a week.`,
      `خطتك الآن ${plan.splitName}، ${days} أيام في الأسبوع.`
    ) + kit
  );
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
    const text = message.trim();
    const say: Say = (en, ar) => (/[\u0600-\u06FF]/.test(text) ? ar : en);
    const askedEquipment = readEquipment(text);
    const reply = (intent: string, result: CoachResult, session: CurrentSession | null) =>
      res.status(200).json({
        success: true,
        data: { intent, actionExecuted: result.done, confirmationMessage: result.reply, currentSession: session },
      });

    // ── First-time users: set the plan up in the chat ──────────
    if (isFirstTimeUser) {
      const planInfo = extractPlanInfoFromMessage(text);
      if (askedEquipment) {
        await prisma.user.update({ where: { id: userId }, data: { workoutEquipment: askedEquipment.equipment } });
        if (!planInfo.proposedDays && !planInfo.proposedSplitName) {
          const done = say("Got it. How many days a week do you want to train, from 1 to 6?", "حسناً. كم يوماً في الأسبوع تريد التدريب، من 1 إلى 6؟");
          reply("set_equipment", { done: false, reply: done }, null);
          return;
        }
      }
      const interpretation = await interpretSessionRequest(text, {
        splitName: "",
        availableDayTypes: [],
        todayDayName: "",
        exercises: [],
      });
      if (interpretation.intent !== "setup_routine") {
        reply(interpretation.intent, { done: false, reply: interpretation.reply }, null);
        return;
      }
      const plan = resolvePlan(interpretation.proposedSplitName, interpretation.proposedDays);
      // Full body comes in 1, 2 and 3 days, so the name alone isn't enough.
      if (!plan || (!interpretation.proposedDays && plan.splitType.startsWith("full_body"))) {
        const ask = say("How many days a week do you want to train, from 1 to 6?", "كم يوماً في الأسبوع تريد التدريب، من 1 إلى 6؟");
        reply("setup_routine", { done: false, reply: ask }, null);
        return;
      }
      const equipment = askedEquipment?.equipment ?? equipmentLevel(user.workoutEquipment) ?? undefined;
      const configuredAt = await savePlan(userId, plan, equipment);
      const session = await fetchSessionData(userId, plan.splitType, plan.splitName, timeZone, targetDateStr, configuredAt);
      reply("setup_routine", { done: true, reply: planReply(say, plan, equipment) }, session);
      return;
    }

    // ── Existing-user path ───────────────────────────────────
    let splitType = user.workoutSplitType!;
    let splitName = user.workoutSplitName ?? splitType;
    let configuredAt = user.workoutConfiguredAt;
    const session = await fetchSessionData(userId, splitType, splitName, timeZone, targetDateStr, configuredAt);
    const ctx: CoachContext = {
      userId,
      message: text,
      session,
      equipment: equipmentLevel(user.workoutEquipment) ?? "gym",
      say,
    };
    const finish = async (intent: string, result: CoachResult) =>
      reply(
        intent,
        result,
        result.done
          ? await fetchSessionData(userId, splitType, splitName, timeZone, targetDateStr, configuredAt)
          : session
      );

    // Clear requests don't need the AI, and must not depend on its mood.
    const planInfo = extractPlanInfoFromMessage(text);
    const newPlan =
      planInfo.proposedSplitName !== undefined ||
      (planInfo.proposedDays !== undefined && planInfo.proposedDays !== user.workoutDays);
    if (askedEquipment && !newPlan) {
      await finish("set_equipment", await changeEquipment(ctx, splitType, askedEquipment));
      return;
    }
    const swap = readSwap(text);
    const swapFrom = swap && findListedExercise(swap.to) ? matchExercise(session.exercises, swap.from) : null;
    if (swap && swapFrom) {
      await finish("swap_exercise", await swapExercise(ctx, swapFrom, swap.to));
      return;
    }
    if (saysTaken(text) && (matchExercise(session.exercises, text) || /machine|cable|bench|rack|barbell|equipment/i.test(text))) {
      await finish("swap_exercise", await swapTaken(ctx));
      return;
    }

    const ai = await interpretSessionRequest(text, {
      splitName,
      availableDayTypes: ROUTINE_CATALOGUE[splitType]?.days ?? [],
      todayDayName: session.todayDayName,
      exercises: session.exercises,
    });
    const target = matchExercise(session.exercises, ai.exerciseName || text);
    const validSets = (n: number | null | undefined) =>
      typeof n === "number" && Number.isInteger(n) && n >= 1 && n <= 10 ? n : null;

    switch (ai.intent) {
      case "set_equipment": {
        const equipment = equipmentLevel(ai.equipment);
        await finish(
          ai.intent,
          equipment
            ? await changeEquipment(ctx, splitType, { equipment, todayOnly: isForToday(text) })
            : { done: false, reply: say("What can you train with: a gym, only dumbbells, or no equipment?", "بماذا يمكنك التدريب: نادٍ، دمبلز فقط، أم بدون معدات؟") }
        );
        return;
      }
      case "swap_exercise":
        await finish(ai.intent, target ? await swapExercise(ctx, target, ai.replacementExercise ?? swap?.to) : askWhich(ctx));
        return;
      case "add_exercise":
        await finish(ai.intent, await addToToday(ctx, ai.exerciseName ?? null, readSetCount(text) ?? validSets(ai.targetSets) ?? 3));
        return;
      case "remove_exercise":
        await finish(ai.intent, target ? await removeFromToday(ctx, [target.name]) : askWhich(ctx));
        return;
      case "lighter_intensity":
        await finish(
          ai.intent,
          await lightenToday(ctx, {
            exercises: readExerciseCount(text) ?? validSets(ai.targetCount),
            sets: readSetCount(text) ?? validSets(ai.targetSets),
            only: ai.exerciseName ? target : null,
          })
        );
        return;
      case "override_day": {
        const wanted = (ai.dayType ?? "").trim().toLowerCase();
        const dayType = ["skip", "Rest", ...Object.keys(DAY_EXERCISES)].find((d) => d.toLowerCase() === wanted);
        if (!dayType) {
          const days = [...new Set(ROUTINE_CATALOGUE[splitType]?.days ?? [])].join(", ");
          await finish(ai.intent, { done: false, reply: say(`Which day do you want today: ${days}?`, `أي يوم تريد اليوم: ${days}؟`) });
          return;
        }
        await prisma.sessionOverride.upsert({
          where: { userId_date: { userId, date: targetDateStr } },
          update: { dayType },
          create: { userId, date: targetDateStr, dayType },
        });
        await finish(ai.intent, { done: true, reply: ai.reply });
        return;
      }
      case "change_plan":
      case "setup_routine": {
        const days = ai.proposedDays ?? null;
        const currentDays = user.workoutDays ?? null;
        const isFullBody = /full\s*-?body/i.test(ai.proposedSplitName ?? "");
        // Someone who trains once or twice a week keeps that number.
        const trainsLittle = currentDays !== null && currentDays <= 2;
        const plan = resolvePlan(ai.proposedSplitName, days ?? (trainsLittle && isFullBody ? currentDays : null));
        if (!plan) {
          await finish(ai.intent, {
            done: false,
            reply: say(
              "Which plan would you like (for example Full Body, Upper/Lower or Push/Pull/Legs), and how many days a week, from 1 to 6?",
              "أي خطة تريد (مثل Full Body أو Upper/Lower أو Push/Pull/Legs)، وكم يوماً في الأسبوع من 1 إلى 6؟"
            ),
          });
          return;
        }
        if (!days && trainsLittle && plan.daysPerWeek > 2) {
          await finish(ai.intent, {
            done: false,
            reply: say(
              `${plan.splitName} needs ${plan.daysPerWeek} days a week and you train ${currentDays}, so I didn't change your plan. To switch, say "${plan.splitName}, ${plan.daysPerWeek} days a week".`,
              `خطة ${plan.splitName} تحتاج ${plan.daysPerWeek} أيام في الأسبوع وأنت تتدرب ${currentDays}، لذلك لم أغيّر خطتك.`
            ),
          });
          return;
        }
        const equipment = askedEquipment?.equipment;
        configuredAt = await savePlan(userId, plan, equipment);
        splitType = plan.splitType;
        splitName = plan.splitName;
        await prisma.sessionOverride.deleteMany({ where: { userId, date: { gte: targetDateStr } } });
        if (askedEquipment) {
          // A workout already started today has to fit the equipment too.
          const now = await fetchSessionData(userId, splitType, splitName, timeZone, targetDateStr, configuredAt);
          await changeEquipment({ ...ctx, session: now }, splitType, askedEquipment);
        }
        await finish(ai.intent, { done: true, reply: planReply(say, plan, equipment ?? ctx.equipment) });
        return;
      }
      default:
        await finish(ai.intent, { done: false, reply: ai.reply });
    }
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
