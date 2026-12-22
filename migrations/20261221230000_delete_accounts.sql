-- Let accounts with a finished game be deleted.
--
-- Deleting an account cascades to its plays, and each finished play refreshes
-- its player's streak through a trigger. That trigger ran as whoever deleted
-- the account, which is the sign-in service, and that role can't see `game`, so
-- the whole delete failed. Now the trigger runs as the owner of the tables.
--
-- That opens nothing up: Postgres refuses to call a trigger function directly,
-- and this one only recomputes the streak of the player whose play changed.
alter function game.on_play_changed() security definer;
