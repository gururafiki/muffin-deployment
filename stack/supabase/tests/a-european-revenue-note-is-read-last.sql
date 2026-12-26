-- A European revenue note is read last, with its places in ten languages (migration 20261226200400).
-- The reading itself is proven in muffin-ingest, against the mirror of these rows.

\set ON_ERROR_STOP on

begin;

do $$
declare
  place text;
begin
  -- The reader tells the two notes apart by the role: a segment note of the role `revenue` would be read
  -- last, and a revenue note of any other role FIRST, its contract balances with it.
  if (select string_agg(pattern, ' ' order by priority desc) from market.segment_note_rule
       where regulator = 'esef' and rule = 'block' and role <> 'revenue')
     is distinct from '^DisclosureOfEntitysReportableSegmentsExplanatory$ ^DisclosureOfOperatingSegmentsExplanatory$' then
    raise exception 'the segment notes, and only they, are read first';
  end if;
  if not exists (select 1 from market.segment_note_rule where regulator = 'esef' and rule = 'block' and role = 'revenue'
                    and 'DisclosureOfRevenueExplanatory' ~ pattern) then
    raise exception 'the revenue note is read too';
  end if;

  foreach place in array array['Tyskland', 'Storbritannien', 'Nederländerna', 'Allemagne', 'Reino Unido', 'Regno Unito',
                               'Verenigde Staten', 'Côte d’Ivoire', 'Puola', 'poland', 'US', 'Paesi UE', 'Altri Paesi',
                               'Mellanöstern och Afrika', 'The Netherlands', 'Pohjois-Amerikka', 'LARMEA'] loop
    if not exists (select 1 from market.segment_note_rule
                    where regulator = 'esef' and rule = 'revenue_member' and role = 'geography' and place ~ pattern) then
      raise exception '% must be a place in a revenue note', place;
    end if;
  end loop;
  -- A name alone. `Jordan Brand` and `Turkey products` are no countries.
  foreach place in array array['Jordan Brand', 'Turkey products', 'Övriga', 'Stone Island', 'Usage fees', 'Other'] loop
    if exists (select 1 from market.segment_note_rule
                where regulator = 'esef' and rule = 'revenue_member' and place ~ pattern) then
      raise exception '% is no country', place;
    end if;
  end loop;
  -- And a segment note is read with the names it had: BBVA's Türkiye is a segment of BBVA.
  if exists (select 1 from market.segment_note_rule where regulator = 'esef' and rule = 'member' and 'Turquía' ~ pattern) then
    raise exception 'the wider list of places must stay out of the segment note';
  end if;

  if (select count(*) from market.segment_note_rule where regulator = 'esef' and rule = 'revenue_member') < 5 then
    raise exception 'most of the country names are missing';
  end if;
  begin
    insert into market.segment_note_rule (regulator, rule, pattern, role, priority) values ('esef', 'revenue_member', 'x', 'total', 1);
    raise exception 'a place cannot be a total';
  exception when check_violation then null;
  end;
end $$;

rollback;
