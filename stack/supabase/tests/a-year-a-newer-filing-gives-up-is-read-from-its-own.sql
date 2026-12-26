-- The one-shot of migration 20261226230300 re-queues the filings it names, for every share class, and
-- once. A filing it does not name is untouched, and so is a named one already due (not counted).

\set ON_ERROR_STOP on

begin;

insert into market.security_type (code, name) values ('equity','Equity') on conflict do nothing;
insert into market.security (security_id, name, security_type_code) values
  ('00000000-0000-0000-0000-0000000ef001', 'EF01', 'equity'),
  ('00000000-0000-0000-0000-0000000ef002', 'EF02', 'equity')
on conflict (security_id) do nothing;
insert into market.security_filing
  (security_id, accession_number, source_code, segments_parsed_at, segments_parser_version,
   report_type, report_date)
select sid::uuid, acc, 'sec-submissions', now(), version, '10-K', '2025-12-31'::date
  from (values ('0000026172-18-000019', 21), ('20260318001665', 23), ('0000040545-21-000011', 0), ('ef-unnamed', 21))
         v(acc, version),
       unnest(array['00000000-0000-0000-0000-0000000ef001',
                    '00000000-0000-0000-0000-0000000ef002']) sid;
delete from market.one_shot where key = 'segment-own-years-2026-12-26';
\i stack/supabase/migrations/20261226230300_a_year_a_newer_filing_gives_up_is_read_from_its_own.sql
do $$
begin
  if (select count(*) from market.security_filing
       where accession_number in ('0000026172-18-000019', '20260318001665') and segments_parser_version = 0
         and security_id in ('00000000-0000-0000-0000-0000000ef001',
                             '00000000-0000-0000-0000-0000000ef002')) <> 4 then
    raise exception 'a named filing was not re-queued for both share classes';
  end if;
  if exists (select 1 from market.security_filing
              where accession_number = 'ef-unnamed' and segments_parser_version <> 21) then
    raise exception 'a filing that is not named was re-queued';
  end if;
  if (select reason from market.one_shot where key = 'segment-own-years-2026-12-26')
     is distinct from 're-queued 4 filings for the year a newer one gave up' then
    raise exception 'the one-shot counted wrongly';
  end if;
end $$;
update market.security_filing set segments_parser_version = 21 where accession_number = '0000026172-18-000019';
\i stack/supabase/migrations/20261226230300_a_year_a_newer_filing_gives_up_is_read_from_its_own.sql
do $$
begin
  if exists (select 1 from market.security_filing
              where accession_number = '0000026172-18-000019' and segments_parser_version <> 21) then
    raise exception 'the one-shot ran twice';
  end if;
end $$;

rollback;
