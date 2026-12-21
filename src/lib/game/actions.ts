"use server";

import { z } from "zod";
import { getOrCreatePlayer, getPlayer } from "@/lib/auth/player";
import { backend } from "@/lib/backend/client";
import { fail, toGameError, type ActionResult } from "./errors";
import { MAX_YEAR, MIN_YEAR } from "./rules";
import type {
  GuessResponse,
  Leaderboard,
  PlayerStats,
  PlayerStreak,
  PlayState,
  UnfoldResult,
} from "./types";

// Server Actions are public POST endpoints: validate every input. All game
// rules are enforced again in Postgres; this only rejects junk early.
const editionId = z.uuid();
const playId = z.uuid();
const slug = z.string().regex(/^[a-z0-9-]{1,40}$/);
const year = z.number().int().min(MIN_YEAR).max(MAX_YEAR);

/** Starts or resumes the player's single play of an edition. New visitors become guests. */
export async function startPlay(id: string): Promise<ActionResult<PlayState>> {
  if (!editionId.safeParse(id).success) return fail("invalid_input");
  const player = await getOrCreatePlayer();
  const { data, error } = await backend().rpc("start_play", {
    p_player_id: player.id,
    p_edition_id: id,
  });
  if (error) return fail(toGameError(error));
  return { ok: true, data: data as unknown as PlayState };
}

/** Pays for a section and returns its items. */
export async function unfoldSection(
  play: string,
  section: string,
): Promise<ActionResult<UnfoldResult>> {
  if (!playId.safeParse(play).success || !slug.safeParse(section).success) {
    return fail("invalid_input");
  }
  const player = await getPlayer();
  if (!player) return fail("not_authenticated");
  const { data, error } = await backend().rpc("unfold_section", {
    p_player_id: player.id,
    p_play_id: play,
    p_slug: section,
  });
  if (error) return fail(toGameError(error));
  return { ok: true, data: data as unknown as UnfoldResult };
}

/** Sends a guess to press. */
export async function submitGuess(
  play: string,
  guess: number,
): Promise<ActionResult<GuessResponse>> {
  if (!playId.safeParse(play).success) return fail("invalid_input");
  if (!year.safeParse(guess).success) return fail("year_out_of_range");
  const player = await getPlayer();
  if (!player) return fail("not_authenticated");
  const { data, error } = await backend().rpc("submit_guess", {
    p_player_id: player.id,
    p_play_id: play,
    p_year: guess,
  });
  if (error) return fail(toGameError(error));
  return { ok: true, data: data as unknown as GuessResponse };
}

export interface ResultsExtras {
  board: Leaderboard | null;
  stats: PlayerStats | null;
  streak: PlayerStreak | null;
}

/**
 * Board, stats and streak for the results card, loaded once finished. The
 * streak is for every player; the board and stats are for accounts only
 * (the database refuses the board to anyone who isn't an account that
 * finished this edition).
 */
export async function loadResultsExtras(id: string): Promise<ActionResult<ResultsExtras>> {
  if (!editionId.safeParse(id).success) return fail("invalid_input");
  const player = await getPlayer();
  if (!player) return { ok: true, data: { board: null, stats: null, streak: null } };

  const me = { p_player_id: player.id };
  const [streak, board, stats] = await Promise.all([
    backend().rpc("get_streak", me),
    player.isGuest
      ? null
      : backend().rpc("get_leaderboard", { ...me, p_edition_id: id, p_limit: 20 }),
    player.isGuest ? null : backend().rpc("get_stats", me),
  ]);
  if (streak.error) return fail(toGameError(streak.error));
  if (board?.error) return fail(toGameError(board.error));
  if (stats?.error) return fail(toGameError(stats.error));
  return {
    ok: true,
    data: {
      board: (board?.data ?? null) as unknown as Leaderboard | null,
      stats: (stats?.data ?? null) as unknown as PlayerStats | null,
      streak: streak.data as unknown as PlayerStreak,
    },
  };
}
