-- The one-shot of migration 20261227010100 re-queues the filings it lists, for every security holding
-- them, and nothing else.
--
-- Each fixture filing is kept in or out by exactly one clause, and two securities share every filing:
--   re-queued:  a listed 20-F
--   untouched:  a 20-F that is not listed; a listed accession under a form that carries no segments;
--               a listed 20-F already behind (not counted)

\set ON_ERROR_STOP on

begin;

insert into market.security_type (code, name) values ('equity','Equity') on conflict do nothing;
insert into market.security (security_id, name, security_type_code) values
  ('00000000-0000-0000-0000-0000000ee001', 'EE01', 'equity'),
  ('00000000-0000-0000-0000-0000000ee002', 'EE02', 'equity')
on conflict (security_id) do nothing;

insert into market.security_filing
  (security_id, accession_number, source_code, segments_parsed_at, segments_parser_version,
   report_type, report_date)
select sid::uuid, acc, 'sec-submissions', '2026-12-01'::timestamptz, version, form, '2025-12-31'::date
  from (values
    ('0001292814-26-002166', 21, '20-F'),
    ('ee-unlisted', 21, '20-F'),
    ('0000950170-24-022619', 21, (select min(form_code) from market.filing_form
                                 where source_code = 'sec' and not carries_segments)),
    ('0000950170-25-023706', 0, '20-F')
  ) v(acc, version, form),
  unnest(array['00000000-0000-0000-0000-0000000ee001',
               '00000000-0000-0000-0000-0000000ee002']) sid;

-- Not recorded, or a migration that does nothing would pass where the real one already ran.
delete from market.one_shot where key = 'segments-own-total-2026-12-27';

\i stack/supabase/migrations/20261227010100_the_segments_own_total_s_filings_are_read_again.sql

do $$
declare
  got text;
begin
  select string_agg(accession_number, ',' order by accession_number collate "C") into got
    from (select accession_number from market.security_filing
           where security_id in ('00000000-0000-0000-0000-0000000ee001',
                                 '00000000-0000-0000-0000-0000000ee002')
             and segments_parser_version = 0
           group by 1 having count(*) = 2) q;
  if got is distinct from '0000950170-25-023706,0001292814-26-002166' then
    raise exception 'the re-queue took the wrong filings: %', got;
  end if;
  if (select reason from market.one_shot where key = 'segments-own-total-2026-12-27')
     is distinct from 're-queued 2 filings whose lines add up to the segments'' own total' then
    raise exception 'the one-shot counted wrongly: %',
      (select reason from market.one_shot where key = 'segments-own-total-2026-12-27');
  end if;
end $$;

-- A second run takes nothing back.
update market.security_filing set segments_parser_version = 21
 where security_id = '00000000-0000-0000-0000-0000000ee001' and accession_number = '0001292814-26-002166';

\i stack/supabase/migrations/20261227010100_the_segments_own_total_s_filings_are_read_again.sql

do $$
begin
  if (select segments_parser_version from market.security_filing
       where security_id = '00000000-0000-0000-0000-0000000ee001'
         and accession_number = '0001292814-26-002166') <> 21 then
    raise exception 'the one-shot ran twice';
  end if;
end $$;

rollback;
