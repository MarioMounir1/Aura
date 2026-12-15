import {
  computeCalorieSuggestion,
  KCAL_PER_KG,
  TrendInput,
} from '../services/calorie-trend.service';

const DAY = 86_400_000;
const start = new Date('2026-11-01T08:00:00Z').getTime();

/** weigh-ins every 3 days, drifting by `kgPerDay` */
function weighIns(count: number, startKg: number, kgPerDay: number, stepDays = 3) {
  return Array.from({ length: count }, (_, i) => ({
    date: new Date(start + i * stepDays * DAY),
    weightKg: startKg + kgPerDay * i * stepDays,
  }));
}

const base = (over: Partial<TrendInput> = {}): TrendInput => ({
  weighIns: weighIns(8, 80, 0),
  dailyCalories: Array(20).fill(2400),
  goal: 'maintain',
  currentGoal: 2200,
  weightKg: 80,
  ...over,
});

describe('computeCalorieSuggestion', () => {
  it('asks for more data instead of guessing', () => {
    const r = computeCalorieSuggestion(base({ weighIns: weighIns(2, 80, 0) }));
    expect(r).toEqual({ status: 'insufficient_data', missing: ['weigh_ins', ] });
  });

  it('needs the weigh-ins to span two weeks', () => {
    const r = computeCalorieSuggestion(base({ weighIns: weighIns(4, 80, 0, 2) }));
    expect(r).toEqual({ status: 'insufficient_data', missing: ['weigh_in_span'] });
  });

  it('ignores incomplete logging days when counting', () => {
    const days = [...Array(10).fill(2400), ...Array(10).fill(300)];
    const r = computeCalorieSuggestion(base({ dailyCalories: days }));
    expect(r).toEqual({ status: 'insufficient_data', missing: ['logged_days'] });
  });

  it('finds maintenance equal to intake when weight is flat', () => {
    const r: any = computeCalorieSuggestion(base());
    expect(r.estimatedMaintenance).toBe(2400);
    expect(r.weeklyChangeKg).toBe(0);
  });

  it('raises maintenance when the user eats 2400 and still loses weight', () => {
    // -0.1 kg/day = 770 kcal/day deficit -> maintenance 3170
    const r: any = computeCalorieSuggestion(base({ weighIns: weighIns(8, 80, -0.1) }));
    expect(r.estimatedMaintenance).toBe(3170);
    expect(r.weeklyChangeKg).toBeCloseTo(-0.7, 1);
  });

  it('suggests a deficit below maintenance for a "lose" goal, stepping at most 250', () => {
    const r: any = computeCalorieSuggestion(base({ goal: 'lose', currentGoal: 2000 }));
    // maintenance 2400, 80kg -> ~440 deficit -> 1960 wanted, within a 250 step of 2000
    expect(r.status).toBe('on_track');
    expect(r.suggestedGoal).toBe(1960);
  });

  it('never moves the goal more than 250 kcal in one suggestion', () => {
    const r: any = computeCalorieSuggestion(base({ goal: 'gain', currentGoal: 1800, dailyCalories: Array(20).fill(3200) }));
    expect(r.status).toBe('ready');
    expect(r.suggestedGoal).toBe(2050);
  });

  it('never suggests under 1200 kcal', () => {
    const r: any = computeCalorieSuggestion(
      base({ goal: 'lose', currentGoal: 1300, dailyCalories: Array(20).fill(1300), weightKg: 60 }),
    );
    expect(r.suggestedGoal).toBeGreaterThanOrEqual(1200);
  });

  it('rejects an implausible maintenance estimate', () => {
    // eating 1500 and gaining 0.2 kg/day would imply maintenance of ~ -40 kcal
    const r = computeCalorieSuggestion(base({ dailyCalories: Array(20).fill(1500), weighIns: weighIns(8, 80, 0.2) }));
    expect(r).toEqual({ status: 'insufficient_data', missing: ['plausible_data'] });
  });

  it('uses the full trend, not just the first and last weigh-in', () => {
    const noisy = weighIns(8, 80, 0).map((w, i) => ({ ...w, weightKg: w.weightKg + (i % 2 ? 0.8 : -0.8) }));
    const r: any = computeCalorieSuggestion(base({ weighIns: noisy }));
    expect(Math.abs(r.estimatedMaintenance - 2400)).toBeLessThan(KCAL_PER_KG * 0.05);
  });
});
