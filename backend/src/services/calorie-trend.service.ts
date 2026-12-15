// ============================================================
//  Weight-trend calorie suggestion
//  Estimates real maintenance calories from what the user ate and how
//  their weight moved, then proposes a daily goal for their aim.
//  Pure functions: no database, no clock.
// ============================================================

export type Goal = "lose" | "maintain" | "gain";

export interface WeighIn {
  date: Date;
  weightKg: number;
}

export interface TrendInput {
  weighIns: WeighIn[];
  /** Calories per day for each day that has meals logged. */
  dailyCalories: number[];
  goal: Goal;
  currentGoal: number;
  weightKg: number;
}

export type TrendMissing = "weigh_ins" | "weigh_in_span" | "logged_days" | "plausible_data";

export type TrendResult =
  | { status: "insufficient_data"; missing: TrendMissing[] }
  | {
      status: "on_track" | "ready";
      currentGoal: number;
      suggestedGoal: number;
      estimatedMaintenance: number;
      avgIntake: number;
      weeklyChangeKg: number;
      daysLogged: number;
    };

export const KCAL_PER_KG = 7700;
export const MIN_WEIGH_INS = 3;
export const MIN_SPAN_DAYS = 14;
export const MIN_LOGGED_DAYS = 14;
/** A day logging less than this is treated as incomplete, not as fasting. */
export const MIN_COMPLETE_DAY_KCAL = 800;
export const MIN_GOAL_KCAL = 1200;
export const MAX_STEP_KCAL = 250;
/** Differences smaller than this are not worth interrupting the user for. */
export const ON_TRACK_BAND_KCAL = 100;

const DAY_MS = 86_400_000;

/** Least-squares weight change per day, over the weigh-ins. */
function slopeKgPerDay(weighIns: WeighIn[]): number {
  const t0 = weighIns[0].date.getTime();
  const xs = weighIns.map((w) => (w.date.getTime() - t0) / DAY_MS);
  const ys = weighIns.map((w) => w.weightKg);
  const n = xs.length;
  const mx = xs.reduce((a, b) => a + b, 0) / n;
  const my = ys.reduce((a, b) => a + b, 0) / n;
  let num = 0;
  let den = 0;
  for (let i = 0; i < n; i++) {
    num += (xs[i] - mx) * (ys[i] - my);
    den += (xs[i] - mx) ** 2;
  }
  return den === 0 ? 0 : num / den;
}

/** Daily calories to add (or remove) to move about 0.5% of bodyweight a week down, 0.25% up. */
function goalAdjustment(goal: Goal, weightKg: number): number {
  if (goal === "maintain") return 0;
  const weeklyFraction = goal === "lose" ? 0.005 : 0.0025;
  const perDay = (weightKg * weeklyFraction * KCAL_PER_KG) / 7;
  return goal === "lose"
    ? -Math.min(750, Math.max(200, perDay))
    : Math.min(400, Math.max(150, perDay));
}

const round10 = (n: number) => Math.round(n / 10) * 10;

export function computeCalorieSuggestion(input: TrendInput): TrendResult {
  const weighIns = [...input.weighIns].sort((a, b) => a.date.getTime() - b.date.getTime());
  const completeDays = input.dailyCalories.filter((c) => c >= MIN_COMPLETE_DAY_KCAL);

  const missing: TrendMissing[] = [];
  if (weighIns.length < MIN_WEIGH_INS) missing.push("weigh_ins");
  const spanDays =
    weighIns.length > 1
      ? (weighIns[weighIns.length - 1].date.getTime() - weighIns[0].date.getTime()) / DAY_MS
      : 0;
  if (weighIns.length >= MIN_WEIGH_INS && spanDays < MIN_SPAN_DAYS) missing.push("weigh_in_span");
  if (completeDays.length < MIN_LOGGED_DAYS) missing.push("logged_days");
  if (missing.length > 0) return { status: "insufficient_data", missing };

  const avgIntake = completeDays.reduce((a, b) => a + b, 0) / completeDays.length;
  const slope = slopeKgPerDay(weighIns);
  const maintenance = avgIntake - slope * KCAL_PER_KG;

  // A maintenance figure outside this range means the logs or weigh-ins are unreliable.
  if (maintenance < 1000 || maintenance > 5000) {
    return { status: "insufficient_data", missing: ["plausible_data"] };
  }

  const wanted = maintenance + goalAdjustment(input.goal, input.weightKg);
  const stepped = Math.min(
    input.currentGoal + MAX_STEP_KCAL,
    Math.max(input.currentGoal - MAX_STEP_KCAL, wanted),
  );
  const suggestedGoal = round10(Math.max(MIN_GOAL_KCAL, stepped));

  return {
    status: Math.abs(suggestedGoal - input.currentGoal) < ON_TRACK_BAND_KCAL ? "on_track" : "ready",
    currentGoal: input.currentGoal,
    suggestedGoal,
    estimatedMaintenance: round10(maintenance),
    avgIntake: Math.round(avgIntake),
    weeklyChangeKg: Math.round(slope * 7 * 100) / 100,
    daysLogged: completeDays.length,
  };
}
