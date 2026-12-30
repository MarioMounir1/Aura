// ============================================================
//  Aura — what the user asked the coach for
//  Read straight from the message where the words are clear, so these
//  requests work the same every time, with or without the AI.
// ============================================================

import { EquipmentLevel, EXERCISE_LIST, findListedExercise, ListedExercise, nameWords } from "../config/exercise-list";

export interface EquipmentRequest {
  equipment: EquipmentLevel;
  /** Only for today's workout, not the whole plan. */
  todayOnly: boolean;
}

const OWN = String.raw`(?:have|got|own|with|access to|use|using)`;
const FILLER = String.raw`(?:(?:a|an|the|my|some|few|pair|pairs|set|of|two|light|heavy|\d+)\s+)*`;
// "only dumbbell press" is about one exercise, "only dumbbells" about the kit.
const DUMBBELLS = String.raw`(?:dumb+el+s?|dbs?)\b(?!\s+(?:press|row|curl|squat|lunge|fl[yi]|deadlift|shrug|raise|pull|kick|bench|shoulder|floor|lateral|or\b|and\b|&))`;

const HAS_ONLY_DUMBBELLS = [
  new RegExp(String.raw`\b(?:only|just)\s+(?:${OWN}\s+)?${FILLER}${DUMBBELLS}`),
  new RegExp(String.raw`\b${OWN}\s+(?:only|just|nothing but)\s+${FILLER}${DUMBBELLS}`),
  new RegExp(String.raw`\b(?:all|the only thing) i(?: have| 've|'ve)(?: got)? (?:is|are)\s+${FILLER}${DUMBBELLS}`),
  /\b(?:dumb+el+s?|dbs)\s+only\b/,
];
const HAS_NOTHING = [
  /\b(?:no|without|zero)\s+(?:any\s+)?(?:gym\s+)?(?:equipment|equipments|weights)\b/,
  /\b(?:don'?t|do not|haven'?t)\s+(?:have|got|own)\s+(?:any\s+)?(?:gym\s+)?(?:equipment|weights)\b/,
  /\b(?:only|just)\s+(?:my\s+)?body\s?weight\b|\bbody\s?weight\s+only\b/,
];
const HAS_GYM = [/\bfull gym\b/, /\bjoined (?:a|the) gym\b/, /\bback (?:at|in) (?:a|the) gym\b/];

const TODAY = /\b(?:today|tonight|right now|for now|this (?:session|workout|time))\b/;

export function readEquipment(message: string): EquipmentRequest | null {
  const text = message.toLowerCase().replace(/[’`]/g, "'");
  if (/\b(?:not|don'?t|no longer)\s+(?:only|just)\b/.test(text)) return null;
  const says = (patterns: RegExp[]) => patterns.some((p) => p.test(text));
  const equipment: EquipmentLevel | null = says(HAS_ONLY_DUMBBELLS)
    ? "dumbbells"
    : says(HAS_NOTHING)
      ? "none"
      : says(HAS_GYM)
        ? "gym"
        : null;
  if (!equipment) return null;

  // "How do I build a chest with only dumbbells?" asks for advice. Unless
  // they say it is what they have, that must not rewrite the plan.
  const isQuestion = text.includes("?") || /^(?:how|what|which|can|is|are|does|do|why)\b/.test(text);
  const saysItIsTheirs = /\b(?:i|we)(?:'ve)?\s+(?:only\s+|just\s+|now\s+|still\s+)*(?:have|got|own|don'?t have|do not have|haven'?t|am|joined)\b|\bi'?m\b|\ball i\b|\bat home\b/.test(text);
  if (isQuestion && !saysItIsTheirs) return null;
  return { equipment, todayOnly: TODAY.test(text) };
}

const NUMBER_WORDS: Record<string, number> = { one: 1, two: 2, three: 3, four: 4, five: 5, six: 6 };
const N = "[1-6]|one|two|three|four|five|six";

/** Training days a week, 1-6. "1-2 times a week" counts as 2. */
export function readTrainingDays(message: string): number | undefined {
  const text = message.toLowerCase().trim();
  const toNumber = (n: string) => NUMBER_WORDS[n] ?? parseInt(n, 10);
  if (new RegExp(`^(?:${N})$`).test(text)) return toNumber(text);

  const weekly = String.raw`(?:\/|\s*(?:a|per|each|every)\s*)w(?:ee)?k\b|\s+weekly\b`;
  if (new RegExp(String.raw`\bonce(?:${weekly})`).test(text)) return 1;
  if (new RegExp(String.raw`\btwice(?:${weekly})`).test(text)) return 2;

  const count = String.raw`(?<![\d.-])\b(?:(?:${N})\s*(?:-|–|to|or)\s*)?(${N})`;
  const perWeek = text.match(
    new RegExp(String.raw`${count}\s*-?\s*(?:days?|d|times?|x|sessions?|workouts?)?(?:${weekly})`)
  );
  if (perWeek) return toNumber(perWeek[1]);

  // "a 4 day split", but not "3 days ago" or "in 2 days"
  const days = text.match(new RegExp(String.raw`(\bin |\blast |\bpast |\bfor )?${count}[\s-]*days?\b(\s+(?:ago|off|rest|left|later))?`));
  return days && !days[1] && !days[3] ? toNumber(days[2]) : undefined;
}

/** "cut to 4 exercises", "only 5": how many exercises to keep. */
export function readExerciseCount(message: string): number | null {
  const m = message
    .toLowerCase()
    .match(/\b(\d{1,2})\s*(?:exercises?|exc?s?|moves?|movements?)\b|\b(?:cut|reduce|limit|make|keep)\b[^\d]*\b(\d{1,2})\b(?!\s*(?:sets?|reps?|x|kg|kilos?|lbs?|pounds?|min|days?|times?|%))/);
  const count = m ? parseInt(m[1] ?? m[2], 10) : 0;
  return count >= 1 && count <= 15 ? count : null;
}

export function readSetCount(message: string): number | null {
  const m = message.toLowerCase().match(/\b(\d{1,2})\s*sets?\b/);
  const count = m ? parseInt(m[1], 10) : 0;
  return count >= 1 && count <= 10 ? count : null;
}

/** "The leg press is taken" */
export function saysTaken(message: string): boolean {
  return /\b(?:taken|busy|occupied|in use|being used|hogging|broken|out of order|not (?:free|available)|unavailable)\b/i.test(message);
}

/** "swap A for B" and "B instead of A", the way they are written. */
export function readSwap(message: string): { from: string; to: string } | null {
  const text = message.trim().replace(/[.!?]+$/, "");
  const swap = text.match(/\b(?:swap|replace|change|switch)\s+(?:the\s+|my\s+)?(.+?)\s+(?:for|to|with)\s+(?:the\s+|an?\s+)?(.+)$/i);
  if (swap) return { from: swap[1], to: swap[2] };
  const instead = text.match(/^(?:.*?\b(?:want|do|use|have|prefer)\s+)?(.+?)\s+instead of\s+(?:the\s+|my\s+)?(.+)$/i);
  return instead ? { from: instead[2], to: instead[1] } : null;
}

/**
 * Which of today's exercises a text is about, or null when it isn't clear:
 * the coach then asks, and never picks one by itself.
 */
export function matchExercise<T extends { name: string; muscleGroup: string }>(
  exercises: T[],
  text: string | null | undefined
): T | null {
  const said = new Set(nameWords(text ?? ""));
  if (said.size === 0) return null;

  const bestBy = (score: (e: T) => number): T | null => {
    const scored = exercises.map((e) => ({ e, score: score(e) }));
    const top = Math.max(0, ...scored.map((s) => s.score));
    const best = scored.filter((s) => s.score === top);
    return top > 0 && best.length === 1 ? best[0].e : null;
  };
  const byName = bestBy((e) => {
    const own = nameWords(e.name);
    const hits = own.filter((w) => said.has(w)).length;
    return hits === own.length ? hits + 10 : hits;
  });
  if (byName) return byName;
  const listed = findListedExercise(text);
  const same = listed && exercises.find((e) => e.name.toLowerCase() === listed.name.toLowerCase());
  return same || bestBy((e) => nameWords(e.muscleGroup).filter((w) => said.has(w)).length);
}

/** Listed exercises the message names in full, longest names first. */
export function namedExercises(message: string): ListedExercise[] {
  let text = ` ${nameWords(message).join(" ")} `;
  const found: ListedExercise[] = [];
  const byLength = [...EXERCISE_LIST].sort((a, b) => b.name.length - a.name.length);
  for (const exercise of byLength) {
    const name = ` ${nameWords(exercise.name).join(" ")} `;
    if (!text.includes(name)) continue;
    found.push(exercise);
    text = text.replace(name, " | "); // "Back Squat" isn't also "Squat"
  }
  return found;
}

export function isForToday(message: string): boolean {
  return TODAY.test(message.toLowerCase());
}
