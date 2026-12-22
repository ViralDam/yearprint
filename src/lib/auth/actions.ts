"use server";

import { refresh } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { backend } from "@/lib/backend/client";
import {
  closeSession,
  resetPassword,
  sendPasswordReset,
  signInWithEmail,
  signUpWithEmail,
  type Account,
} from "@/lib/backend/session";
import { SITE_URL } from "@/lib/site";
import { forgetGuest, getGuestId, getPlayer } from "./player";

export interface FormState {
  error?: string;
  message?: string;
  /** Echoed back so the form keeps what the player typed. */
  values?: Record<string, string>;
}

const email = z.email("Enter a valid email address.");
const password = z
  .string()
  .min(6, "Your password needs at least 6 characters.")
  .max(128, "Keep your password to 128 characters.");
const displayName = z
  .string()
  .trim()
  .min(2, "Choose a display name of at least 2 characters.")
  .max(30, "Keep your display name to 30 characters.")
  .regex(/^[\p{L}\p{N} ._'-]+$/u, "Use letters, numbers, spaces and . _ - ' only.");

const firstIssue = (e: z.ZodError) => e.issues[0]?.message ?? "Check the form and try again.";
const TOO_MANY = "Too many tries just now. Wait a minute and try again.";

function text(form: FormData, key: string): string {
  const v = form.get(key);
  return typeof v === "string" ? v : "";
}

/**
 * After signing up or in: names a new account, and brings along the games this
 * browser played as a guest (except editions the account already played).
 */
async function linkAccount(account: Account, name: string): Promise<void> {
  const guestId = await getGuestId();
  const { error } = await backend().rpc("link_account", {
    p_account_id: account.id,
    p_name: name,
    ...(guestId && { p_guest_id: guestId }),
  });
  // They are signed in either way. The guest's cookie stays, so the next
  // sign-in tries again.
  if (error) console.error(`link_account failed: ${error.message}`);
  else if (guestId) await forgetGuest();
}

/** Creates an account. Games played as a guest come along. */
export async function signUp(_prev: FormState, form: FormData): Promise<FormState> {
  const values = { displayName: text(form, "displayName"), email: text(form, "email") };
  const parsed = z
    .object({ displayName, email, password })
    .safeParse({ ...values, password: text(form, "password") });
  if (!parsed.success) return { error: firstIssue(parsed.error), values };
  const { data: input } = parsed;

  const { data: available, error } = await backend().rpc("display_name_available", {
    p_name: input.displayName,
  });
  if (error) return { error: "We couldn't create your account. Please try again.", values };
  if (!available) return { error: "That display name is taken — try another.", values };

  const result = await signUpWithEmail({
    email: input.email,
    password: input.password,
    name: input.displayName,
  });
  if (!result.ok) {
    if (result.code.startsWith("USER_ALREADY_EXISTS")) {
      const guest = await getGuestId();
      return {
        error: `An account already uses that email. Sign in instead${guest ? " — your game will come with you." : "."}`,
        values,
      };
    }
    if (result.code === "over_request_rate_limit") return { error: TOO_MANY, values };
    return { error: "We couldn't create your account. Please try again.", values };
  }

  await linkAccount(result.data, input.displayName);
  redirect("/play");
}

/** Signs in to an existing account. Games played as a guest come along. */
export async function signIn(_prev: FormState, form: FormData): Promise<FormState> {
  const values = { email: text(form, "email") };
  const parsed = z
    .object({ email, password: z.string().min(1, "Enter your password.") })
    .safeParse({ ...values, password: text(form, "password") });
  if (!parsed.success) return { error: firstIssue(parsed.error), values };

  const result = await signInWithEmail(parsed.data);
  if (!result.ok) {
    if (result.code === "INVALID_EMAIL_OR_PASSWORD") {
      return { error: "That email and password don't match an account.", values };
    }
    if (result.code === "over_request_rate_limit") return { error: TOO_MANY, values };
    return { error: "We couldn't sign you in just now. Please try again.", values };
  }

  await linkAccount(result.data, result.data.name);
  redirect("/play");
}

export async function signOut(): Promise<void> {
  await closeSession();
  redirect("/");
}

/** Emails a link to /reset-password. Never says whether the account exists. */
export async function requestPasswordReset(_prev: FormState, form: FormData): Promise<FormState> {
  const values = { email: text(form, "email") };
  const parsed = email.safeParse(values.email);
  if (!parsed.success) return { error: firstIssue(parsed.error), values };

  const result = await sendPasswordReset(parsed.data, `${SITE_URL}/reset-password`);
  if (!result.ok) {
    return {
      error:
        result.code === "over_request_rate_limit"
          ? TOO_MANY
          : "We couldn't send the email. Please try again.",
      values,
    };
  }
  return {
    message: "If an account uses that email, a link to set a new password is on its way.",
    values,
  };
}

export async function chooseNewPassword(_prev: FormState, form: FormData): Promise<FormState> {
  const parsed = password.safeParse(text(form, "password"));
  if (!parsed.success) return { error: firstIssue(parsed.error) };

  const result = await resetPassword(text(form, "token"), parsed.data);
  if (!result.ok) {
    return {
      error:
        result.code === "INVALID_TOKEN"
          ? "That link has expired or was already used. Ask for a new one."
          : "We couldn't save your password. Please try again.",
    };
  }
  return { message: "Your new password is set. Sign in with it to keep playing." };
}

export async function renameAccount(_prev: FormState, form: FormData): Promise<FormState> {
  const values = { displayName: text(form, "displayName") };
  const parsed = displayName.safeParse(values.displayName);
  if (!parsed.success) return { error: firstIssue(parsed.error), values };

  const player = await getPlayer();
  if (!player || player.isGuest) return { error: "Sign in to change your name.", values };
  const { data, error } = await backend().rpc("set_display_name", {
    p_player_id: player.id,
    p_name: parsed.data,
  });
  if (error) {
    return {
      error:
        error.message === "display_name_taken"
          ? "That display name is taken — try another."
          : "We couldn't save that name. Please try again.",
      values,
    };
  }
  refresh();
  return { message: `You're now ${data}.`, values: { displayName: data } };
}
