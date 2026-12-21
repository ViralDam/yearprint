import "server-only";
import { cookies } from "next/headers";
import { cache } from "react";
import { z } from "zod";
import { readAccount } from "@/lib/backend/session";

// Who is playing. Guests have no account anywhere: on their first game the
// server gives the browser a random id in a cookie scripts can't read. Holding
// that cookie is what makes the games theirs, so never put the id in a page.
const GUEST_ID_COOKIE = "yp_guest_id";
const GUEST_MAX_AGE = 400 * 24 * 60 * 60; // the longest a browser keeps a cookie

export interface Player {
  /** The database's player id: the account's id, or `guest:<uuid>`. */
  id: string;
  isGuest: boolean;
  /** Null for guests. */
  email: string | null;
}

/** This browser's guest id, if it has played as a guest. */
export async function getGuestId(): Promise<string | null> {
  const value = (await cookies()).get(GUEST_ID_COOKIE)?.value;
  return z.uuid().safeParse(value).success ? `guest:${value!.toLowerCase()}` : null;
}

export async function forgetGuest(): Promise<void> {
  (await cookies()).delete(GUEST_ID_COOKIE);
}

/** The signed-in account, else the guest, else null for someone who never played. */
export const getPlayer = cache(async (): Promise<Player | null> => {
  const account = await readAccount();
  if (account) return { id: account.id, isGuest: false, email: account.email };
  const guestId = await getGuestId();
  return guestId ? { id: guestId, isGuest: true, email: null } : null;
});

/** Like getPlayer(), but makes a new visitor a guest. Server Actions only. */
export async function getOrCreatePlayer(): Promise<Player> {
  const player = await getPlayer();
  if (player) return player;
  const uuid = crypto.randomUUID();
  (await cookies()).set(GUEST_ID_COOKIE, uuid, {
    httpOnly: true,
    secure: process.env.NODE_ENV === "production",
    sameSite: "lax",
    path: "/",
    maxAge: GUEST_MAX_AGE,
  });
  return { id: `guest:${uuid}`, isGuest: true, email: null };
}
