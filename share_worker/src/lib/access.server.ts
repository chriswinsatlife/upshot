import { createHash, timingSafeEqual } from "node:crypto";
import { and, count, eq, gt, lt } from "drizzle-orm";
import { env } from "cloudflare:workers";
import type { Upload } from "@/db/schema";
import type { ShareSettings } from "@/lib/share-settings";
import { db } from "@/db";
import { attempts } from "@/db/schema";
import { hasBearerToken, json } from "@/lib/api.server";
import { getSessionUser, isAuthEnabled } from "@/lib/auth.server";
import {
  cookieHeader,
  hasExpired,
  readCookie,
  secondsFromNow,
  signValue,
  verifyValue,
} from "@/lib/cookies.server";
import { parseShareSettings } from "@/lib/share-settings";
import { getAuthor, getUploadById } from "@/lib/uploads.server";

const OWNER_COOKIE = "upshot_owner";
const OWNER_MAX_AGE = 60 * 60 * 24 * 90;
const OWNER_CODE_MAX_AGE = 120;
const PASSWORD_MAX_AGE = 60 * 60 * 24 * 7;
const GUEST_COOKIE = "upshot_guest";
const GUEST_MAX_AGE = 60 * 60 * 24 * 365;
const HASH_ITERATIONS = 100_000;
const ATTEMPT_WINDOW_SECONDS = 600;

export interface ShareAccess {
  upload: Upload;
  settings: ShareSettings;
  isOwner: boolean;
  canView: boolean;
}

export interface Participant {
  sub: string;
  name: string;
  avatar: string | null;
}

function hex(bytes: Uint8Array): string {
  return Array.from(bytes, (byte) => byte.toString(16).padStart(2, "0")).join(
    "",
  );
}

async function derive(password: string, salt: string): Promise<string> {
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(password),
    "PBKDF2",
    false,
    ["deriveBits"],
  );
  const bits = await crypto.subtle.deriveBits(
    {
      name: "PBKDF2",
      hash: "SHA-256",
      salt: new TextEncoder().encode(salt),
      iterations: HASH_ITERATIONS,
    },
    key,
    256,
  );
  return hex(new Uint8Array(bits));
}

export async function hashPassword(password: string): Promise<string> {
  const salt = hex(crypto.getRandomValues(new Uint8Array(16)));
  return `${salt}:${await derive(password, salt)}`;
}

export async function passwordMatches(
  password: string,
  stored: string | null,
): Promise<boolean> {
  // Only random 128-bit codes issued by the Mac app use this format.
  // Owner-chosen passwords continue to use the salted password verifier.
  if (stored?.startsWith("code:")) {
    const code = password.trim().toLowerCase();
    if (!/^[a-f0-9]{32}$/.test(code) || !/^code:[a-f0-9]{64}$/.test(stored))
      return false;
    return timingSafeEqual(
      createHash("sha256").update(code).digest(),
      Buffer.from(stored.slice(5), "hex"),
    );
  }
  const [salt, expected] = stored?.split(":") ?? [];
  if (!salt || !expected) return false;
  const actual = await derive(password, salt);
  let difference = actual.length ^ expected.length;
  for (let i = 0; i < actual.length; i++) {
    difference |= actual.charCodeAt(i) ^ expected.charCodeAt(i);
  }
  return difference === 0;
}

async function passwordVersion(upload: Upload): Promise<string> {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(upload.passwordHash ?? ""),
  );
  return hex(new Uint8Array(digest)).slice(0, 16);
}

function passwordCookieName(id: string): string {
  return `upshot_access_${id}`;
}

export async function passwordCookie(upload: Upload): Promise<string> {
  const maxAge = upload.passwordHash?.startsWith("code:")
    ? 8 * 60 * 60
    : PASSWORD_MAX_AGE;
  return cookieHeader(
    passwordCookieName(upload.id),
    await signValue({
      id: upload.id,
      version: await passwordVersion(upload),
      exp: secondsFromNow(maxAge),
    }),
    maxAge,
  );
}

async function hasPasswordCookie(
  request: Request,
  upload: Upload,
): Promise<boolean> {
  const cookie = readCookie(request, passwordCookieName(upload.id));
  if (!cookie) return false;
  const payload = await verifyValue<{
    id: string;
    version: string;
    exp: number;
  }>(cookie);
  return (
    payload !== null &&
    !hasExpired(payload.exp) &&
    payload.id === upload.id &&
    payload.version === (await passwordVersion(upload))
  );
}

export async function isOwnerRequest(request: Request): Promise<boolean> {
  if (await hasBearerToken(request, env.UPLOAD_TOKEN)) return true;
  const cookie = readCookie(request, OWNER_COOKIE);
  if (!cookie) return false;
  const payload = await verifyValue<{ owner: boolean; exp: number }>(cookie);
  return payload?.owner === true && !hasExpired(payload.exp);
}

export async function ownerCookie(): Promise<string> {
  return cookieHeader(
    OWNER_COOKIE,
    await signValue({ owner: true, exp: secondsFromNow(OWNER_MAX_AGE) }),
    OWNER_MAX_AGE,
  );
}

export function clearOwnerCookie(): string {
  return cookieHeader(OWNER_COOKIE, "", 0);
}

export async function ownerCode(): Promise<string> {
  return signValue({
    ownerCode: true,
    exp: secondsFromNow(OWNER_CODE_MAX_AGE),
  });
}

export async function isOwnerCode(code: string): Promise<boolean> {
  const payload = await verifyValue<{ ownerCode: boolean; exp: number }>(code);
  return payload?.ownerCode === true && !hasExpired(payload.exp);
}

export function settingsFor(upload: Upload): ShareSettings {
  return parseShareSettings(upload.settings, {
    social: upload.socialEnabled,
    guests: !isAuthEnabled(),
  });
}

export async function getShareAccess(
  request: Request,
  id: string,
): Promise<ShareAccess | null> {
  const upload = await getUploadById(id);
  if (!upload) return null;
  const isOwner = await isOwnerRequest(request);
  const canView =
    isOwner ||
    upload.access === "link" ||
    (upload.access === "password" &&
      (await hasPasswordCookie(request, upload)));
  return { upload, settings: settingsFor(upload), isOwner, canView };
}

export async function withShareAccess(
  request: Request,
  id: string,
  handler: (share: ShareAccess) => Response | Promise<Response>,
): Promise<Response> {
  const share = await getShareAccess(request, id);
  if (!share) return json({ error: "Upload not found" }, 404);
  if (!share.canView) {
    return share.upload.access === "password"
      ? json({ error: "Password required" }, 401)
      : json({ error: "Upload not found" }, 404);
  }
  return handler(share);
}

export function isSameOrigin(request: Request): boolean {
  const origin = request.headers.get("origin");
  return origin === null || origin === new URL(request.url).origin;
}

export async function withOwner(
  request: Request,
  handler: () => Response | Promise<Response>,
): Promise<Response> {
  if (!isSameOrigin(request) || !(await isOwnerRequest(request))) {
    return json({ error: "Owner access required" }, 401);
  }
  return handler();
}

export function cacheHeader(upload: Upload): string {
  return upload.access === "link"
    ? "public, max-age=3600"
    : "private, no-store";
}

export async function getParticipant(
  request: Request,
  { settings, isOwner }: Pick<ShareAccess, "settings" | "isOwner">,
): Promise<Participant | null> {
  const user = await getSessionUser(request);
  if (user) return { sub: user.sub, name: user.name, avatar: user.avatar };
  if (isOwner) {
    const author = getAuthor();
    return {
      sub: "owner",
      name: author?.name ?? "Owner",
      avatar: author?.avatar ?? null,
    };
  }
  if (!settings.guests) return null;
  const cookie = readCookie(request, GUEST_COOKIE);
  const guest = cookie
    ? await verifyValue<{ guest: string; name: string }>(cookie)
    : null;
  return guest?.guest
    ? { sub: `guest:${guest.guest}`, name: guest.name, avatar: null }
    : null;
}

export async function createGuest(
  name: string,
): Promise<{ participant: Participant; cookie: string }> {
  const guest = crypto.randomUUID();
  return {
    participant: { sub: `guest:${guest}`, name, avatar: null },
    cookie: cookieHeader(
      GUEST_COOKIE,
      await signValue({ guest, name }),
      GUEST_MAX_AGE,
    ),
  };
}

export async function isRateLimited(
  request: Request,
  action: string,
  limit: number,
): Promise<boolean> {
  const address = request.headers.get("cf-connecting-ip") ?? "local";
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(`${action}:${address}:${env.UPLOAD_TOKEN}`),
  );
  const key = hex(new Uint8Array(digest)).slice(0, 32);
  const now = secondsFromNow(0);
  const since = now - ATTEMPT_WINDOW_SECONDS;
  await db.delete(attempts).where(lt(attempts.at, since));
  const [{ total }] = await db
    .select({ total: count() })
    .from(attempts)
    .where(and(eq(attempts.key, key), gt(attempts.at, since)));
  if (total >= limit) return true;
  await db.insert(attempts).values({ id: crypto.randomUUID(), key, at: now });
  return false;
}
