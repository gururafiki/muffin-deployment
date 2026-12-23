-- The one-shot of migration 20261222230100 re-queues the gate's changed SEC filings and every SEC
-- filing read since the gate began, and nothing else.
--
-- WHY THIS EXISTS AS A TEST: a one-shot over an empty database matches nothing. Each fixture row is
-- kept in or out by exactly one clause:
--   re-queued:
--     listed      an SEC 20-F the gate measured changed, read long before the base
--     recent      an SEC 10-K read after the base, named nowhere
--   untouched:
--     old         an SEC 10-K read before the base, not listed
--     dart-recent a DART report read after the base (DART is read again by its parser version)
--     queued      an SEC 10-K already behind the parser (not counted)

\set ON_ERROR_STOP on

begin;

insert into market.security_type (code, name) values ('equity','Equity') on conflict do nothing;
insert into market.security (security_id, name, security_type_code) values
  ('00000000-0000-0000-0000-0000000d0c01', 'PC01', 'equity')
on conflict (security_id) do nothing;

insert into market.security_filing
  (security_id, accession_number, source_code, segments_parsed_at, segments_parser_version,
   report_type, report_date)
select '00000000-0000-0000-0000-0000000d0c01', acc, src, at::timestamptz, v, rt, '2025-12-31'::date
  from (values
    ('0000891478-20-000017', 'sec-submissions', '2026-12-08 10:00+00', 21, '20-F'),
    ('pc-recent', 'sec-submissions', '2026-12-23 01:40+00', 21, '10-K'),
    ('pc-old', 'sec-submissions', '2026-12-22 10:00+00', 21, '10-K'),
    ('pc-dart-recent', 'dart', '2026-12-23 01:40+00', 22, '사업보고서'),
    ('pc-queued', 'sec-submissions', '2026-12-23 01:40+00', 0, '10-K')
  ) v(acc, src, at, v, rt);

-- The state before the migration: the one-shot not recorded, or a migration that changes nothing
-- would pass against a database where the real one already ran.
delete from market.one_shot where key = 'pinned-column-2026-12-23';

\i stack/supabase/migrations/20261222230100_a_segment_cell_missing_a_pinned_qualifier_is_offered_its_column.sql

do $$
declare
  got text;
  want text := concat_ws(' | ', '0000891478-20-000017 v0', 'pc-dart-recent v22', 'pc-old v21',
                         'pc-queued v0', 'pc-recent v0');
begin
  select string_agg(format('%s v%s', accession_number, segments_parser_version), ' | '
                    order by accession_number)
    into got
    from market.security_filing
   where security_id = '00000000-0000-0000-0000-0000000d0c01';
  if got is distinct from want then
    raise exception 'the re-queue took the wrong filings: got %, want %', got, want;
  end if;
  if (select reason from market.one_shot where key = 'pinned-column-2026-12-23')
     not like 're-queued 2 %' then
    raise exception 'the one-shot did not record itself, or counted the wrong filings';
  end if;
end $$;

rollback;
