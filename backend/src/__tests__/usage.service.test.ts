// Unit tests for the daily AI usage limits + per-user cost cap
process.env.FREE_DAILY_SCANS = '3';
process.env.FREE_DAILY_COACH_MESSAGES = '3';
process.env.DAILY_AI_CALL_CAP = '10';

const groupBy = jest.fn();
const findUnique = jest.fn();
const create = jest.fn();

jest.mock('../services/prisma.service', () => ({
  __esModule: true,
  default: {
    user: { findUnique: (...a: unknown[]) => findUnique(...a) },
    aiUsageLog: {
      groupBy: (...a: unknown[]) => groupBy(...a),
      create: (...a: unknown[]) => create(...a),
    },
  },
}));

import { checkUsage, localDayFor, recordUsage, sendLimitResponse } from '../services/usage.service';

function rows(counts: Record<string, number>) {
  return Object.entries(counts).map(([scanType, n]) => ({ scanType, _count: { id: n } }));
}

beforeEach(() => {
  jest.clearAllMocks();
  findUnique.mockResolvedValue({ timezone: 'Africa/Cairo' });
});

describe('localDayFor', () => {
  it('uses the user local calendar day, not UTC', () => {
    // 22:30 UTC on Jan 1 is already Jan 2 in Cairo (UTC+2)
    const now = new Date('2026-01-01T22:30:00Z');
    expect(localDayFor('Africa/Cairo', now).toISOString()).toBe('2026-01-02T00:00:00.000Z');
    expect(localDayFor('UTC', now).toISOString()).toBe('2026-01-01T00:00:00.000Z');
  });

  it('falls back to UTC for invalid or missing timezones', () => {
    const now = new Date('2026-01-01T22:30:00Z');
    expect(localDayFor('Not/AZone', now).toISOString()).toBe('2026-01-01T00:00:00.000Z');
    expect(localDayFor(null, now).toISOString()).toBe('2026-01-01T00:00:00.000Z');
  });
});

describe('checkUsage — free users', () => {
  it('allows scans under the limit and reports remaining', async () => {
    groupBy.mockResolvedValue(rows({ camera: 1, voice: 1 }));
    const d = await checkUsage('u1', false, 'scan');
    expect(d).toMatchObject({ allowed: true, used: 2, limit: 3, remaining: 1 });
  });

  it('camera, gallery, voice and text share one scan bucket', async () => {
    groupBy.mockResolvedValue(rows({ camera: 1, gallery: 1, text: 1 }));
    const d = await checkUsage('u1', false, 'scan');
    expect(d).toMatchObject({ allowed: false, reason: 'scan_limit', used: 3 });
  });

  it('barcode and coach usage do not count toward scans', async () => {
    groupBy.mockResolvedValue(rows({ barcode: 5, coach: 2 }));
    const d = await checkUsage('u1', false, 'scan');
    expect(d).toMatchObject({ allowed: true, used: 0 });
  });

  it('blocks the 4th coach message of the day', async () => {
    groupBy.mockResolvedValue(rows({ coach: 3 }));
    const d = await checkUsage('u1', false, 'coach');
    expect(d).toMatchObject({ allowed: false, reason: 'coach_limit', limit: 3 });
  });

  it('queries only the user local day', async () => {
    groupBy.mockResolvedValue([]);
    await checkUsage('u1', false, 'scan');
    const where = groupBy.mock.calls[0][0].where;
    expect(where.userId).toBe('u1');
    expect(where.date).toBeInstanceOf(Date);
  });
});

describe('checkUsage — subscribers', () => {
  it('are unlimited below the cost cap', async () => {
    groupBy.mockResolvedValue(rows({ camera: 9 }));
    const d = await checkUsage('u1', true, 'scan');
    expect(d).toMatchObject({ allowed: true, limit: null, remaining: null });
  });

  it('still hit the hard daily cost cap', async () => {
    groupBy.mockResolvedValue(rows({ camera: 6, coach: 4 }));
    const d = await checkUsage('u1', true, 'coach');
    expect(d).toMatchObject({ allowed: false, reason: 'cost_cap' });
  });
});

describe('recordUsage', () => {
  it('stores the usage against the given local day', async () => {
    const day = new Date('2026-01-02T00:00:00.000Z');
    await recordUsage('u1', 'coach', day);
    expect(create).toHaveBeenCalledWith({ data: { userId: 'u1', scanType: 'coach', date: day } });
  });

  it('never throws when the DB write fails', async () => {
    create.mockRejectedValueOnce(new Error('db down'));
    await expect(recordUsage('u1', 'camera', new Date())).resolves.toBeUndefined();
  });
});

describe('sendLimitResponse', () => {
  function mockRes() {
    const res: any = {};
    res.status = jest.fn().mockReturnValue(res);
    res.json = jest.fn().mockReturnValue(res);
    return res;
  }
  const base = { allowed: false, used: 3, limit: 3, remaining: 0, day: new Date() };

  it('keeps legacy 402 QUOTA_EXCEEDED for scans', () => {
    const res = mockRes();
    sendLimitResponse(res, { ...base, reason: 'scan_limit' }, 'scan');
    expect(res.status).toHaveBeenCalledWith(402);
    expect(res.json.mock.calls[0][0]).toMatchObject({ code: 'QUOTA_EXCEEDED', limitType: 'scan' });
  });

  it('keeps legacy 403 PREMIUM_REQUIRED for coach', () => {
    const res = mockRes();
    sendLimitResponse(res, { ...base, reason: 'coach_limit' }, 'coach');
    expect(res.status).toHaveBeenCalledWith(403);
    expect(res.json.mock.calls[0][0]).toMatchObject({ code: 'PREMIUM_REQUIRED', limitType: 'coach' });
  });

  it('returns 429 DAILY_AI_CAP for the cost cap', () => {
    const res = mockRes();
    sendLimitResponse(res, { ...base, reason: 'cost_cap' }, 'scan');
    expect(res.status).toHaveBeenCalledWith(429);
    expect(res.json.mock.calls[0][0]).toMatchObject({ code: 'DAILY_AI_CAP', limitType: 'cost_cap' });
  });
});
