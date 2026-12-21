-- Who can reach what. Only the site's server may call the API, nobody reaches a
-- table except through it, and not even the server can change an edition.
-- See scripts/db-test.mjs.

begin;

do $test$
declare
  api constant text[] := array[
    'display_name_available', 'get_display_name', 'get_edition', 'get_leaderboard', 'get_play',
    'get_stats', 'get_streak', 'link_account', 'set_display_name', 'start_play', 'submit_guess',
    'unfold_section'
  ];
  found text[];
  f record;
  t record;
  r text;
begin
  select array_agg(p.proname::text order by p.proname) into found
  from pg_proc p where p.pronamespace = 'public'::regnamespace;
  assert found = api, 'public holds exactly the API functions, got ' || found::text;

  for f in
    select p.oid, p.oid::regprocedure::text as name, p.prosecdef, p.proconfig
    from pg_proc p where p.pronamespace in ('public'::regnamespace, 'game'::regnamespace)
  loop
    foreach r in array array['anon', 'authenticated'] loop
      assert not has_function_privilege(r, f.oid, 'execute'), r || ' can execute ' || f.name;
    end loop;
    assert has_function_privilege('service_role', f.oid, 'execute'), 'the server cannot execute ' || f.name;
    -- Only the streak trigger runs as its owner, which nobody can call directly
    -- (see migrations/20261221230000_delete_accounts.sql).
    assert f.prosecdef = (f.name = 'game.on_play_changed()'),
      f.name || ' should' || case when f.prosecdef then ' not' else '' end || ' be security definer';
    assert f.proconfig @> array['search_path=""'], f.name || ' has no fixed search_path';
  end loop;

  assert not exists (
    select 1 from pg_class where relnamespace = 'public'::regnamespace and relkind in ('r', 'v', 'm', 'p')
  ), 'there are tables or views in public, where the Data API could serve them';

  foreach r in array array['anon', 'authenticated'] loop
    assert not has_schema_privilege(r, 'game', 'usage'), r || ' can use the game schema';
  end loop;

  for t in
    select c.oid, c.relname, c.relrowsecurity
    from pg_class c where c.relnamespace = 'game'::regnamespace and c.relkind = 'r'
  loop
    assert t.relrowsecurity, 'row level security is off on ' || t.relname;
    foreach r in array array['anon', 'authenticated'] loop
      assert not has_table_privilege(r, t.oid, 'select, insert, update, delete'),
        r || ' has a grant on ' || t.relname;
    end loop;
    if t.relname not in ('players', 'plays', 'streaks') then
      assert not has_table_privilege('service_role', t.oid, 'insert, update, delete, truncate'),
        'the server can change ' || t.relname;
    end if;
  end loop;

  assert not exists (select 1 from pg_policy pol join pg_class c on c.oid = pol.polrelid
                     where c.relnamespace = 'game'::regnamespace), 'game tables have no policies';

  raise notice 'ALL ACCESS TESTS PASSED';
end
$test$;

select 'ALL ACCESS TESTS PASSED' as result;

rollback;
