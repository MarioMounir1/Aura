// ============================================================
//  src/services/social-token.service.ts
//  Checks the signed tokens the app sends after Google / Apple sign-in.
//  Only what comes out of here may decide which account is opened:
//  the rest of the request body can be written by anyone.
// ============================================================

import { createPublicKey, JsonWebKey, KeyObject } from "crypto";
import jwt from "jsonwebtoken";

export interface SocialIdentity {
  id: string;
  /** Only set when the provider says the address is verified. */
  email: string | null;
}

/** The token is missing, forged, expired or meant for another app. */
export class InvalidSocialTokenError extends Error {}

/** The provider's public keys could not be loaded, so nothing can be checked. */
export class SocialKeysUnavailableError extends Error {}

interface Provider {
  keysUrl: string;
  issuer: string;
  audience: string;
}

// Google sign-in goes through Firebase, so the app sends a Firebase ID token.
const FIREBASE: Provider = {
  keysUrl:
    "https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com",
  issuer: "https://securetoken.google.com/aura-9271b",
  audience: "aura-9271b",
};

const APPLE: Provider = {
  keysUrl: "https://appleid.apple.com/auth/keys",
  issuer: "https://appleid.apple.com",
  audience: "com.mario.Aura",
};

const KEYS_TTL_MS = 60 * 60 * 1000;
// A made-up key id must not make us call the provider on every request.
const MIN_REFRESH_MS = 60 * 1000;

const keyCache = new Map<string, { keys: Map<string, KeyObject>; fetchedAt: number }>();

async function getKey(provider: Provider, kid: string): Promise<KeyObject> {
  const cached = keyCache.get(provider.keysUrl);
  const age = cached ? Date.now() - cached.fetchedAt : Infinity;
  const known = cached?.keys.get(kid);
  if (known && age < KEYS_TTL_MS) return known;
  if (!known && age < MIN_REFRESH_MS) {
    throw new InvalidSocialTokenError("Unknown signing key");
  }

  let jwks: { keys: Array<JsonWebKey & { kid: string }> };
  try {
    const response = await fetch(provider.keysUrl, { signal: AbortSignal.timeout(8000) });
    if (!response.ok) throw new Error(`HTTP ${response.status}`);
    jwks = (await response.json()) as typeof jwks;
  } catch (err) {
    throw new SocialKeysUnavailableError(err instanceof Error ? err.message : "fetch failed");
  }

  const keys = new Map(
    jwks.keys.map((jwk) => [jwk.kid, createPublicKey({ key: jwk, format: "jwk" })] as const)
  );
  keyCache.set(provider.keysUrl, { keys, fetchedAt: Date.now() });

  const key = keys.get(kid);
  if (!key) throw new InvalidSocialTokenError("Unknown signing key");
  return key;
}

async function verify(provider: Provider, token: string | undefined): Promise<jwt.JwtPayload> {
  const kid = token ? jwt.decode(token, { complete: true })?.header.kid : undefined;
  if (!token || !kid) throw new InvalidSocialTokenError("Missing or malformed token");

  const key = await getKey(provider, kid);
  try {
    const claims = jwt.verify(token, key, {
      algorithms: ["RS256"],
      issuer: provider.issuer,
      audience: provider.audience,
    });
    if (typeof claims === "string" || !claims.sub) throw new Error("No subject");
    return claims;
  } catch (err) {
    throw new InvalidSocialTokenError(err instanceof Error ? err.message : "Invalid token");
  }
}

function verifiedEmail(claims: jwt.JwtPayload): string | null {
  // Apple sends email_verified as a string in some tokens.
  const isVerified = claims.email_verified === true || claims.email_verified === "true";
  return isVerified && typeof claims.email === "string" ? claims.email.toLowerCase() : null;
}

export async function verifyGoogleToken(token: string | undefined): Promise<SocialIdentity> {
  const claims = await verify(FIREBASE, token);
  const id = claims.firebase?.identities?.["google.com"]?.[0];
  if (typeof id !== "string" || !id) {
    throw new InvalidSocialTokenError("Not a Google sign-in");
  }
  return { id, email: verifiedEmail(claims) };
}

export async function verifyAppleToken(token: string | undefined): Promise<SocialIdentity> {
  const claims = await verify(APPLE, token);
  return { id: claims.sub!, email: verifiedEmail(claims) };
}
