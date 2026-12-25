import {
  addDays, localDate, localDayBounds, resolveTimeZone, weekdayIndex,
} from '../services/local-day';

const iso = (b: { start: Date; end: Date }) => [b.start.toISOString(), b.end.toISOString()];

describe('local days', () => {
  it('is already tomorrow in Cairo just after local midnight', () => {
    const at = new Date('2026-01-01T22:30:00Z');
    expect(localDate(at, 'Africa/Cairo')).toBe('2026-01-02');
    expect(localDate(at, '+02:00')).toBe('2026-01-02');
    expect(localDate(at, 'America/New_York')).toBe('2026-01-01');
  });

  it('starts and ends the day at local midnight', () => {
    expect(iso(localDayBounds('2026-01-02', '+02:00'))).toEqual([
      '2026-01-01T22:00:00.000Z', '2026-01-02T22:00:00.000Z',
    ]);
    expect(iso(localDayBounds('2026-01-02', '-05:00'))).toEqual([
      '2026-01-02T05:00:00.000Z', '2026-01-03T05:00:00.000Z',
    ]);
  });

  it('handles the short and long days when clocks change', () => {
    const hours = (d: string) => {
      const { start, end } = localDayBounds(d, 'America/New_York');
      return (end.getTime() - start.getTime()) / 3_600_000;
    };
    expect(hours('2026-03-08')).toBe(23);
    expect(hours('2026-11-01')).toBe(25);
    expect(hours('2026-06-01')).toBe(24);
  });

  it('steps across months and counts Monday as the first day', () => {
    expect(addDays('2026-03-01', -1)).toBe('2026-02-28');
    expect(weekdayIndex('2026-12-21')).toBe(0);
    expect(weekdayIndex('2026-12-27')).toBe(6);
  });
});

describe('resolveTimeZone', () => {
  it('uses the phone when it differs from the saved zone', () => {
    expect(resolveTimeZone('-05:00', 'Asia/Tokyo')).toBe('-05:00');
  });
  it('keeps the saved zone when it agrees with the phone', () => {
    expect(resolveTimeZone('+09:00', 'Asia/Tokyo')).toBe('Asia/Tokyo');
  });
  it('falls back to the saved zone, then UTC', () => {
    expect(resolveTimeZone(undefined, 'Africa/Cairo')).toBe('Africa/Cairo');
    expect(resolveTimeZone('Mars/Base', 'nope')).toBe('UTC');
    expect(resolveTimeZone('+99:99', null)).toBe('UTC');
  });
});
