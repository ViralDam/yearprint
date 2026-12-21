-- The game itself: the edition, starting, unfolding, guessing and the reveal.
-- See scripts/db-test.mjs.

begin;

-- Fixtures (as the admin role) ------------------------------------------------

insert into auth."user" (id, name, email, "emailVerified") values
  ('test-player-a', 'Player A', 'player-a@yearprint.test', false);

insert into game.editions (id, edition_no, publish_date, status) values
  ('00000000-0000-4000-8000-00000000e001', 990001, game.utc_today() - 9000, 'published'),
  ('00000000-0000-4000-8000-00000000e002', 990002, game.utc_today() - 9001, 'draft'),
  ('00000000-0000-4000-8000-00000000e003', 990003, game.utc_today() + 9000, 'published');

insert into game.edition_answers (edition_id, answer_year) values
  ('00000000-0000-4000-8000-00000000e001', 1984),
  ('00000000-0000-4000-8000-00000000e002', 1984),
  ('00000000-0000-4000-8000-00000000e003', 1984);

insert into game.sections (id, edition_id, slug, name, short_name, icon, cost, folio, description, sort) values
  ('00000000-0000-4000-8000-00000000c001', '00000000-0000-4000-8000-00000000e001', 'politics', 'World & Politics', 'Politics', '🌍', 200, 'A4', 'Leaders.', 0),
  ('00000000-0000-4000-8000-00000000c002', '00000000-0000-4000-8000-00000000e001', 'sports', 'Sports', 'Sports', '🏅', 100, 'C1', 'Results.', 1);

insert into game.items (id, edition_id, section_id, slot, kind, sort, headline, lead, body, price) values
  ('00000000-0000-4000-8000-00000000f001', '00000000-0000-4000-8000-00000000e001', null, 'lead', 'article', 0, 'Front lead', 'A coy lead.', null, null),
  ('00000000-0000-4000-8000-00000000f002', '00000000-0000-4000-8000-00000000e001', null, 'front_ad', 'ad', 1, 'An advert', null, 'Buy now.', '$1'),
  ('00000000-0000-4000-8000-00000000f003', '00000000-0000-4000-8000-00000000e001', '00000000-0000-4000-8000-00000000c001', null, 'article', 0, 'Politics one', 'Names, at last.', null, null),
  ('00000000-0000-4000-8000-00000000f004', '00000000-0000-4000-8000-00000000e001', '00000000-0000-4000-8000-00000000c001', null, 'figures', 1, 'Figures', null, 'a\nb', null),
  ('00000000-0000-4000-8000-00000000f005', '00000000-0000-4000-8000-00000000e001', '00000000-0000-4000-8000-00000000c002', null, 'article', 0, 'Sports one', 'A record.', null, null);

insert into game.item_reveals (item_id, why)
select id, 'WHY-' || headline from game.items
where edition_id = '00000000-0000-4000-8000-00000000e001';

-- Tests --------------------------------------------------------------------------

do $test$
declare
  player_a constant text := 'test-player-a';
  guest_b constant text := 'guest:00000000-0000-4000-8000-0000000000b2';
  archive constant uuid := '00000000-0000-4000-8000-00000000e001';
  ed jsonb;
  st jsonb;
  r jsonb;
  play_a uuid;
  play_b uuid;
  n integer;
  err text;
begin
  -- Everything below runs as the site's server does --------------------------
  perform set_config('role', 'service_role', true);

  -- The edition --------------------------------------------------------------
  ed := public.get_edition();
  assert ed is null or ed::text not like '%"why"%', 'today''s edition must not include reveal notes';
  assert ed is null or not (ed -> 'edition' ? 'answer_year'), 'today''s edition must not include the answer';

  ed := public.get_edition(990001);
  assert ed is not null, 'a published past edition is readable by number';
  assert (ed -> 'edition' ->> 'id')::uuid = archive, 'get_edition returns the requested edition';
  assert jsonb_array_length(ed -> 'front') = 2, 'front page has 2 items';
  assert jsonb_array_length(ed -> 'sections') = 2, 'section list has 2 sections';
  assert (ed -> 'sections' -> 0 ->> 'cost')::int = 200, 'section costs are listed';
  assert not (ed -> 'sections' -> 0 ? 'items'), 'section list carries no items';
  assert ed::text not like '%WHY-%', 'get_edition leaks no reveal notes';
  assert public.get_edition(990002) is null, 'draft editions are hidden';
  assert public.get_edition(990003) is null, 'future editions are hidden';
  assert not (ed ->> 'is_today')::boolean, 'a past edition is not today''s';

  begin
    perform public.start_play(null, archive);
    raise exception 'start_play without a player was allowed';
  exception when invalid_authorization_specification then null;
  end;
  begin
    perform public.start_play('test-nobody', archive);
    raise exception 'start_play for an unknown account was allowed';
  exception when foreign_key_violation then null;
  end;
  begin
    perform public.start_play('guest:me', archive);
    raise exception 'start_play for a malformed guest id was allowed';
  exception when check_violation then null;
  end;

  -- Player A (registered) ----------------------------------------------------
  assert public.get_play(player_a, archive) is null, 'no play before starting';

  st := public.start_play(player_a, archive);
  play_a := (st -> 'play' ->> 'id')::uuid;
  assert (st -> 'play' ->> 'score')::int = 1000, 'a play starts at 1000';
  assert not (st -> 'play' ->> 'ranked')::boolean, 'a play of a past edition is unranked';
  assert jsonb_typeof(st -> 'reveal') = 'null', 'no reveal before finishing';
  assert (public.start_play(player_a, archive) -> 'play' ->> 'id')::uuid = play_a, 'start_play resumes the same play';

  r := public.unfold_section(player_a, play_a, 'sports');
  assert (r -> 'play' ->> 'score')::int = 900, 'unfolding sports costs 100';
  assert jsonb_array_length(r -> 'section' -> 'items') = 1, 'unfold returns the section items';
  assert r::text not like '%WHY-%', 'unfold leaks no reveal notes';
  r := public.unfold_section(player_a, play_a, 'sports');
  assert (r -> 'play' ->> 'score')::int = 900, 'unfolding the same section again is free';

  begin
    perform public.unfold_section(player_a, play_a, 'nope');
    raise exception 'unknown section was allowed';
  exception when others then
    get stacked diagnostics err = message_text;
    assert err = 'section_not_found', 'unknown section rejected, got: ' || err;
  end;

  st := public.get_play(player_a, archive);
  assert st -> 'sections' ? 'sports', 'resumed state includes unfolded sections';
  assert not (st -> 'sections' ? 'politics'), 'resumed state excludes unpaid sections';
  assert st::text not like '%WHY-%', 'resumed state leaks no reveal notes';

  foreach n in array array[1959, 2021] loop
    begin
      perform public.submit_guess(player_a, play_a, n);
      raise exception 'year % was allowed', n;
    exception when others then
      get stacked diagnostics err = message_text;
      assert err = 'year_out_of_range', 'out-of-range year rejected, got: ' || err;
    end;
  end loop;

  r := public.submit_guess(player_a, play_a, 1970);
  assert r ->> 'result' = 'later', '1970 < 1984 says later';
  assert (r -> 'play' ->> 'score')::int = 800, 'a wrong guess costs 100';
  assert jsonb_typeof(r -> 'reveal') = 'null', 'no reveal after a miss';

  begin
    perform public.submit_guess(player_a, play_a, 1970);
    raise exception 'repeat guess was allowed';
  exception when others then
    get stacked diagnostics err = message_text;
    assert err = 'already_guessed', 'repeat guess rejected, got: ' || err;
  end;

  r := public.submit_guess(player_a, play_a, 1990);
  assert r ->> 'result' = 'earlier', '1990 > 1984 says earlier';
  assert (r -> 'play' ->> 'score')::int = 700, 'second miss costs 100';

  r := public.submit_guess(player_a, play_a, 1984);
  assert r ->> 'result' = 'hit', 'exact guess is a hit';
  assert (r -> 'play' ->> 'finished')::boolean and (r -> 'play' ->> 'won')::boolean, 'a hit wins and finishes';
  assert (r -> 'play' ->> 'score')::int = 700, 'a hit keeps the remaining score';
  assert jsonb_array_length(r -> 'play' -> 'guesses') = 3, 'all guesses recorded';
  assert r -> 'play' -> 'guesses' -> 0 ->> 'result' = 'later', 'guess hints recorded';
  assert (r -> 'reveal' ->> 'answer_year')::int = 1984, 'reveal names the year';
  assert (select count(*) from jsonb_object_keys(r -> 'reveal' -> 'front_why')) = 2, 'reveal has every front note';
  assert jsonb_array_length(r -> 'reveal' -> 'sections') = 2, 'reveal has every section';
  assert r -> 'reveal' -> 'sections' -> 0 -> 'items' -> 0 ->> 'why' = 'WHY-Politics one', 'reveal includes section notes';

  begin
    perform public.submit_guess(player_a, play_a, 2000);
    raise exception 'guess after finishing was allowed';
  exception when others then
    get stacked diagnostics err = message_text;
    assert err = 'play_finished', 'guess after finish rejected, got: ' || err;
  end;
  begin
    perform public.unfold_section(player_a, play_a, 'politics');
    raise exception 'unfold after finishing was allowed';
  exception when others then
    get stacked diagnostics err = message_text;
    assert err = 'play_finished', 'unfold after finish rejected, got: ' || err;
  end;

  st := public.get_play(player_a, archive);
  assert (st -> 'reveal' ->> 'answer_year')::int = 1984, 'finished state includes the reveal';

  -- Guest B ---------------------------------------------
  begin
    perform public.unfold_section(guest_b, play_a, 'politics');
    raise exception 'another user''s play was usable';
  exception when others then
    get stacked diagnostics err = message_text;
    assert err = 'play_not_found', 'other users'' plays are not found, got: ' || err;
  end;
  assert public.get_play(guest_b, archive) is null, 'a guest does not see other players'' plays';

  play_b := (public.start_play(guest_b, archive) -> 'play' ->> 'id')::uuid;
  r := public.unfold_section(guest_b, play_b, 'politics');
  assert (r -> 'play' ->> 'score')::int = 800, 'politics costs 200';
  perform public.submit_guess(guest_b, play_b, 1960);
  perform public.submit_guess(guest_b, play_b, 2020);
  r := public.submit_guess(guest_b, play_b, 1983);
  assert (r -> 'play' ->> 'finished')::boolean, 'third miss finishes the play';
  assert not (r -> 'play' ->> 'won')::boolean, 'third miss loses';
  assert (r -> 'play' ->> 'score')::int = 0, 'losing scores 0';
  assert (r -> 'reveal' ->> 'answer_year')::int = 1984, 'losing still reveals the year';

  raise notice 'ALL GAME FUNCTION TESTS PASSED';
end
$test$;

select 'ALL GAME FUNCTION TESTS PASSED' as result;

rollback;
