// ============================================================
//  src/services/local-day.ts
//  Aura — Calendar days as the user's phone sees them
//
//  Timestamps are stored in UTC, but "today", "yesterday" and
//  "this week" belong to the user's own clock.
// ============================================================

const DAY_MS = 24 * 60 * 60 * 1000;
const formatters = new Map<string, Intl.DateTimeFormat>();

function formatterFor(timeZone: string): Intl.DateTimeFormat {
  let formatter = formatters.get(timeZone);
  if (!formatter) {
    formatter = new Intl.DateTimeFormat("en-US", {
      timeZone,
      hourCycle: "h23",
      year: "numeric",
      month: "2-digit",
      day: "2-digit",
      hour: "2-digit",
      minute: "2-digit",
      second: "2-digit",
    });
    formatters.set(timeZone, formatter);
  }
  return formatter;
}

export function isValidTimeZone(timeZone: string): boolean {
  try {
    formatterFor(timeZone);
    return true;
  } catch {
    return false;
  }
}

/** The wall clock in `timeZone` at `at`, written as if it were UTC. */
function wallClock(at: Date, timeZone: string): number {
  const p: Record<string, number> = {};
  for (const part of formatterFor(timeZone).formatToParts(at)) p[part.type] = Number(part.value);
  return Date.UTC(p.year, p.month - 1, p.day, p.hour, p.minute, p.second);
}

function offsetMs(at: Date, timeZone: string): number {
  return wallClock(at, timeZone) - Math.floor(at.getTime() / 1000) * 1000;
}

/** "YYYY-MM-DD" of `at` on the user's calendar. */
export function localDate(at: Date, timeZone: string): string {
  return new Date(wallClock(at, timeZone)).toISOString().slice(0, 10);
}

/** "YYYY-MM-DD" shifted by whole calendar days. */
export function addDays(date: string, days: number): string {
  return new Date(Date.parse(`${date}T00:00:00Z`) + days * DAY_MS).toISOString().slice(0, 10);
}

/** Monday = 0 … Sunday = 6. */
export function weekdayIndex(date: string): number {
  return (new Date(`${date}T00:00:00Z`).getUTCDay() + 6) % 7;
}

/** The moment the user's `date` begins. */
export function startOfLocalDay(date: string, timeZone: string): Date {
  const midnight = Date.parse(`${date}T00:00:00Z`);
  const guess = midnight - offsetMs(new Date(midnight), timeZone);
  // Asked again at the guess itself: the clocks may change during that night.
  return new Date(midnight - offsetMs(new Date(guess), timeZone));
}

/** The user's `date` as [start, end). */
export function localDayBounds(date: string, timeZone: string): { start: Date; end: Date } {
  return { start: startOfLocalDay(date, timeZone), end: startOfLocalDay(addDays(date, 1), timeZone) };
}

/**
 * The zone to use for a request. The phone sends its current UTC offset; the
 * saved zone wins while the two agree, because it also knows past clock changes.
 */
export function resolveTimeZone(phoneOffset: string | undefined, saved: string | null | undefined): string {
  const savedZone = saved && isValidTimeZone(saved) ? saved : null;
  if (phoneOffset && /^[+-]\d{2}:\d{2}$/.test(phoneOffset) && isValidTimeZone(phoneOffset)) {
    const now = new Date();
    return savedZone && offsetMs(now, savedZone) === offsetMs(now, phoneOffset) ? savedZone : phoneOffset;
  }
  return savedZone ?? "UTC";
}
