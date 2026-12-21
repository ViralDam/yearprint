-- Accounts: display names, and guests' games moving into an account.
-- See scripts/db-test.mjs.

begin;

do $test$
declare
  alice constant text := 'test-alice';
  bob constant text := 'test-bob';
  guest constant text := 'guest:00000000-0000-4000-8000-00000000065e';
  ed_a constant uuid := '00000000-0000-4000-8000-0000000ed00a';
  ed_b constant uuid := '00000000-0000-4000-8000-0000000ed00b';
  n integer;
  name text;
  bob_name text;
  err text;
begin
  -- Fixtures (as admin) ---------------------------------------------------------
  insert into game.editions (id, edition_no, publish_date, status) values
    (ed_a, 990101, game.utc_today() - 9100, 'published'),
    (ed_b, 990102, game.utc_today() - 9101, 'published');
  insert into auth."user" (id, name, email, "emailVerified") values
    (alice, 'Alice', 'alice@yearprint.test', false),
    (bob, 'Bob', 'bob@yearprint.test', false);

  perform set_config('role', 'service_role', true);

  -- Names given at sign-up --------------------------------------------------------
  assert public.link_account(alice, '  Alice   Ink ') = 0, 'nothing to move without a guest';
  assert public.get_display_name(alice) = 'Alice Ink',
    'sign-up stores a cleaned name, got ' || coalesce(public.get_display_name(alice), 'null');

  -- A clashing name gets a suffix instead of failing the sign-up.
  perform public.link_account(bob, 'alice ink');
  bob_name := public.get_display_name(bob);
  assert bob_name ~ '^alice ink-[0-9]{4}$', 'clashing name gets a suffix, got ' || coalesce(bob_name, 'null');

  -- Signing in again never renames.
  perform public.link_account(bob, 'Robert');
  assert public.get_display_name(bob) = bob_name, 'signing in keeps the name';

  -- Name availability ----------------------------------------------------------------
  assert not public.display_name_available('ALICE INK'), 'taken names are unavailable (any case)';
  assert public.display_name_available('Fresh Name'), 'free names are available';
  assert not public.display_name_available('x'), 'too-short names are unavailable';
  assert not public.display_name_available('<script>'), 'odd characters are unavailable';
  assert not public.display_name_available(null), 'no name is unavailable';

  -- Renaming ---------------------------------------------------------------------------
  assert public.set_display_name(alice, 'Alice Prints') = 'Alice Prints', 'rename works';
  assert public.set_display_name(alice, 'ALICE PRINTS') = 'ALICE PRINTS', 'changing your own name''s case works';
  begin
    perform public.set_display_name(alice, bob_name);
    raise exception 'taking another player''s name was allowed';
  exception when others then
    get stacked diagnostics err = message_text;
    assert err = 'display_name_taken', 'taken name rejected, got: ' || err;
  end;
  begin
    perform public.set_display_name(alice, 'a');
    raise exception 'invalid name was allowed';
  exception when others then
    get stacked diagnostics err = message_text;
    assert err = 'display_name_invalid', 'invalid name rejected, got: ' || err;
  end;
  begin
    perform public.set_display_name(guest, 'Sneaky Guest');
    raise exception 'a guest set a display name';
  exception when others then
    get stacked diagnostics err = message_text;
    assert err = 'guests_have_no_profile', 'guests cannot set names, got: ' || err;
  end;

  -- Only accounts take over games, and only from guests -----------------------------------
  begin
    perform public.link_account(guest, 'Sneaky Guest');
    raise exception 'a guest was linked as an account';
  exception when others then
    get stacked diagnostics err = message_text;
    assert err = 'not_signed_in', 'guests cannot be linked, got: ' || err;
  end;
  begin
    perform public.link_account(bob, null, alice);
    raise exception 'an account took over another account''s games';
  exception when others then
    get stacked diagnostics err = message_text;
    assert err = 'not_a_guest', 'accounts cannot be taken over, got: ' || err;
  end;

  -- A guest plays two editions, then signs in as Alice ---------------------------------------
  perform set_config('role', 'postgres', true);
  insert into game.players (id) values (guest);
  insert into game.plays (player_id, edition_id, score) values
    (guest, ed_a, 700), (guest, ed_b, 400), (alice, ed_b, 900);
  perform set_config('role', 'service_role', true);
  assert public.get_display_name(guest) is null, 'guests have no name';

  n := public.link_account(alice, null, guest);
  assert n = 1, 'only the non-conflicting play moves, moved ' || n;
  select count(*) into n from game.plays where player_id = alice;
  assert n = 2, 'alice now has both editions';
  select score into n from game.plays where player_id = alice and edition_id = ed_b;
  assert n = 900, 'alice keeps her own play when both played';
  assert not exists (select 1 from game.players where id = guest), 'the guest is forgotten';
  assert public.link_account(alice, null, guest) = 0, 'linking the same guest again moves nothing';

  -- Deleting the account, as the sign-in service does, takes everything with it --------------
  -- A finished play matters here: deleting one also refreshes the streak.
  perform set_config('role', 'postgres', true);
  update game.plays set finished = true, finished_at = now()
    where player_id = alice and edition_id = ed_b;
  assert exists (select 1 from game.streaks where player_id = alice), 'alice has a streak';
  perform set_config('role', 'amplify_auth', true);
  delete from auth."user" where id = alice;
  perform set_config('role', 'service_role', true);
  assert not exists (select 1 from game.players where id = alice), 'a deleted account leaves no player';
  assert not exists (select 1 from game.plays where player_id = alice), 'a deleted account leaves no plays';
  assert not exists (select 1 from game.streaks where player_id = alice), 'a deleted account leaves no streak';

  raise notice 'ALL ACCOUNT TESTS PASSED';
end
$test$;

select 'ALL ACCOUNT TESTS PASSED' as result;

rollback;
