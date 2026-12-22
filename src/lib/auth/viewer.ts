import "server-only";
import { connection } from "next/server";
import { backend } from "@/lib/backend/client";
import { getPlayer } from "./player";

export interface Viewer {
  /** Has played, but has no account: no display name, and never ranks. */
  isGuest: boolean;
  email: string | null;
  displayName: string | null;
}

/**
 * Who is looking at the page, or null for someone who never played. Request-time
 * only, so render callers inside a <Suspense> boundary.
 */
export async function getViewer(): Promise<Viewer | null> {
  await connection();
  const player = await getPlayer();
  if (!player) return null;
  if (player.isGuest) return { isGuest: true, email: null, displayName: null };

  const { data } = await backend().rpc("get_display_name", { p_player_id: player.id });
  return { isGuest: false, email: player.email, displayName: data };
}
