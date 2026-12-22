-- The leaderboard and the stats. The database's own editions are hidden (drafted
-- and moved out of the way) for the duration, so streaks only see the fixtures.
-- See scripts/db-test.mjs.

begin;

do $test$
declare
  alice constant text := 'test-alice';
  bob   constant text := 'test-bob';
  carol constant text := 'test-carol';
  dave  constant text := 'test-dave';
  eve   constant text := 'test-eve';
  guest constant text := 'guest:00000000-0000-4000-8000-0000000065e7';
  e0 constant uuid := '00000000-0000-4000-8000-0000000e0000';  -- today
  e1 constant uuid := '00000000-0000-4000-8000-0000000e0001';  -- yesterday
  e2 constant uuid := '00000000-0000-4000-8000-0000000e0002';
  e3 constant uuid := '00000000-0000-4000-8000-0000000e0003';
  e4 constant uuid := '00000000-0000-4000-8000-0000000e0004';
  draft constant uuid := '00000000-0000-4000-8000-0000000e00df';
  today constant date := game.utc_today();
  b jsonb;
  s jsonb;
begin
  -- Fixtures (as admin) ---------------------------------------------------------
  update game.editions set status = 'draft', publish_date = publish_date + 100000
  where edition_no < 990000;

  insert into game.editions (id, edition_no, publish_date, status) values
    (e0, 990200, today,     'published'),
    (e1, 990201, today - 1, 'published'),
    (e2, 990202, today - 2, 'published'),
    (e3, 990203, today - 3, 'published'),
    (e4, 990204, today - 4, 'published'),
    (draft, 990205, today - 5, 'draft');

  insert into auth."user" (id, name, email, "emailVerified") values
    (alice, 'Alice', 'alice@lb.test', false),
    (bob,   'Bob',   'bob@lb.test',   false),
    (carol, 'Carol', 'carol@lb.test', false),
    (dave,  'Dave',  'dave@lb.test',  false),
    (eve,   'Eve',   'eve@lb.test',   false);
  insert into game.players (id, display_name) values
    (alice, 'Alice'), (bob, 'Bob'), (carol, 'Carol'), (dave, 'Dave'), (eve, 'Eve'), (guest, null);

  -- Yesterday's board.
  insert into game.plays (player_id, edition_id, score, guesses, unfolded, finished, won, ranked, finished_at) values
    (bob,   e1, 800, '{2006}',           '{sports,ads}', true, true,  true,  now() - interval '50 minutes'),
    (alice, e1, 800, '{2000,2006}',      '{sports}',     true, true,  true,  now() - interval '40 minutes'),
    (dave,  e1, 800, '{2011,2006}',      '{ads}',        true, true,  true,  now() - interval '30 minutes'),
    (carol, e1,   0, '{1990,2015,2005}', '{}',           true, false, true,  now() - interval '20 minutes'),
    (guest, e1, 900, '{2000,2006}',      '{}',           true, true,  true,  now() - interval '10 minutes'),
    (eve,   e1, 500, '{2006}',           '{politics,tech,ads}', true, true, false, now() - interval '5 minutes'),
    (alice, draft, 1000, '{2006}',       '{}',           true, true,  true,  now());

  -- Alice's run: won e4, won e3, lost e2, won e1, today not played yet.
  insert into game.plays (player_id, edition_id, score, guesses, unfolded, finished, won, ranked, finished_at) values
    (alice, e4, 1000, '{1993}',           '{}', true, true,  true, now()),
    (alice, e3,  900, '{1980,1993}',      '{}', true, true,  true, now()),
    (alice, e2,    0, '{1960,1970,1980}', '{}', true, false, true, now());

  -- Dave is part-way through today's edition.
  insert into game.plays (player_id, edition_id, score, guesses, unfolded, finished, won, ranked, finished_at) values
    (dave, e0, 900, '{1990}', '{}', false, false, true, null);

  -- Alice ---------------------------------------------------------------------------
  perform set_config('role', 'service_role', true);

  b := public.get_leaderboard(alice, e1);
  assert (b ->> 'total')::int = 4, 'board has the 4 ranked account plays, got ' || (b ->> 'total');
  assert (select string_agg(r ->> 'name', ',' order by (r ->> 'rank')::int)
          from jsonb_array_elements(b -> 'rows') r) = 'Bob,Alice,Dave,Carol',
    'ordered by score, guesses, pages, finish time: ' || (b -> 'rows')::text;
  assert b::text not like '%' || bob || '%', 'no player ids leave the database';
  assert jsonb_typeof(b -> 'would_be') = 'null', 'a ranked player has no would-be rank';
  assert jsonb_array_length(public.get_leaderboard(alice, e1, 2) -> 'rows') = 2, 'limit caps the rows';
  assert public.get_leaderboard(alice, draft) is null, 'draft editions have no board, even when played';

  b := public.get_leaderboard(alice, e1, 1);
  assert (b -> 'you' ->> 'rank')::int = 2, 'alice sees her own rank outside the top rows';
  assert not (b -> 'rows' -> 0 ->> 'you')::boolean, 'other rows are not flagged as you';
  assert (public.get_leaderboard(alice, e1) -> 'rows' -> 1 ->> 'you')::boolean, 'her row is flagged as you';

  assert public.get_leaderboard(alice, e0) is null, 'no board for an edition alice has not finished';

  s := public.get_stats(alice);
  assert (s ->> 'played')::int = 5, 'played counts finished plays, got ' || (s ->> 'played');
  assert (s ->> 'wins')::int = 4, 'wins, got ' || (s ->> 'wins');
  assert (s ->> 'win_rate')::int = 80, 'win rate, got ' || (s ->> 'win_rate');
  assert (s ->> 'current_streak')::int = 4, 'a loss still counts as a day played, and today unplayed keeps the streak, got ' || (s ->> 'current_streak');
  assert (s ->> 'max_streak')::int = 4, 'best streak, got ' || (s ->> 'max_streak');
  assert (s ->> 'best_win_streak')::int = 2, 'best winning run, got ' || (s ->> 'best_win_streak');
  assert s -> 'distribution' = '{"1": 2, "2": 2, "3": 0, "x": 1}'::jsonb,
    'distribution by guesses, got ' || (s -> 'distribution')::text;

  -- Winning today extends the streak and opens today's board.
  perform set_config('role', 'postgres', true);
  insert into game.plays (player_id, edition_id, score, guesses, unfolded, finished, won, ranked, finished_at)
  values (alice, e0, 1000, '{1993}', '{}', true, true, true, now());
  perform set_config('role', 'service_role', true);
  s := public.get_stats(alice);
  assert (s ->> 'current_streak')::int = 5, 'playing today extends the streak, got ' || (s ->> 'current_streak');
  assert (s ->> 'best_win_streak')::int = 2, 'two wins in a row again, got ' || (s ->> 'best_win_streak');
  b := public.get_leaderboard(alice, e0);
  assert (b ->> 'total')::int = 1 and (b -> 'you' ->> 'rank')::int = 1,
    'finishing today opens its board, got ' || coalesce(b::text, 'null');

  -- Dave hasn't finished today: no board yet, though yesterday's is open.
  assert public.get_leaderboard(dave, e0) is null, 'an unfinished play does not open the board';
  assert public.get_leaderboard(dave, e1) is not null, 'a finished play does';

  -- Carol lost yesterday: that still counts as a day played, but not as a win.
  s := public.get_stats(carol);
  assert (s ->> 'current_streak')::int = 1 and (s ->> 'max_streak')::int = 1, 'a loss keeps a played streak';
  assert (s ->> 'best_win_streak')::int = 0, 'a loss is no winning run';

  -- Eve's archive play isn't ranked, but she gets a would-be rank.
  b := public.get_leaderboard(eve, e1);
  assert jsonb_typeof(b -> 'you') = 'null', 'an unranked play has no row';
  assert (b ->> 'would_be')::int = 4, 'eve''s unranked 500 would have been 4th, got ' || (b ->> 'would_be');

  -- Guest: finished yesterday's edition, but guests never see the board.
  assert public.get_leaderboard(guest, e1) is null, 'a guest gets no board';

  -- The guest signs up. Their play joins the board.
  perform set_config('role', 'postgres', true);
  insert into auth."user" (id, name, email, "emailVerified") values ('test-frank', 'Frank', 'frank@lb.test', false);
  perform set_config('role', 'service_role', true);
  assert public.link_account('test-frank', 'Frank', guest) = 1, 'the guest''s play moves to the account';
  b := public.get_leaderboard('test-frank', e1);
  assert (b ->> 'total')::int = 5, 'the converted guest joins the board, got ' || coalesce(b ->> 'total', 'null');
  assert (b -> 'you' ->> 'rank')::int = 1, 'their 900 takes first, got ' || (b -> 'you' ->> 'rank');

  raise notice 'ALL LEADERBOARD TESTS PASSED';
end
$test$;

select 'ALL LEADERBOARD TESTS PASSED' as result;

rollback;
