-- The concentration axes yield (priority -1, the geographic type pinned), and the one-shot of
-- migration 20261221040000 re-queues the gate's changed filings and every SEC filing read since
-- the gate's base, and nothing else.
--
-- WHY THIS EXISTS AS A TEST: a one-shot over an empty database matches nothing. Each fixture row is
-- kept in or out by exactly one clause:
--   re-queued:
--     listed      an SEC 10-K the gate measured changed, read long before the base
--     recent      an SEC 10-K read after the base (pass 10), named nowhere
--   untouched:
--     old         an SEC 10-K read before the base, not listed
--     dart-recent a DART report read after the base (the regulator is the form's)
--     queued      an SEC 10-K already behind the parser (not counted)

\set ON_ERROR_STOP on

begin;

insert into market.security_type (code, name) values ('equity','Equity') on conflict do nothing;
insert into market.security (security_id, name, security_type_code) values
  ('00000000-0000-0000-0000-0000000c0c01', 'CC01', 'equity')
on conflict (security_id) do nothing;

insert into market.security_filing
  (security_id, accession_number, source_code, segments_parsed_at, segments_parser_version,
   report_type, report_date)
select '00000000-0000-0000-0000-0000000c0c01', acc, src, at::timestamptz, v, rt, '2025-12-31'::date
  from (values
    ('0000003570-19-000030', 'sec-submissions', '2026-12-08 10:00+00', 21, '10-K'),
    ('cc-recent', 'sec-submissions', '2026-12-20 19:00+00', 21, '10-K'),
    ('cc-old', 'sec-submissions', '2026-12-19 10:00+00', 21, '10-K'),
    ('cc-dart-recent', 'dart', '2026-12-20 19:00+00', 21, '사업보고서'),
    ('cc-queued', 'sec-submissions', '2026-12-20 19:00+00', 0, '10-K')
  ) v(acc, src, at, v, rt);

-- The state before the migration: neither axis row, and the one-shot not recorded, or a migration
-- that inserts nothing would pass against a database where the real one already ran.
delete from market.segment_axis
 where axis in ('us-gaap:ConcentrationRiskByBenchmarkAxis', 'us-gaap:ConcentrationRiskByTypeAxis');
delete from market.one_shot where key = 'sec-concentration-yields-2026-12-21';

\i stack/supabase/migrations/20261221040000_a_concentration_note_s_figures_yield_to_the_plain_ones.sql

do $$
declare
  got text;
  want text := concat_ws(' | ', '0000003570-19-000030 v0', 'cc-dart-recent v21', 'cc-old v21',
                         'cc-queued v0', 'cc-recent v0');
begin
  if (select count(*) from market.segment_axis
       where axis = 'us-gaap:ConcentrationRiskByBenchmarkAxis' and kind = 'qualifier'
         and priority < 0 and required_member is null) <> 1 then
    raise exception 'the benchmark axis must be an open qualifier that yields (priority below 0)';
  end if;
  if (select count(*) from market.segment_axis
       where axis = 'us-gaap:ConcentrationRiskByTypeAxis' and kind = 'qualifier' and priority < 0
         and required_member = 'us-gaap:GeographicConcentrationRiskMember') <> 1 then
    raise exception 'the type axis must yield and admit only geographic concentration';
  end if;
  select string_agg(format('%s v%s', accession_number, segments_parser_version), ' | '
                    order by accession_number)
    into got
    from market.security_filing
   where security_id = '00000000-0000-0000-0000-0000000c0c01';
  if got is distinct from want then
    raise exception 'the re-queue took the wrong filings: got %, want %', got, want;
  end if;
  if (select reason from market.one_shot where key = 'sec-concentration-yields-2026-12-21')
     not like 're-queued %' then
    raise exception 'the one-shot did not record itself';
  end if;
end $$;

rollback;
