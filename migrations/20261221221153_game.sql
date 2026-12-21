-- Yearprint: tables, rules and the API the site calls.
--
-- Golden rule: the browser never receives anything the player hasn't paid for.
--
-- * Every table lives in the private `game` schema. The Data API only serves
--   `public`, so no query can reach a table directly, not even from the site's
--   own server: the functions in `public` are the only way in.
-- * Those functions run only for `service_role`, which is the site's server
--   signing with its AWS role. Browsers (`anon`, `authenticated`) are granted
--   nothing at all.
-- * The server says who is playing through p_player_id: an account's id from its
--   verified session, or `guest:<uuid>` from the guest's httpOnly cookie. The
--   rules below are enforced here whatever the server sends.
--
-- Errors are raised with short codes in the message (e.g. 'play_finished') for
-- the app to map (src/lib/game/errors.ts).

create schema game;

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

-- Editions roll over at midnight UTC.
create function game.utc_today()
returns date
language sql
stable
set search_path = ''
as $$
  select (now() at time zone 'utc')::date
$$;

create function game.is_guest(p_player_id text)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select p_player_id like 'guest:%'
$$;

-- The cleaned display name, or null if it breaks the rules: 2–30 characters,
-- letters, digits, spaces and . _ - '
create function game.clean_display_name(p_name text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case
    when char_length(btrim(p_name)) between 2 and 30
      and btrim(p_name) ~ '^[[:alnum:] ._''-]+$'
      then regexp_replace(btrim(p_name), '\s+', ' ', 'g')
  end
$$;

-- ---------------------------------------------------------------------------
-- Editions and their content
-- ---------------------------------------------------------------------------

create table game.editions (
  id uuid primary key default gen_random_uuid(),
  edition_no integer not null unique check (edition_no > 0),
  publish_date date not null unique,
  status text not null default 'draft' check (status in ('draft', 'published')),
  -- Masthead
  paper_name text not null default 'The Daily Chronicle',
  motto text not null default 'The News in Full, Every Morning',
  established text not null default 'Est. 1897',
  edition_label text not null default 'Late City Final',
  price_label text not null default 'Price 75¢',
  edition_tag text not null default 'Special Edition',
  pages_line text not null default '24 Pages · Printed in the Capital',
  -- Landing-page teaser deck under the lead headline ("… — but which year?")
  teaser_deck text,
  -- Front-page boxes: weather {title, date, temp, text}; index footnote
  weather jsonb check (weather is null or jsonb_typeof(weather) = 'object'),
  index_note text,
  created_at timestamptz not null default now()
);

comment on table game.editions is
  'One newspaper per day. Live when status = published and publish_date <= utc_today().';

-- Kept apart from editions so nothing that reads an edition can include it by accident.
create table game.edition_answers (
  edition_id uuid primary key references game.editions (id) on delete cascade,
  answer_year smallint not null check (answer_year between 1960 and 2020)
);

create table game.sections (
  id uuid primary key default gen_random_uuid(),
  edition_id uuid not null references game.editions (id) on delete cascade,
  slug text not null check (slug ~ '^[a-z0-9-]+$'),
  name text not null,
  short_name text not null,
  icon text not null,
  cost integer not null check (cost between 1 and 1000),
  folio text not null,
  description text not null,
  sort smallint not null,
  unique (edition_id, slug),
  unique (edition_id, sort),
  -- Target for the composite foreign key on items
  unique (id, edition_id)
);

-- Front-page items have a slot and no section; inside items have a section and no slot.
create table game.items (
  id uuid primary key default gen_random_uuid(),
  edition_id uuid not null references game.editions (id) on delete cascade,
  section_id uuid,
  slot text check (slot in ('lead', 'rail', 'row', 'bottom', 'front_ad')),
  kind text not null check (kind in ('article', 'ad', 'figures')),
  sort smallint not null default 0,
  feature boolean not null default false,
  kicker text,
  headline text not null,
  deck text,
  image_path text,
  image_alt text,
  image_position text,
  image_variant text check (image_variant in ('wide', 'tall')),
  caption text,
  credit text,
  byline text,
  dateline text,
  lead text,
  greek_lines smallint check (greek_lines between 0 and 12),
  continued text,
  body text,
  price text,
  foreign key (section_id, edition_id)
    references game.sections (id, edition_id) on delete cascade,
  constraint items_front_xor_section check ((section_id is null) = (slot is not null)),
  constraint items_article_has_lead check (kind <> 'article' or lead is not null),
  constraint items_image_has_alt check (image_path is null or image_alt is not null)
);

create index items_edition_section_sort_idx on game.items (edition_id, section_id, sort);
create index items_section_idx on game.items (section_id);

-- "The real story behind it" notes, revealed only when a play is finished.
create table game.item_reveals (
  item_id uuid primary key references game.items (id) on delete cascade,
  why text not null
);

-- ---------------------------------------------------------------------------
-- Players
-- ---------------------------------------------------------------------------

-- Everyone who has played: accounts and guests. The id is the account's auth id
-- or `guest:<uuid>`; auth ids never contain a colon. Only accounts have a
-- display name, so guests never appear on a leaderboard. Deleting the account
-- deletes the player, their plays and their streak.
create table game.players (
  id text primary key,
  account_id text unique
    generated always as (case when id like 'guest:%' then null else id end) stored
    references auth."user" (id) on delete cascade,
  display_name text,
  created_at timestamptz not null default now(),
  constraint players_guest_id_is_uuid check (
    id not like 'guest:%'
    or id ~ '^guest:[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
  ),
  constraint players_guests_are_nameless check (display_name is null or account_id is not null),
  constraint players_display_name_length check (char_length(btrim(display_name)) between 2 and 30)
);

create unique index players_display_name_ci_key on game.players (lower(display_name));

-- One play per player per edition (no replays).
create table game.plays (
  id uuid primary key default gen_random_uuid(),
  player_id text not null references game.players (id) on delete cascade,
  edition_id uuid not null references game.editions (id) on delete cascade,
  score integer not null default 1000 check (score between 0 and 1000),
  guesses smallint[] not null default '{}' check (cardinality(guesses) <= 3),
  unfolded text[] not null default '{}',
  finished boolean not null default false,
  won boolean not null default false,
  -- False for archive plays started after the edition's day; they never rank.
  ranked boolean not null default true,
  started_at timestamptz not null default now(),
  finished_at timestamptz,
  unique (player_id, edition_id),
  constraint plays_finished_at check (finished = (finished_at is not null)),
  constraint plays_won_implies_finished check (not won or finished)
);

create index plays_edition_board_idx on game.plays (edition_id, score desc)
  where finished and ranked;

-- Streaks count days played, not days won: a day counts when the player
-- finishes that day's edition on its own day (a ranked play), whatever the
-- score. Days with no published edition don't break a run, and today's edition
-- only breaks it once the day is over. Archive plays never count.
--
-- They are stored, not walked on every read, so the header can show one on
-- every page. A trigger on plays keeps them in step, and reads apply the decay
-- (game.streak_json), so there is no midnight job.
create table game.streaks (
  player_id text primary key references game.players (id) on delete cascade,
  -- Length of the most recent run, as of last_date.
  current_streak integer not null default 0 check (current_streak >= 0),
  best_streak integer not null default 0 check (best_streak >= current_streak),
  -- Publish date of the last edition in the most recent run.
  last_date date,
  updated_at timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- What the player sees, as JSON
-- ---------------------------------------------------------------------------

-- One item. Never includes the reveal note unless asked.
create function game.item_json(i game.items, with_why boolean)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_strip_nulls(
    (to_jsonb(i) - 'edition_id' - 'section_id')
    || case
         when with_why then jsonb_build_object(
           'why', (select r.why from game.item_reveals r where r.item_id = i.id)
         )
         else '{}'::jsonb
       end
  )
$$;

create function game.section_items(p_section_id uuid, with_why boolean)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select coalesce(jsonb_agg(game.item_json(i, with_why) order by i.sort), '[]'::jsonb)
  from game.items i
  where i.section_id = p_section_id
$$;

-- A play as the client sees it. Each guess carries the hint it earned.
create function game.play_json(p game.plays)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_build_object(
    'id', p.id,
    'edition_id', p.edition_id,
    'score', p.score,
    'guesses', coalesce(
      (
        select jsonb_agg(
          jsonb_build_object(
            'year', g.year,
            'result', case
              when g.year = a.answer_year then 'hit'
              when g.year < a.answer_year then 'later'
              else 'earlier'
            end
          )
          order by g.ord
        )
        from unnest(p.guesses) with ordinality as g (year, ord)
      ),
      '[]'::jsonb
    ),
    'unfolded', to_jsonb(p.unfolded),
    'finished', p.finished,
    'won', p.won,
    'ranked', p.ranked,
    'started_at', p.started_at,
    'finished_at', p.finished_at
  )
  from game.edition_answers a
  where a.edition_id = p.edition_id
$$;

-- Everything held back until the end: the year, every note, every section.
create function game.reveal_json(p_edition_id uuid)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_build_object(
    'answer_year', (
      select a.answer_year from game.edition_answers a where a.edition_id = p_edition_id
    ),
    'front_why', (
      select coalesce(jsonb_object_agg(i.id, r.why), '{}'::jsonb)
      from game.items i
      join game.item_reveals r on r.item_id = i.id
      where i.edition_id = p_edition_id and i.section_id is null
    ),
    'sections', (
      select coalesce(
        jsonb_agg(
          jsonb_build_object('slug', s.slug, 'items', game.section_items(s.id, true))
          order by s.sort
        ),
        '[]'::jsonb
      )
      from game.sections s
      where s.edition_id = p_edition_id
    )
  )
$$;

-- Full state to resume a play: unfolded sections, or the reveal once finished.
create function game.play_state(p game.plays)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_build_object(
    'play', game.play_json(p),
    'sections', case
      when p.finished then '{}'::jsonb
      else (
        select coalesce(jsonb_object_agg(s.slug, game.section_items(s.id, false)), '{}'::jsonb)
        from game.sections s
        where s.edition_id = p.edition_id and s.slug = any (p.unfolded)
      )
    end,
    'reveal', case when p.finished then game.reveal_json(p.edition_id) end
  )
$$;

-- ---------------------------------------------------------------------------
-- Players and plays
-- ---------------------------------------------------------------------------

-- Adds the player on their first play or sign-in.
create function game.ensure_player(p_player_id text)
returns void
language plpgsql
volatile
set search_path = ''
as $$
begin
  if p_player_id is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  insert into game.players (id) values (p_player_id) on conflict (id) do nothing;
end
$$;

-- Locks the player's own unfinished play for the rest of the transaction.
create function game.lock_open_play(p_player_id text, p_play_id uuid)
returns game.plays
language plpgsql
volatile
set search_path = ''
as $$
declare
  p game.plays;
begin
  select * into p
  from game.plays
  where id = p_play_id and player_id = p_player_id
  for update;

  if not found then
    raise exception 'play_not_found';
  end if;
  if p.finished then
    raise exception 'play_finished';
  end if;
  return p;
end
$$;

-- ---------------------------------------------------------------------------
-- Streaks
-- ---------------------------------------------------------------------------

-- Recomputes a player's runs from scratch over the published editions.
create function game.refresh_streak(p_player_id text)
returns void
language plpgsql
volatile
set search_path = ''
as $$
declare
  cur integer;
  best integer;
  last date;
begin
  -- Plays are cascade-deleted with their player; don't recreate a row for them.
  if not exists (select 1 from game.players where id = p_player_id) then
    return;
  end if;

  with e as (
    select
      ed.publish_date,
      row_number() over (order by ed.publish_date) as n,
      exists (
        select 1 from game.plays p
        where p.edition_id = ed.id and p.player_id = p_player_id and p.finished and p.ranked
      ) as done
    from game.editions ed
    where ed.status = 'published' and ed.publish_date <= game.utc_today()
  ),
  -- Gaps and islands: consecutive played editions share n - row_number().
  runs as (
    select count(*)::integer as len, max(publish_date) as last_date
    from (
      select publish_date, n - row_number() over (order by publish_date) as grp
      from e
      where done
    ) x
    group by grp
  )
  select
    coalesce(max(len), 0),
    coalesce((array_agg(len order by last_date desc))[1], 0),
    max(last_date)
  into best, cur, last
  from runs;

  insert into game.streaks (player_id, current_streak, best_streak, last_date, updated_at)
  values (p_player_id, cur, best, last, now())
  on conflict (player_id) do update
  set current_streak = excluded.current_streak,
      best_streak = excluded.best_streak,
      last_date = excluded.last_date,
      updated_at = excluded.updated_at;
end
$$;

-- Refreshes a streak whenever one of the player's ranked plays finishes, moves
-- to another player (a guest signing in) or goes away.
create function game.on_play_changed()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op <> 'INSERT' and old.finished and old.ranked then
    perform game.refresh_streak(old.player_id);
  end if;
  if tg_op <> 'DELETE' and new.finished and new.ranked
     and (tg_op = 'INSERT'
          or new.player_id is distinct from old.player_id
          or not (old.finished and old.ranked)) then
    perform game.refresh_streak(new.player_id);
  end if;
  return null;
end
$$;

create trigger plays_refresh_streak
after insert or delete or update of finished, ranked, player_id, edition_id on game.plays
for each row execute function game.on_play_changed();

-- The player's streak as the app sees it, with the decay applied (if a
-- published edition came and went after the run's last day, the current streak
-- is 0), plus the last 7 UTC days for the results strip. Each day is one of:
-- won / lost (finished on the day; both count), open (today, not finished),
-- skipped (an edition the player didn't finish on its day), none (no edition).
create function game.streak_json(p_player_id text)
returns jsonb
language plpgsql
stable
set search_path = ''
as $$
declare
  s game.streaks;
  today date := game.utc_today();
  alive boolean;
  has_today boolean;
  recent jsonb;
begin
  select * into s from game.streaks where player_id = p_player_id;

  alive := s.last_date is not null and not exists (
    select 1 from game.editions ed
    where ed.status = 'published' and ed.publish_date > s.last_date and ed.publish_date < today
  );

  has_today := exists (
    select 1 from game.editions ed where ed.status = 'published' and ed.publish_date = today
  );

  select jsonb_agg(jsonb_build_object('date', d.day, 'status', d.status) order by d.day)
  into recent
  from (
    select
      g.day::date as day,
      case
        when ed.id is null then 'none'
        when p.won then 'won'
        when p.id is not null then 'lost'
        when g.day::date = today then 'open'
        else 'skipped'
      end as status
    from generate_series(today - 6, today, interval '1 day') as g (day)
    left join game.editions ed on ed.publish_date = g.day::date and ed.status = 'published'
    left join game.plays p
      on p.edition_id = ed.id and p.player_id = p_player_id and p.finished and p.ranked
  ) d;

  return jsonb_build_object(
    'current', case when alive then s.current_streak else 0 end,
    'best', coalesce(s.best_streak, 0),
    'played_today', coalesce(s.last_date = today, false),
    'today_open', has_today and coalesce(s.last_date, '-infinity'::date) < today,
    'recent', recent
  );
end
$$;

-- ---------------------------------------------------------------------------
-- API: the edition
-- ---------------------------------------------------------------------------

-- An edition by number, or the one on the stands: today's (UTC) or, when none is
-- dated today, the newest past one. Front page without reveal notes, plus the
-- folded sections' names and costs. Null when there is no such live edition.
create function public.get_edition(p_edition_no integer default null)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_build_object(
    'edition', to_jsonb(e) - 'status' - 'created_at',
    'is_today', e.publish_date = game.utc_today(),
    'front', (
      select coalesce(jsonb_agg(game.item_json(i, false) order by i.sort), '[]'::jsonb)
      from game.items i
      where i.edition_id = e.id and i.section_id is null
    ),
    'sections', (
      select coalesce(
        jsonb_agg(
          jsonb_build_object(
            'slug', s.slug,
            'name', s.name,
            'short_name', s.short_name,
            'icon', s.icon,
            'cost', s.cost,
            'folio', s.folio,
            'description', s.description
          )
          order by s.sort
        ),
        '[]'::jsonb
      )
      from game.sections s
      where s.edition_id = e.id
    )
  )
  from game.editions e
  where e.status = 'published'
    and e.publish_date <= game.utc_today()
    and (p_edition_no is null or e.edition_no = p_edition_no)
  order by e.publish_date desc
  limit 1
$$;

-- ---------------------------------------------------------------------------
-- API: playing
-- ---------------------------------------------------------------------------
-- The rules, mirrored in src/lib/game/rules.ts (keep them in sync):
--   * a play starts at 1,000 points;
--   * unfolding a section costs that section's points, once;
--   * guesses are years from 1960 to 2020, at most 3, no repeats;
--   * a wrong guess costs 100 and says "later" or "earlier";
--   * an exact guess finishes the play and keeps the remaining score;
--   * a third miss finishes the play with a score of 0;
--   * the score never drops below 0.

-- The player's play of an edition, or null if they haven't started one.
create function public.get_play(p_player_id text, p_edition_id uuid)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select game.play_state(p)
  from game.plays p
  where p.edition_id = p_edition_id and p.player_id = p_player_id
$$;

-- Starts (or resumes) the player's single play of a live edition.
-- Plays started after the edition's own day are unranked (archive plays).
create function public.start_play(p_player_id text, p_edition_id uuid)
returns jsonb
language plpgsql
volatile
set search_path = ''
as $$
declare
  e game.editions;
  p game.plays;
begin
  select * into e
  from game.editions
  where id = p_edition_id
    and status = 'published'
    and publish_date <= game.utc_today();
  if not found then
    raise exception 'edition_not_found';
  end if;

  perform game.ensure_player(p_player_id);
  insert into game.plays (player_id, edition_id, ranked)
  values (p_player_id, e.id, e.publish_date = game.utc_today())
  on conflict (player_id, edition_id) do nothing;

  select * into p from game.plays where player_id = p_player_id and edition_id = e.id;
  return game.play_state(p);
end
$$;

-- Pays for a section (once) and returns its items, without reveal notes.
create function public.unfold_section(p_player_id text, p_play_id uuid, p_slug text)
returns jsonb
language plpgsql
volatile
set search_path = ''
as $$
declare
  p game.plays := game.lock_open_play(p_player_id, p_play_id);
  s game.sections;
begin
  select * into s from game.sections where edition_id = p.edition_id and slug = p_slug;
  if not found then
    raise exception 'section_not_found';
  end if;

  if not (p_slug = any (p.unfolded)) then
    update game.plays
    set unfolded = array_append(unfolded, p_slug),
        score = greatest(0, score - s.cost)
    where id = p.id
    returning * into p;
  end if;

  return jsonb_build_object(
    'play', game.play_json(p),
    'section', jsonb_build_object('slug', s.slug, 'items', game.section_items(s.id, false))
  );
end
$$;

-- Sends a guess to press. Returns the hint and, once finished, the reveal.
create function public.submit_guess(p_player_id text, p_play_id uuid, p_year integer)
returns jsonb
language plpgsql
volatile
set search_path = ''
as $$
declare
  p game.plays := game.lock_open_play(p_player_id, p_play_id);
  answer smallint;
  result text;
  last_guess boolean;
begin
  if p_year is null or p_year < 1960 or p_year > 2020 then
    raise exception 'year_out_of_range';
  end if;
  if p_year = any (p.guesses) then
    raise exception 'already_guessed';
  end if;

  select a.answer_year into answer from game.edition_answers a where a.edition_id = p.edition_id;
  last_guess := cardinality(p.guesses) + 1 >= 3;

  if p_year = answer then
    result := 'hit';
    update game.plays
    set guesses = array_append(guesses, p_year::smallint),
        won = true,
        finished = true,
        finished_at = now()
    where id = p.id
    returning * into p;
  else
    result := case when p_year < answer then 'later' else 'earlier' end;
    update game.plays
    set guesses = array_append(guesses, p_year::smallint),
        score = case when last_guess then 0 else greatest(0, score - 100) end,
        finished = last_guess,
        finished_at = case when last_guess then now() end
    where id = p.id
    returning * into p;
  end if;

  return jsonb_build_object(
    'result', result,
    'play', game.play_json(p),
    'reveal', case when p.finished then game.reveal_json(p.edition_id) end
  );
end
$$;

-- ---------------------------------------------------------------------------
-- API: accounts
-- ---------------------------------------------------------------------------

-- Lets the sign-up form check a name before submitting.
create function public.display_name_available(p_name text)
returns boolean
language sql
stable
set search_path = ''
as $$
  select game.clean_display_name(p_name) is not null
    and not exists (
      select 1 from game.players p
      where lower(p.display_name) = lower(game.clean_display_name(p_name))
    )
$$;

-- An account's display name; null for guests.
create function public.get_display_name(p_player_id text)
returns text
language sql
stable
set search_path = ''
as $$
  select display_name from game.players where id = p_player_id
$$;

-- Changes the account's display name. Returns the stored name.
create function public.set_display_name(p_player_id text, p_name text)
returns text
language plpgsql
volatile
set search_path = ''
as $$
declare
  clean text := game.clean_display_name(p_name);
begin
  if game.is_guest(p_player_id) then
    raise exception 'guests_have_no_profile';
  end if;
  if clean is null then
    raise exception 'display_name_invalid';
  end if;
  perform game.ensure_player(p_player_id);
  begin
    update game.players set display_name = clean where id = p_player_id;
  exception when unique_violation then
    raise exception 'display_name_taken';
  end;
  return clean;
end
$$;

-- Called after every sign-up and sign-in. Two things, both safe to repeat:
--
-- * gives the account a display name if it has none yet. A taken name gets a
--   numeric suffix instead of failing the sign-up; the app checks first.
-- * brings along the games this browser played as a guest, except for editions
--   the account has already played (the account's play wins), and then forgets
--   the guest.
--
-- Returns how many plays moved. The guest id comes from the browser's httpOnly
-- cookie and is random, so holding it is what proves the games are yours.
create function public.link_account(
  p_account_id text,
  p_name text default null,
  p_guest_id text default null
)
returns integer
language plpgsql
volatile
set search_path = ''
as $$
declare
  base text := coalesce(game.clean_display_name(p_name), 'Reader');
  candidate text := base;
  attempts integer := 0;
  moved integer := 0;
begin
  if game.is_guest(p_account_id) then
    raise exception 'not_signed_in';
  end if;
  perform game.ensure_player(p_account_id);

  while exists (select 1 from game.players where id = p_account_id and display_name is null) loop
    begin
      update game.players set display_name = candidate where id = p_account_id;
    exception when unique_violation then
      attempts := attempts + 1;
      if attempts > 20 then
        raise;
      end if;
      candidate := left(base, 25) || '-' || lpad(floor(random() * 10000)::int::text, 4, '0');
    end;
  end loop;

  if p_guest_id is null then
    return 0;
  end if;
  if not game.is_guest(p_guest_id) then
    raise exception 'not_a_guest';
  end if;

  update game.plays p
  set player_id = p_account_id
  where p.player_id = p_guest_id
    and not exists (
      select 1 from game.plays q
      where q.player_id = p_account_id and q.edition_id = p.edition_id
    );
  get diagnostics moved = row_count;
  delete from game.players where id = p_guest_id;
  return moved;
end
$$;

-- ---------------------------------------------------------------------------
-- API: the leaderboard, stats and streaks
-- ---------------------------------------------------------------------------

-- An edition's board: finished, ranked plays by accounts, ordered by score (high
-- first), then fewer guesses, then fewer pages unfolded, then who finished
-- first. It is only handed to an account that has finished its own play of that
-- edition; everyone else gets null. Only display names leave the database.
create function public.get_leaderboard(
  p_player_id text,
  p_edition_id uuid,
  p_limit integer default 50
)
returns jsonb
language sql
stable
set search_path = ''
as $$
  with mine as (
    select p.*
    from game.plays p
    join game.editions e on e.id = p.edition_id
    where p.edition_id = p_edition_id
      and p.player_id = p_player_id
      and p.finished
      and not game.is_guest(p.player_id)
      and e.status = 'published'
      and e.publish_date <= game.utc_today()
  ),
  board as (
    select
      p.player_id,
      pl.display_name,
      p.score,
      cardinality(p.guesses) as guesses,
      cardinality(p.unfolded) as pages,
      p.won,
      p.finished_at,
      row_number() over (
        order by p.score desc, cardinality(p.guesses), cardinality(p.unfolded), p.finished_at
      ) as rank
    from game.plays p
    join mine on mine.edition_id = p.edition_id
    join game.players pl on pl.id = p.player_id
    where p.finished and p.ranked and pl.display_name is not null
  )
  select jsonb_build_object(
    'total', (select count(*) from board),
    'rows', coalesce(
      (
        select jsonb_agg(
          jsonb_build_object(
            'rank', b.rank, 'name', b.display_name, 'score', b.score,
            'guesses', b.guesses, 'pages', b.pages, 'won', b.won,
            'you', b.player_id = p_player_id
          )
          order by b.rank
        )
        from board b
        where b.rank <= least(greatest(coalesce(p_limit, 50), 1), 100)
      ),
      '[]'::jsonb
    ),
    -- The player's own row, even when it's outside the top rows.
    'you', (
      select jsonb_build_object(
        'rank', b.rank, 'name', b.display_name, 'score', b.score,
        'guesses', b.guesses, 'pages', b.pages, 'won', b.won, 'you', true
      )
      from board b
      where b.player_id = p_player_id
    ),
    -- For a finished play that isn't on the board (an archive play): the rank
    -- it would have had.
    'would_be', case
      when not exists (select 1 from board b where b.player_id = p_player_id) then (
        select 1 + count(*)
        from board b
        where (b.score, -b.guesses, -b.pages)
            > (m.score, -cardinality(m.guesses), -cardinality(m.unfolded))
          or (
            (b.score, b.guesses, b.pages)
              = (m.score, cardinality(m.guesses), cardinality(m.unfolded))
            and b.finished_at < m.finished_at
          )
      )
    end
  )
  from mine m
$$;

-- The player's streak (accounts and guests).
create function public.get_streak(p_player_id text)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select game.streak_json(p_player_id)
$$;

-- Totals over every finished play. best_win_streak is the longest run of
-- consecutive daily editions won on their own day; the current and best streaks
-- count days played (see game.streaks).
create function public.get_stats(p_player_id text)
returns jsonb
language sql
stable
set search_path = ''
as $$
  with mine as (
    select p.won, p.score, cardinality(p.guesses) as guesses
    from game.plays p
    where p.player_id = p_player_id and p.finished
  ),
  days as (
    select
      row_number() over (order by e.publish_date) as n,
      exists (
        select 1 from game.plays p
        where p.edition_id = e.id and p.player_id = p_player_id and p.won and p.ranked
      ) as won
    from game.editions e
    where e.status = 'published' and e.publish_date <= game.utc_today()
  ),
  -- Gaps and islands, as in game.refresh_streak.
  win_runs as (
    select count(*) as len
    from (select n - row_number() over (order by n) as grp from days where won) x
    group by grp
  ),
  streak as (
    select game.streak_json(p_player_id) as j
  )
  select jsonb_build_object(
    'played', count(*),
    'wins', count(*) filter (where won),
    'win_rate', coalesce(round(100.0 * count(*) filter (where won) / nullif(count(*), 0)), 0),
    'average_score', coalesce(round(avg(score)), 0),
    'current_streak', (select j -> 'current' from streak),
    'max_streak', (select j -> 'best' from streak),
    'best_win_streak', (select coalesce(max(len), 0) from win_runs),
    'distribution', jsonb_build_object(
      '1', count(*) filter (where won and guesses = 1),
      '2', count(*) filter (where won and guesses = 2),
      '3', count(*) filter (where won and guesses = 3),
      'x', count(*) filter (where not won)
    )
  )
  from mine
$$;

-- ---------------------------------------------------------------------------
-- Access
-- ---------------------------------------------------------------------------
-- Row level security with no policies: even if a table here were ever exposed or
-- granted by mistake, anon and authenticated would read nothing.

alter table game.editions enable row level security;
alter table game.edition_answers enable row level security;
alter table game.sections enable row level security;
alter table game.items enable row level security;
alter table game.item_reveals enable row level security;
alter table game.players enable row level security;
alter table game.plays enable row level security;
alter table game.streaks enable row level security;

-- The functions run as their caller, so the site's server needs what they
-- touch. It can read editions but not change them: publishing connects to the
-- database as its owner instead.
grant usage on schema game to service_role;
grant select
  on game.editions, game.edition_answers, game.sections, game.items, game.item_reveals
  to service_role;
grant select, insert, update, delete on game.players, game.plays, game.streaks to service_role;

revoke all on all functions in schema game from public, anon, authenticated;
grant execute on all functions in schema game to service_role;

revoke all on function
  public.get_edition(integer),
  public.get_play(text, uuid),
  public.start_play(text, uuid),
  public.unfold_section(text, uuid, text),
  public.submit_guess(text, uuid, integer),
  public.display_name_available(text),
  public.get_display_name(text),
  public.set_display_name(text, text),
  public.link_account(text, text, text),
  public.get_leaderboard(text, uuid, integer),
  public.get_streak(text),
  public.get_stats(text)
from public, anon, authenticated;

grant execute on function
  public.get_edition(integer),
  public.get_play(text, uuid),
  public.start_play(text, uuid),
  public.unfold_section(text, uuid, text),
  public.submit_guess(text, uuid, integer),
  public.display_name_available(text),
  public.get_display_name(text),
  public.set_display_name(text, text),
  public.link_account(text, text, text),
  public.get_leaderboard(text, uuid, integer),
  public.get_streak(text),
  public.get_stats(text)
to service_role;
