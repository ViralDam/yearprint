-- A made-up edition dated today, so there is something to play on your machine
-- or on a preview: `pnpm db:seed`. Run it again on another day to move it to
-- that day. It isn't a real Yearprint edition, and it gives nothing away.

begin;

do $guard$
begin
  if exists (select 1 from game.editions where paper_name <> 'The Sample Gazette') then
    raise exception 'This database holds real editions: not adding the sample one.';
  end if;
end
$guard$;

insert into game.editions
  (id, edition_no, publish_date, status, paper_name, motto, teaser_deck, weather, index_note)
values (
  '00000000-0000-4000-8000-000000000001', 1, game.utc_today(), 'published',
  'The Sample Gazette', 'Every Word Invented',
  'A paper with nothing in it, for trying the game out — but which year?',
  '{"title": "Weather", "date": "Today", "temp": "18°", "text": "Dry, with placeholders from the west."}',
  'Every story in this paper is made up.'
)
on conflict (id) do update set publish_date = excluded.publish_date;

-- Fresh content on every run; plays of the edition are kept.
delete from game.items where edition_id = '00000000-0000-4000-8000-000000000001';
delete from game.sections where edition_id = '00000000-0000-4000-8000-000000000001';

insert into game.edition_answers (edition_id, answer_year)
values ('00000000-0000-4000-8000-000000000001', 1999)
on conflict (edition_id) do nothing;

insert into game.sections
  (id, edition_id, slug, name, short_name, icon, cost, folio, description, sort)
values
  ('00000000-0000-4000-8000-000000000011', '00000000-0000-4000-8000-000000000001', 'politics', 'World & Politics', 'Politics', '🌍', 200, 'A4', 'A made-up page about leaders.', 0),
  ('00000000-0000-4000-8000-000000000012', '00000000-0000-4000-8000-000000000001', 'technology', 'Technology', 'Tech', '💾', 150, 'B1', 'A made-up page about gadgets.', 1),
  ('00000000-0000-4000-8000-000000000013', '00000000-0000-4000-8000-000000000001', 'sports', 'Sports', 'Sports', '🏅', 100, 'C1', 'A made-up page about results.', 2);

with added as (
  insert into game.items
    (edition_id, section_id, slot, kind, sort, feature, kicker, headline, deck, byline, dateline, lead, greek_lines, continued, body, price)
  values
    ('00000000-0000-4000-8000-000000000001', null, 'lead', 'article', 0, true, 'Sample story', 'Sample Lead Story Fills the Front Page', 'It stands in for the biggest story of the year.', 'By A. Placeholder', 'THE CAPITAL', 'This is where the lead story goes. It describes the year without giving it away.', 6, 'Continued inside', null, null),
    ('00000000-0000-4000-8000-000000000001', null, 'rail', 'article', 1, false, 'Sample story', 'A Second Headline Runs Down the Side', null, 'By B. Placeholder', null, 'A shorter story for the column beside the lead.', 4, null, null, null),
    ('00000000-0000-4000-8000-000000000001', null, 'row', 'article', 2, false, 'Sample story', 'Three Stories Share a Row Below', null, null, null, 'The first of the smaller stories.', 3, null, null, null),
    ('00000000-0000-4000-8000-000000000001', null, 'row', 'article', 3, false, 'Sample story', 'The Second of the Three Is Here', null, null, null, 'The second of the smaller stories.', 3, null, null, null),
    ('00000000-0000-4000-8000-000000000001', null, 'bottom', 'article', 4, false, 'Sample story', 'One Last Story at the Foot of the Page', null, null, null, 'It sits at the bottom, next to an advert.', 3, null, null, null),
    ('00000000-0000-4000-8000-000000000001', null, 'front_ad', 'ad', 5, false, null, 'Sample Advert', null, null, null, null, null, null, 'Buy a placeholder today.', '$1'),
    ('00000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-000000000011', null, 'article', 0, false, 'Sample story', 'Leaders Meet to Discuss Samples', null, null, null, 'An inside story, which names names.', null, null, null, null),
    ('00000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-000000000011', null, 'figures', 1, false, null, 'In Figures', null, null, null, null, null, null, E'Samples read: 12\nSamples left: 3', null),
    ('00000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-000000000012', null, 'article', 0, false, 'Sample story', 'A New Gadget Does What the Old One Did', null, null, null, 'An inside story about technology.', null, null, null, null),
    ('00000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-000000000013', null, 'article', 0, false, 'Sample story', 'The Home Side Wins, as Samples Do', null, null, null, 'An inside story about sport.', null, null, null, null)
  returning id, headline
)
insert into game.item_reveals (item_id, why)
select id, 'Made up for the sample edition: “' || headline || '” never happened.' from added;

commit;
