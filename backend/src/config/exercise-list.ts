// ============================================================
//  Aura — the exercise list
//  Every exercise the plans and the coach may use, with the kit it needs.
//  Swaps only ever pick from here, so a plan can't hold made-up names.
// ============================================================

/** What the user can train with. No answer (older accounts) means a full gym. */
export const EQUIPMENT_LEVELS = ["gym", "dumbbells", "none"] as const;
export type EquipmentLevel = (typeof EQUIPMENT_LEVELS)[number];

type Kit =
  | "bodyweight"
  | "dumbbells"
  | "bench" // dumbbells plus a bench
  | "bar" // pull-up or dip bars
  | "barbell"
  | "cable"
  | "machine";

type Movement =
  | "squat" | "lunge" | "hinge" | "leg_curl" | "calves"
  | "press" | "incline_press" | "fly" | "overhead_press"
  | "row" | "pulldown" | "side_delts" | "rear_delts" | "upright_row"
  | "biceps" | "triceps" | "core";

export interface ListedExercise {
  name: string;
  muscleGroup: string;
  movement: Movement;
  kit: Kit;
}

const group = (
  movement: Movement,
  muscleGroup: string,
  entries: Array<[name: string, kit: Kit, muscleGroup?: string]>
): ListedExercise[] =>
  entries.map(([name, kit, muscles]) => ({ name, kit, movement, muscleGroup: muscles ?? muscleGroup }));

// Best substitute first within each kit.
export const EXERCISE_LIST: ListedExercise[] = [
  ...group("squat", "Quads", [
    ["Back Squat", "barbell"],
    ["Front Squat", "barbell"],
    ["Goblet Squat", "dumbbells"],
    ["Dumbbell Squat", "dumbbells"],
    ["Dumbbell Sumo Squat", "dumbbells"],
    ["Leg Press", "machine"],
    ["Hack Squats", "machine"],
    ["Smith Squats", "machine"],
    ["Bodyweight Squat", "bodyweight"],
    ["Jump Squat", "bodyweight"],
    ["Wall Sit", "bodyweight"],
  ]),
  ...group("lunge", "Quads · Glutes", [
    ["Lunges", "dumbbells", "Glutes"],
    ["Dumbbell Reverse Lunge", "dumbbells"],
    ["Bulgarian Split Squat", "bench"],
    ["Bodyweight Lunges", "bodyweight"],
    ["Reverse Lunges", "bodyweight"],
  ]),
  ...group("hinge", "Hamstrings", [
    ["Romanian Deadlifts", "barbell"],
    ["Deadlift", "barbell", "Posterior Chain"],
    ["Stiff-Leg Deadlift", "barbell"],
    ["Dumbbell Romanian Deadlift", "dumbbells"],
    ["Single-Leg Dumbbell Deadlift", "dumbbells"],
    ["Dumbbell Hip Thrust", "dumbbells", "Glutes"],
    ["Glute Bridge", "bodyweight", "Glutes"],
    ["Single-Leg Glute Bridge", "bodyweight", "Glutes"],
  ]),
  ...group("leg_curl", "Hamstrings", [
    ["Lying Leg Curl", "machine"],
    ["Seated Leg Curl", "machine"],
    ["Leg Curl", "machine"],
  ]),
  ...group("calves", "Calves", [
    ["Standing Calf Raises", "machine"],
    ["Seated Calf Raises", "machine"],
    ["Dumbbell Calf Raises", "dumbbells"],
    ["Bodyweight Calf Raises", "bodyweight"],
    ["Single-Leg Calf Raises", "bodyweight"],
  ]),
  ...group("press", "Chest", [
    ["Barbell Bench Press", "barbell"],
    ["Dumbbell Bench Press", "bench"],
    ["Dumbbell Floor Press", "dumbbells"],
    ["Push-Ups", "bodyweight"],
    ["Wide Push-Ups", "bodyweight"],
    ["Dips", "bar", "Lower Chest"],
  ]),
  ...group("incline_press", "Upper Chest", [
    ["Incline Dumbbell Press", "bench"],
    ["Incline Barbell Bench Press", "barbell"],
    ["Decline Push-Ups", "bodyweight"],
  ]),
  ...group("fly", "Chest", [
    ["Cable Flyes", "cable"],
    ["Cable Chest Flyes", "cable"],
    ["Pec Deck Machine", "machine"],
    ["Dumbbell Floor Flyes", "dumbbells"],
  ]),
  ...group("overhead_press", "Shoulders", [
    ["Overhead Press", "barbell"],
    ["Dumbbell Shoulder Press", "dumbbells"],
    ["Arnold Press", "dumbbells"],
    ["Neutral Grip Dumbbell Press", "dumbbells"],
    ["Pike Push-Ups", "bodyweight"],
  ]),
  ...group("row", "Back", [
    ["Barbell Row", "barbell"],
    ["Cable Row", "cable"],
    ["Dumbbell Row", "dumbbells"],
    ["Single-Arm Dumbbell Row", "dumbbells", "Mid Back"],
    ["Superman", "bodyweight", "Lower Back"],
    ["Prone T Raise", "bodyweight", "Upper Back"],
  ]),
  ...group("pulldown", "Lats", [
    ["Lat Pulldown", "cable"],
    ["Wide-Grip Lat Pulldown", "cable"],
    ["Pull-Ups", "bar"],
    ["Weighted Pull-Ups", "bar"],
    ["Dumbbell Pullover", "dumbbells"],
    ["Reverse Snow Angels", "bodyweight", "Upper Back"],
    ["Prone Y Raise", "bodyweight", "Upper Back"],
  ]),
  ...group("side_delts", "Side Delts", [
    ["Cable Lateral Raises", "cable"],
    ["Standing Cable Lateral Raises", "cable"],
    ["Dumbbell Lateral Raises", "dumbbells"],
  ]),
  ...group("rear_delts", "Rear Delts", [
    ["Face Pulls", "cable"],
    ["Rear Delt Dumbbell Flyes", "dumbbells"],
    ["Rear Delt Flyes", "dumbbells"],
  ]),
  ...group("upright_row", "Traps · Side Delts", [
    ["Upright Row", "barbell"],
    ["Dumbbell Upright Row", "dumbbells"],
    ["Dumbbell Shrugs", "dumbbells", "Traps"],
  ]),
  ...group("biceps", "Biceps", [
    ["Barbell Curl", "barbell"],
    ["Cable Curl", "cable"],
    ["Dumbbell Curl", "dumbbells"],
    ["Hammer Curl", "dumbbells", "Brachialis"],
    ["Concentration Curl", "dumbbells"],
    ["Incline Dumbbell Curl", "bench"],
  ]),
  ...group("triceps", "Triceps", [
    ["Tricep Pushdown", "cable"],
    ["Overhead Rope Tricep Extension", "cable"],
    ["Overhead Dumbbell Tricep Extension", "dumbbells"],
    ["Dumbbell Tricep Kickback", "dumbbells"],
    ["Skull Crushers", "barbell"],
    ["Close-Grip Bench Press", "barbell"],
    ["Close-Grip Bench", "barbell"],
    ["Diamond Push-Ups", "bodyweight"],
    ["Bodyweight Tricep Extension", "bodyweight"],
  ]),
  ...group("core", "Core", [
    ["Cable Crunch", "cable"],
    ["Hanging Leg Raises", "bar"],
    ["Plank", "bodyweight"],
    ["Dead Bug", "bodyweight"],
    ["Crunches", "bodyweight"],
    ["Lying Leg Raises", "bodyweight"],
    ["Mountain Climbers", "bodyweight"],
    ["Bird Dog", "bodyweight"],
  ]),
];

const AVAILABLE_KIT: Record<EquipmentLevel, readonly Kit[]> = {
  gym: ["bodyweight", "dumbbells", "bench", "bar", "barbell", "cable", "machine"],
  dumbbells: ["dumbbells", "bodyweight"],
  none: ["bodyweight"],
};

// Where to look when nothing with the right kit trains the same movement.
const NEAREST: Record<Movement, Movement[]> = {
  squat: ["lunge", "hinge"],
  lunge: ["squat", "hinge"],
  hinge: ["leg_curl", "lunge"],
  leg_curl: ["hinge", "lunge"],
  calves: ["squat"],
  press: ["incline_press", "fly", "triceps"],
  incline_press: ["press", "fly", "overhead_press"],
  fly: ["press", "incline_press"],
  overhead_press: ["side_delts", "press"],
  row: ["pulldown", "rear_delts"],
  pulldown: ["row", "rear_delts"],
  side_delts: ["overhead_press", "rear_delts", "pulldown"],
  rear_delts: ["row", "pulldown"],
  upright_row: ["side_delts", "rear_delts", "pulldown", "overhead_press"],
  biceps: ["row", "pulldown"],
  triceps: ["press"],
  core: [],
};

const MOVEMENT_BY_MUSCLE: Array<[RegExp, Movement]> = [
  [/calves/i, "calves"],
  [/hamstring|posterior/i, "hinge"],
  [/quad/i, "squat"],
  [/glute|leg/i, "lunge"],
  [/upper chest/i, "incline_press"],
  [/chest/i, "press"],
  [/rear delt/i, "rear_delts"],
  [/side delt/i, "side_delts"],
  [/trap/i, "upright_row"],
  [/shoulder|delt/i, "overhead_press"],
  [/lat/i, "pulldown"],
  [/back/i, "row"],
  [/bicep|brachialis/i, "biceps"],
  [/tricep/i, "triceps"],
];

const WORD_ALIASES: Record<string, string> = {
  db: "dumbbell", bb: "barbell", rdl: "romanian deadlift", ohp: "overhead press",
};

/** The words of an exercise name, so "DB Rows" and "Dumbbell Row" compare equal. */
export function nameWords(name: string): string[] {
  return name
    .toLowerCase()
    .replace(/[-']/g, " ")
    .replace(/[^a-z0-9/&, ]/g, "")
    .replace(/[/&,]/g, " or ") // "A / B" is a choice, not an exercise
    .split(/\s+/)
    .filter(Boolean)
    .flatMap((w) => (WORD_ALIASES[w] ?? w).split(" "))
    .map((w) => (w === "flies" || w === "fly" ? "flye" : w.replace(/(ch|ss|sh)es$/, "$1")))
    .map((w) => (/[^s]s$/.test(w) ? w.slice(0, -1) : w));
}

/**
 * The one listed exercise a name refers to, or null. "bench press" and
 * "DB row" are understood; "Dumbbell equivalents" and "A or B" are not.
 */
export function findListedExercise(name: string | null | undefined): ListedExercise | null {
  const wanted = nameWords(name ?? "");
  if (wanted.length === 0) return null;
  const key = wanted.join(" ");
  const exact = EXERCISE_LIST.find((e) => nameWords(e.name).join(" ") === key);
  if (exact) return exact;

  // Every word must belong to the exercise, and one word alone only counts
  // when it names a movement ("deadlift"), not the kit ("dumbbell").
  if (wanted.length === 1 && /^(dumbbell|barbell|cable|machine|bodyweight|bench|incline|single|seated|standing|press|raise|row|curl)$/.test(key)) {
    return null;
  }
  const matches = EXERCISE_LIST.filter((e) => {
    const own = nameWords(e.name);
    return wanted.every((w) => own.includes(w));
  });
  return matches.sort((a, b) => nameWords(a.name).length - nameWords(b.name).length)[0] ?? null;
}

export function canDoWith(exercise: ListedExercise, equipment: EquipmentLevel): boolean {
  return AVAILABLE_KIT[equipment].includes(exercise.kit);
}

/** One listed exercise that can stand in for [from], or null. */
export function findSubstitute(
  from: { name: string; muscleGroup: string },
  equipment: EquipmentLevel,
  taken: Iterable<string> = []
): ListedExercise | null {
  const listed = findListedExercise(from.name);
  const movement =
    listed?.movement ?? MOVEMENT_BY_MUSCLE.find(([muscle]) => muscle.test(from.muscleGroup))?.[1] ?? "core";
  const skip = new Set([...taken, from.name, listed?.name ?? ""].map((n) => n.toLowerCase()));

  for (const candidate of [movement, ...NEAREST[movement], "core" as const]) {
    const options = EXERCISE_LIST.filter(
      (e) => e.movement === candidate && canDoWith(e, equipment) && !skip.has(e.name.toLowerCase())
    );
    // Different kit first: if one machine is busy, a dumbbell is a surer bet.
    const best = options.find((e) => e.kit !== listed?.kit && e.kit !== "bodyweight") ?? options[0];
    if (best) return best;
  }
  return null;
}

/**
 * Goes through every exercise and replaces the ones that need kit the user
 * doesn't have. Sets are kept as they are, and so is anything [keep] picks.
 */
export function fitToEquipment<T extends { name: string; muscleGroup: string }>(
  exercises: T[],
  equipment: EquipmentLevel,
  keep: (exercise: T) => boolean = () => false
): Array<{ exercise: T; replacement: ListedExercise | null }> {
  const fits = (e: T) => {
    if (keep(e)) return true;
    const listed = findListedExercise(e.name);
    return listed ? canDoWith(listed, equipment) : equipment === "gym";
  };
  const taken = new Set(exercises.filter(fits).map((e) => e.name));
  return exercises.map((exercise) => {
    if (fits(exercise)) return { exercise, replacement: null };
    const replacement = findSubstitute(exercise, equipment, taken);
    if (replacement) taken.add(replacement.name);
    return { exercise, replacement };
  });
}
