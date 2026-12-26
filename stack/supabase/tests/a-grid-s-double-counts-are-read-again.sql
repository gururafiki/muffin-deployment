-- The one-shot of migration 20261226230100 re-queues the filings it lists and those read since the
-- comparison that lists them began, for the SEC and Korea alone.
--
-- Each fixture filing is kept in or out by exactly one clause, and two securities share every filing
-- (GOOG and GOOGL): both rows are re-queued, or the filing is read for one.
--   re-queued:  a listed 10-K, a listed Korean report, a 10-K read after noon on 2026-12-26
--   untouched:  a 10-K read before it; a Chinese report read after it; a listed accession under a
--               form that carries no segments; and a listed 10-K already behind (not counted)

\set ON_ERROR_STOP on

begin;

insert into market.security_type (code, name) values ('equity','Equity') on conflict do nothing;
insert into market.security (security_id, name, security_type_code) values
  ('00000000-0000-0000-0000-0000000ed001', 'ED01', 'equity'),
  ('00000000-0000-0000-0000-0000000ed002', 'ED02', 'equity')
on conflict (security_id) do nothing;

insert into market.security_filing
  (security_id, accession_number, source_code, segments_parsed_at, segments_parser_version,
   report_type, report_date)
select sid::uuid, acc, 'sec-submissions', read_at::timestamptz, version, form, '2025-12-31'::date
  from (values
    ('0000004281-20-000038', '2026-12-01', 21, '10-K'),
    ('20260813001221', '2026-12-01', 23, (select min(form_code) from market.filing_form
                                       where source_code = 'dart' and carries_segments)),
    ('ed-since', '2026-12-26 13:00+00', 21, '10-K'),
    ('ed-before', '2026-12-26 11:00+00', 21, '10-K'),
    ('ed-china', '2026-12-26 13:00+00', 27, (select min(form_code) from market.filing_form
                                              where source_code = 'cninfo' and carries_segments)),
    ('0000004904-20-000007', '2026-12-01', 21, (select min(form_code) from market.filing_form
                                       where source_code = 'sec' and not carries_segments)),
    ('0000004904-20-000062', '2026-12-01', 0, '10-K')
  ) v(acc, read_at, version, form),
  unnest(array['00000000-0000-0000-0000-0000000ed001',
               '00000000-0000-0000-0000-0000000ed002']) sid;

-- Not recorded, or a migration that does nothing would pass where the real one already ran.
delete from market.one_shot where key = 'segment-grid-sums-2026-12-26';

\i stack/supabase/migrations/20261226230100_a_grid_s_double_counts_are_read_again.sql

do $$
declare
  got text;
  want text := '0000004281-20-000038,0000004904-20-000062,20260813001221,ed-since';
begin
  select string_agg(accession_number, ',' order by accession_number collate "C") into got
    from (select accession_number from market.security_filing
           where security_id in ('00000000-0000-0000-0000-0000000ed001',
                                 '00000000-0000-0000-0000-0000000ed002')
             and segments_parser_version = 0
           group by 1 having count(*) = 2) q;
  if got is distinct from want then
    raise exception 'the re-queue took the wrong filings: got %, want %', got, want;
  end if;
  if (select reason from market.one_shot where key = 'segment-grid-sums-2026-12-26')
     is distinct from 're-queued 6 filings whose sums over a grid changed' then
    raise exception 'the one-shot counted wrongly: %',
      (select reason from market.one_shot where key = 'segment-grid-sums-2026-12-26');
  end if;
end $$;

-- A second run leaves alone what was read since.
update market.security_filing set segments_parser_version = 22 where accession_number = 'ed-since';
\i stack/supabase/migrations/20261226230100_a_grid_s_double_counts_are_read_again.sql
do $$
begin
  if exists (select 1 from market.security_filing
              where accession_number = 'ed-since' and segments_parser_version <> 22) then
    raise exception 'the one-shot ran twice';
  end if;
end $$;

rollback;
