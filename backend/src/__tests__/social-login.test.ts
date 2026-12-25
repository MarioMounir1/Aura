// Google / Apple login must open an account only for a properly signed token,
// never for an email or id that was simply typed into the request.
process.env.JWT_SECRET = 'test-secret';

const findUnique = jest.fn();
const update = jest.fn();
const create = jest.fn();

jest.mock('../services/prisma.service', () => ({
  __esModule: true,
  default: {
    user: {
      findUnique: (...a: unknown[]) => findUnique(...a),
      update: (...a: unknown[]) => update(...a),
      create: (...a: unknown[]) => create(...a),
    },
  },
}));
jest.mock('../services/subscription.service', () => ({}));

import { generateKeyPairSync } from 'crypto';
import jwt from 'jsonwebtoken';
import { appleLogin, googleLogin } from '../controllers/user.controller';

const provider = generateKeyPairSync('rsa', { modulusLength: 2048 });
const attacker = generateKeyPairSync('rsa', { modulusLength: 2048 });
const jwks = { keys: [{ ...provider.publicKey.export({ format: 'jwk' }), kid: 'k1' }] };

const FIREBASE = { issuer: 'https://securetoken.google.com/aura-9271b', audience: 'aura-9271b' };
const APPLE = { issuer: 'https://appleid.apple.com', audience: 'com.mario.Aura' };

function sign(claims: object, opts: jwt.SignOptions, key = provider.privateKey) {
  return jwt.sign(claims, key, { algorithm: 'RS256', keyid: 'k1', expiresIn: '1h', ...opts });
}
const googleClaims = {
  sub: 'firebase-uid',
  email: 'Real@Example.com',
  email_verified: true,
  firebase: { identities: { 'google.com': ['g-1'] } },
};

type Handler = typeof googleLogin;
async function call(handler: Handler, body: object) {
  const res = { status: jest.fn().mockReturnThis(), json: jest.fn() };
  await handler({ body } as never, res as never);
  return {
    status: (res.status.mock.calls[0]?.[0] as number) ?? 200,
    body: res.json.mock.calls[0][0],
  };
}

const user = { id: 'u1', email: 'real@example.com', name: 'Real', isActive: true, isPremium: false };
let fetchMock: jest.SpyInstance;

beforeEach(() => {
  findUnique.mockReset().mockResolvedValue(null);
  update.mockReset().mockResolvedValue(user);
  create.mockReset().mockResolvedValue(user);
  for (const level of ['log', 'warn', 'error'] as const) {
    jest.spyOn(console, level).mockImplementation(() => undefined);
  }
  fetchMock = jest
    .spyOn(global, 'fetch')
    .mockImplementation(async () => new Response(JSON.stringify(jwks)));
});
afterEach(() => jest.restoreAllMocks());

describe('forged logins', () => {
  const victim = { email: 'victim@example.com', name: 'X Y', googleId: 'g-9', appleId: 'a-9' };

  it.each([
    ['no token', undefined],
    ['nonsense', 'abc'],
    ['another signer', sign(googleClaims, FIREBASE, attacker.privateKey)],
    ['another app', sign(googleClaims, { ...FIREBASE, audience: 'other-app' })],
    ['another issuer', sign(googleClaims, { ...FIREBASE, issuer: 'https://evil.example' })],
    ['expired', sign(googleClaims, { ...FIREBASE, expiresIn: -10 })],
    ['not a Google sign-in', sign({ ...googleClaims, firebase: { identities: {} } }, FIREBASE)],
    ['unsigned', jwt.sign(googleClaims, '', { algorithm: 'none', keyid: 'k1', ...FIREBASE })],
  ])('Google: refuses %s', async (_name, idToken) => {
    expect((await call(googleLogin, { ...victim, idToken })).status).toBe(401);
    expect(findUnique).not.toHaveBeenCalled();
  });

  it.each([
    ['no token', undefined],
    ['another signer', sign({ sub: 'a-9', email: victim.email }, APPLE, attacker.privateKey)],
    ['another app', sign({ sub: 'a-9' }, { ...APPLE, audience: 'com.other' })],
  ])('Apple: refuses %s', async (_name, identityToken) => {
    expect((await call(appleLogin, { ...victim, identityToken })).status).toBe(401);
    expect(findUnique).not.toHaveBeenCalled();
  });

  it('ignores the email and id in the body when the token is real', async () => {
    const idToken = sign(googleClaims, FIREBASE);
    await call(googleLogin, { ...victim, idToken });
    expect(findUnique.mock.calls).toEqual([
      [{ where: { googleId: 'g-1' } }],
      [{ where: { email: 'real@example.com' } }],
    ]);
    expect(create.mock.calls[0][0].data).toMatchObject({ email: 'real@example.com', googleId: 'g-1' });
  });

  it('does not link an account by an unverified email', async () => {
    const idToken = sign({ ...googleClaims, email_verified: false }, FIREBASE);
    const res = await call(googleLogin, { idToken });
    expect(res.status).toBe(400);
    expect(update).not.toHaveBeenCalled();
    expect(create).not.toHaveBeenCalled();
  });
});

describe('Apple sign-in after the first time', () => {
  it('works with an empty email', async () => {
    findUnique.mockResolvedValueOnce(user);
    const identityToken = sign({ sub: 'a-1' }, APPLE);
    const res = await call(appleLogin, { appleId: 'a-1', email: '', name: 'Apple User', identityToken });
    expect(res.status).toBe(200);
    expect(res.body.data.token).toBeTruthy();
    expect(findUnique).toHaveBeenCalledWith({ where: { appleId: 'a-1' } });
  });
});

describe('when the keys cannot be loaded', () => {
  it('says so instead of trusting the token', async () => {
    jest.resetModules();
    const fresh = await import('../controllers/user.controller');
    fetchMock.mockRejectedValue(new Error('offline'));
    const res = await call(fresh.googleLogin, { idToken: sign(googleClaims, FIREBASE) });
    expect(res.status).toBe(503);
    expect(findUnique).not.toHaveBeenCalled();
  });
});
