-- Hong Kong's segment note is read by rule (migrations 20261224040000 and 20261224170000).
--
-- The vocabulary itself is proven in muffin-ingest, against the mirror these rows copy
-- (`tests/unit/hkex_note_rules.py`, twelve captured reports). Here: the rows exist where the lane
-- reads them, coverage is Hong Kong's alone and not yet counted, and the labels each a past misread
-- keep their role. Python reads the patterns, so `\b` is translated to Postgres's `\y` to test them.

\set ON_ERROR_STOP on

begin;

create function pg_temp.role_of(a_rule text, a_text text) returns text language sql as $$
  select role from market.segment_note_rule
   where regulator = 'hkex' and rule = a_rule and a_text ~ replace(pattern, '\b', '\y')
   order by priority desc limit 1
$$;

do $$
declare
  probe record;
begin
  if not exists (select 1 from market.data_source where code = 'hkex') then
    raise exception 'hkex must be a data_source: every HKEX filing and segment row names it';
  end if;
  if not exists (select 1 from market.segment_parser where regulator = 'hkex') then
    raise exception 'hkex has no parser version: its queue would compare against NULL';
  end if;
  if not exists (select 1 from market.filing_form
                  where source_code = 'hkex' and form_code = 'AR' and is_annual and carries_segments) then
    raise exception 'the AR report must be an annual form that carries segments';
  end if;
  if (select string_agg(kind, ',' order by kind) from market.segment_axis where taxonomy = 'hkex')
     is distinct from 'business,geography,product' then
    raise exception 'hkex needs one axis of each kind, or security_segment_current drops its rows';
  end if;
  if (select string_agg(country_iso2, ',') from market.disclosure_coverage where source_code = 'hkex')
     is distinct from 'HK' then
    raise exception 'hkex covers Hong Kong and nothing else';
  end if;
  if (select enabled from market.disclosure_source where code = 'hkex') is distinct from false then
    raise exception 'hkex must stay disabled until its lane has read a tiny subset live';
  end if;
  -- Without a metric for the statement's own figures, no split has anything to add up to.
  if pg_temp.role_of('concept', 'Revenue') is distinct from 'revenue'
     or pg_temp.role_of('concept', 'TotalIncome') is distinct from 'total_income' then
    raise exception 'the income statement''s Revenue and TotalIncome must name their metrics';
  end if;

  for probe in
    select * from (values
      ('label', 'Sales to external customers', 'revenue'),
      ('label', 'Segment revenue', 'revenue'),
      ('label', 'Reportable segment profit (loss)', 'operating_income'),
      ('label', 'Inter-segment sales', 'skip'),
      ('label', 'Sales to other segments', 'skip'),
      -- Hong Kong and China Gas: a segment, without which its split never added up.
      ('label', 'Other segments', null),
      -- How property groups head a segment's result (Sun Hung Kai, Hang Lung).
      ('label', 'Results', 'operating_income'),
      ('label', 'Profit/(loss) from operations before changes in fair value of properties', 'operating_income'),
      ('label', 'Share of results', null),
      -- A mainland statement's two parts of its operating revenue are no split of it.
      ('label', 'Main businesses', 'skip'),
      ('label', 'Revenue from principal operations', 'revenue'),
      ('heading', 'Type of revenue', 'product'),
      -- WH Group's and Cathay's segment tables: `Company` is not their total.
      ('label', 'Total', 'total'),
      ('label', 'The Company', null),
      -- A table of continuing and discontinued operations has no split in it (Greentown Service).
      ('label', 'Continuing operations', 'skip'),
      ('label', 'Discontinued operations', 'skip'),
      -- One such line alone is the revenue (Chervon), so the reader sets the two aside, not the rule.
      ('label', 'Point in time', null),
      ('heading', 'Information about major customers', 'skip'),
      ('heading', 'Timing of revenue recognition', 'skip'),
      ('heading', 'Down a table''s rows: revenue by type', 'product'),
      ('heading', 'Across the columns, segments, of table 3', 'business'),
      ('heading', 'Turnover of the Group by operating activities for the year is as follows:', 'business'),
      ('heading', 'Geographical information', 'geography'),
      ('member', 'The PRC', 'geography'),
      ('member', 'Property development', null)
    ) as p (a_rule, a_text, expected)
  loop
    if pg_temp.role_of(probe.a_rule, probe.a_text) is distinct from probe.expected then
      raise exception 'the hkex % "%" reads as %, not %', probe.a_rule, probe.a_text,
        coalesce(pg_temp.role_of(probe.a_rule, probe.a_text), 'nothing'),
        coalesce(probe.expected, 'nothing');
    end if;
  end loop;

  if (select country_iso2 from market.segment_member where member_code = 'hkex:The PRC')
     is distinct from 'CN' then
    raise exception 'hkex:The PRC must be China';
  end if;
  if exists (select 1 from market.segment_member
              where member_code = 'hkex:Overseas' and country_iso2 is not null) then
    raise exception 'hkex:Overseas is a region, not a country';
  end if;
  -- The lane writes these four tables, and the worker holds no other write (2026-12-19).
  if exists (select 1 from unnest(array['security_filer', 'security_filing', 'security_segment',
                                        'segment_note_table']) t
              where not has_table_privilege('ingest_rw', 'market.' || t, 'insert')) then
    raise exception 'ingest_rw cannot write a table the hkex lane writes';
  end if;
end $$;

rollback;
