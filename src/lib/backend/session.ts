import "server-only";
import { createServerAuth, getSessionCookie } from "@aws-amplifygen3/auth-js/server";
import { cookies } from "next/headers";
import { backendEnv } from "./client";

// Signing in happens on the server: these calls post to the backend's sign-in
// service and keep its session cookie on our own domain, out of reach of scripts.

export interface Account {
  id: string;
  email: string;
  name: string;
}

export type AuthResult<T> = { ok: true; data: T } | { ok: false; code: string };

// Browsers keep a cookie for 400 days at most. The backend decides when the
// session itself ends (`session.expiresIn` in amplify.jsonc, renewed by use).
const COOKIE_MAX_AGE = 400 * 24 * 60 * 60;
// Plain on the local backend, `__Host-` prefixed on a deployed one.
const SESSION_COOKIE = /^(__Host-|__Secure-)?amplifygen3\.session_token$/;

const cookieOptions = (name: string) => ({
  httpOnly: true,
  secure: name.startsWith("__"),
  sameSite: "lax" as const,
  path: "/",
});

async function post(path: string, body: object, cookie?: string): Promise<Response | null> {
  const { url, publishableKey } = backendEnv();
  try {
    return await fetch(`${url}/auth/${path}`, {
      method: "POST",
      headers: {
        apikey: publishableKey,
        "content-type": "application/json",
        origin: new URL(url).origin,
        ...(cookie && { cookie }),
      },
      body: JSON.stringify(body),
      cache: "no-store",
    });
  } catch {
    return null;
  }
}

async function failure(res: Response | null): Promise<{ ok: false; code: string }> {
  const body = await res?.json().catch(() => null);
  return { ok: false, code: typeof body?.code === "string" ? body.code : "UNAVAILABLE" };
}

/** Signs up or in, and keeps the session in this visitor's cookies. */
async function openSession(path: string, body: object): Promise<AuthResult<Account>> {
  const res = await post(path, body);
  if (!res?.ok) return failure(res);

  const cookieStore = await cookies();
  for (const line of res.headers.getSetCookie()) {
    const pair = line.split(";", 1)[0]!;
    const name = pair.slice(0, pair.indexOf("="));
    const value = pair.slice(pair.indexOf("=") + 1);
    // The backend also clears stale variants of the cookie, with no value.
    if (!SESSION_COOKIE.test(name) || !value) continue;
    // It arrives encoded, and Next encodes it again.
    cookieStore.set(name, decodeURIComponent(value), {
      ...cookieOptions(name),
      maxAge: COOKIE_MAX_AGE,
    });
    const { user } = (await res.json()) as { user: Account };
    return { ok: true, data: user };
  }
  return { ok: false, code: "NO_SESSION" };
}

export function signUpWithEmail(input: { email: string; password: string; name: string }) {
  return openSession("sign-up/email", input);
}

export function signInWithEmail(input: { email: string; password: string }) {
  return openSession("sign-in/email", input);
}

/** Ends the session on the backend too, so a copied cookie stops working. */
export async function closeSession(): Promise<void> {
  const cookieStore = await cookies();
  for (const { name, value } of cookieStore.getAll()) {
    if (!SESSION_COOKIE.test(name)) continue;
    await post("sign-out", {}, `${name}=${encodeURIComponent(value)}`);
    // Not cookieStore.delete(): a `__Host-` cookie can only be cleared as Secure.
    cookieStore.set(name, "", { ...cookieOptions(name), maxAge: 0 });
  }
}

/** The signed-in account, checked with the backend, or null. */
export async function readAccount(): Promise<Account | null> {
  const cookieStore = await cookies();
  if (!getSessionCookie(cookieStore)) return null;

  const { url, publishableKey } = backendEnv();
  const { data, error } = await createServerAuth({
    baseUrl: `${url}/auth`,
    publishableKey,
    cookies: cookieStore,
  }).getUser();
  // Not the same as signed out: treating an outage as "no session" would start
  // a second, guest game for someone who has an account.
  if (error) throw new Error(`Reading the session failed: ${error.message}`);
  if (!data.user) return null;
  return { id: data.user.id, email: data.user.email ?? "", name: data.user.name ?? "" };
}

/** Emails a link to `redirectTo?token=…`. Says ok for unknown addresses too. */
export async function sendPasswordReset(
  email: string,
  redirectTo: string,
): Promise<AuthResult<null>> {
  const res = await post("request-password-reset", { email, redirectTo });
  return res?.ok ? { ok: true, data: null } : failure(res);
}

export async function resetPassword(token: string, newPassword: string): Promise<AuthResult<null>> {
  const res = await post("reset-password", { token, newPassword });
  return res?.ok ? { ok: true, data: null } : failure(res);
}
