import type { Prisma } from "@prisma/client";
import prisma from "./prisma.service";
import { EXERCISE_LIST } from "../config/exercise-list";

/**
 * Sessions that count as a workout done. Abandoned sessions are closed
 * automatically, and only count if a set was actually logged in them.
 */
export const COMPLETED_SESSION = {
  endedAt: { not: null },
  OR: [
    { notes: null },
    {
      AND: [
        { notes: { not: { startsWith: "Auto-closed" } } },
        { notes: { not: { startsWith: "Closed via swap" } } },
      ],
    },
    { exercises: { some: { sets: { some: { isCompleted: true } } } } },
  ],
} satisfies Prisma.WorkoutSessionWhereInput;

export interface FinishedWorkout {
  name: string;
  startedAt: Date;
  endedAt: Date;
  notes?: string;
  exercises: Array<{
    id?: string | null;
    name: string;
    muscleGroup?: string | null;
    sets: Array<{ setNumber: number; reps: number; weightKg: number }>;
  }>;
}

/**
 * Puts every listed exercise in the catalogue. The app only knows the
 * exercises it loaded from there, so one that is first saved when somebody
 * swaps to it would show up in their workout without its name.
 */
export async function addMissingExercises(): Promise<void> {
  const known = new Set(
    (await prisma.exercise.findMany({ select: { name: true } })).map((e) => e.name.toLowerCase())
  );
  const missing = EXERCISE_LIST.filter((e) => !known.has(e.name.toLowerCase()));
  if (missing.length === 0) return;
  await prisma.exercise.createMany({
    // The seed's ids, so two servers starting at once can't add them twice.
    data: missing.map(({ name, muscleGroup }) => ({
      id: `seed-ex-${name.toLowerCase().replace(/\s+/g, "-").replace(/[^a-z0-9-]/g, "")}`,
      name,
      muscleGroup,
    })),
    skipDuplicates: true,
  });
  console.log(`✅ [Workout] Added ${missing.length} exercises to the catalogue`);
}

/** Catalogue id for each exercise, adding the ones the catalogue doesn't have. */
async function resolveExerciseIds(
  exercises: Array<{ id?: string | null; name: string; muscleGroup?: string | null }>
): Promise<string[]> {
  const givenIds = exercises.flatMap((ex) => (ex.id ? [ex.id] : []));
  const known = new Set(
    givenIds.length === 0
      ? []
      : (
          await prisma.exercise.findMany({
            where: { id: { in: givenIds } },
            select: { id: true },
          })
        ).map((ex) => ex.id)
  );

  const ids: string[] = [];
  for (const ex of exercises) {
    if (ex.id && known.has(ex.id)) {
      ids.push(ex.id);
      continue;
    }
    const dbEx =
      (await prisma.exercise.findFirst({ where: { name: ex.name } })) ??
      (await prisma.exercise.create({
        data: { name: ex.name, muscleGroup: ex.muscleGroup || "Other" },
      }));
    ids.push(dbEx.id);
  }
  return ids;
}

export class WorkoutService {
  static async ownsSession(userId: string, sessionId: string): Promise<boolean> {
    return (await prisma.workoutSession.count({ where: { id: sessionId, userId } })) > 0;
  }

  static async ownsWorkoutExercise(userId: string, workoutExerciseId: string): Promise<boolean> {
    return (
      (await prisma.workoutExercise.count({
        where: { id: workoutExerciseId, session: { userId } },
      })) > 0
    );
  }

  /**
   * Start a new gym workout session. The app may choose the id, so it can
   * finish or discard the workout even if this response never reaches it.
   */
  static async startWorkoutSession(
    userId: string,
    name: string,
    exercises: Array<{ id?: string | null; name: string; muscleGroup?: string | null; targetSets?: number }> = [],
    id?: string
  ) {
    const exerciseIds = await resolveExerciseIds(exercises);
    return prisma.workoutSession.create({
      data: {
        id,
        userId,
        name,
        exercises: {
          create: exerciseIds.map((exerciseId, order) => ({
            exerciseId,
            order,
            targetSets: exercises[order].targetSets,
          })),
        },
      },
      include: {
        exercises: true,
      },
    });
  }

  /**
   * Store a finished workout exactly as the phone has it, replacing whatever
   * was logged for it so far. Returns null if the id is someone else's.
   */
  static async saveFinishedSession(userId: string, id: string, workout: FinishedWorkout) {
    const existing = await prisma.workoutSession.findUnique({
      where: { id },
      select: { userId: true },
    });
    if (existing && existing.userId !== userId) return null;

    const exerciseIds = await resolveExerciseIds(workout.exercises);
    const data = {
      name: workout.name,
      startedAt: workout.startedAt,
      endedAt: workout.endedAt,
      notes: workout.notes,
      exercises: {
        create: workout.exercises.map((ex, order) => ({
          exerciseId: exerciseIds[order],
          order,
          sets: { create: ex.sets.map((set) => ({ ...set, isCompleted: true })) },
        })),
      },
    };

    const [, session] = await prisma.$transaction([
      prisma.workoutExercise.deleteMany({ where: { sessionId: id, session: { userId } } }),
      existing
        ? prisma.workoutSession.update({ where: { id, userId }, data })
        : prisma.workoutSession.create({ data: { ...data, id, userId } }),
    ]);
    return session;
  }

  /** Remove a session and everything in it. Fine if it is already gone. */
  static async discardSession(userId: string, id: string): Promise<void> {
    await prisma.workoutSession.deleteMany({ where: { id, userId } });
  }

  /**
   * Add an exercise to an ongoing session
   */
  static async addExerciseToSession(sessionId: string, exerciseId: string, order: number, notes?: string) {
    return prisma.workoutExercise.create({
      data: {
        sessionId,
        exerciseId,
        order,
        notes,
      },
    });
  }

  /**
   * Log a single set (weight, reps, rpe)
   */
  static async logSet(workoutExerciseId: string, setNumber: number, reps?: number, weightKg?: number, rpe?: number) {
    const existing = await prisma.exerciseSet.findFirst({
      where: { workoutExerciseId, setNumber }
    });

    if (existing) {
      return prisma.exerciseSet.update({
        where: { id: existing.id },
        data: {
          reps,
          weightKg,
          rpe,
          isCompleted: true,
        },
      });
    }

    return prisma.exerciseSet.create({
      data: {
        workoutExerciseId,
        setNumber,
        reps,
        weightKg,
        rpe,
        isCompleted: true,
      },
    });
  }

  /**
   * Finish the workout session
   */
  static async finishSession(sessionId: string, notes?: string) {
    return prisma.workoutSession.update({
      where: { id: sessionId },
      data: {
        endedAt: new Date(),
        notes,
      },
    });
  }
}
