import "server-only";
import { cacheLife, cacheTag } from "next/cache";
import { connection } from "next/server";
import { getPlayer } from "@/lib/auth/player";
import { backend } from "@/lib/backend/client";
import type { EditionPayload, PlayerStats, PlayerStreak, PlayState } from "./types";

/**
 * The edition the site should show: today's (UTC), or, when none is dated
 * today, the newest past one, so the stands are never empty. A past edition can
 * still be played, but its plays are unranked. Null when there is no edition.
 *
 * Request-time only, so render callers inside a <Suspense> boundary: a build has
 * no backend to ask, and an edition baked in at build time would be yesterday's.
 */
export async function getCurrentEdition(): Promise<EditionPayload | null> {
  await connection();
  return loadCurrentEdition(new Date().toISOString().slice(0, 10));
}

/**
 * The same for everyone, so it's cached. The date is part of the cache key,
 * which turns the page at midnight UTC instead of a few minutes later.
 */
// eslint-disable-next-line @typescript-eslint/no-unused-vars
async function loadCurrentEdition(utcDate: string): Promise<EditionPayload | null> {
  "use cache";
  cacheTag("edition");

  const { data, error } = await backend().rpc("get_edition");
  if (error) throw new Error(`get_edition failed: ${error.message}`);
  // Don't hold on to empty stands: the first edition should show right away.
  if (data) cacheLife("minutes");
  else cacheLife("seconds");
  return data as unknown as EditionPayload | null;
}

/** The player's stats, or null for someone who never played. */
export async function getMyStats(): Promise<PlayerStats | null> {
  await connection();
  const player = await getPlayer();
  if (!player) return null;
  const { data, error } = await backend().rpc("get_stats", { p_player_id: player.id });
  if (error) throw new Error(`get_stats failed: ${error.message}`);
  return data as unknown as PlayerStats;
}

/** The player's streak (accounts and guests), or null for someone who never played. */
export async function getMyStreak(): Promise<PlayerStreak | null> {
  await connection();
  const player = await getPlayer();
  if (!player) return null;
  const { data, error } = await backend().rpc("get_streak", { p_player_id: player.id });
  if (error) throw new Error(`get_streak failed: ${error.message}`);
  return data as unknown as PlayerStreak;
}

/**
 * The player's state for an edition, or null when they haven't started it.
 * Always read at request time (it changes with every unfold and guess), so call
 * it from inside a <Suspense> boundary.
 */
export async function getMyPlay(editionId: string): Promise<PlayState | null> {
  await connection();
  const player = await getPlayer();
  if (!player) return null;
  const { data, error } = await backend().rpc("get_play", {
    p_player_id: player.id,
    p_edition_id: editionId,
  });
  if (error) throw new Error(`get_play failed: ${error.message}`);
  return data as unknown as PlayState | null;
}
