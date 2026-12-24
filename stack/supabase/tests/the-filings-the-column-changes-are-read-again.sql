-- The re-queue of migration 20261224130000 puts behind the parser the SEC and DART filings the gate
-- named, and those the old parser read while the gate ran, and touches nothing else.
--
-- WHY THIS EXISTS AS A TEST: a one-shot over an empty database re-queues nothing, so applying the
-- migration set proves nothing about it. The fixture holds one row of each kind the rule must tell
-- apart, named by the filings themselves: Aon's FY2025 10-K and LG Uplus's FY2025 report are in the
-- lists, Apple's 10-Q is not.

\set ON_ERROR_STOP on

begin;

insert into market.security_type (code, name) values ('equity','Equity') on conflict do nothing;
insert into market.data_source (code, name, priority) values
  ('sec-submissions','SEC',250), ('dart','DART',100), ('cninfo','CNINFO',100)
  on conflict (code) do nothing;
insert into market.security (security_id, name, security_type_code) values
  ('00000000-0000-0000-0000-0000000c01a1', 'C01A1 Filer', 'equity')
on conflict (security_id) do nothing;

delete from market.security_filing
 where accession_number in ('0001628280-26-008116', '20260318000532', '0000320193-26-000020',
                            '0001564590-21-008442');

insert into market.security_filing
  (security_id, accession_number, source_code, report_type, segments_parsed_at,
   segments_parser_version)
values
  -- Named: read again.
  ('00000000-0000-0000-0000-0000000c01a1', '0001628280-26-008116', 'sec-submissions', '10-K',
   timestamptz '2026-12-10', 21),
  ('00000000-0000-0000-0000-0000000c01a1', '20260318000532', 'dart', '사업보고서',
   timestamptz '2026-12-23', 23),
  -- Not named, read before the gate: untouched.
  ('00000000-0000-0000-0000-0000000c01a1', '0000320193-26-000020', 'sec-submissions', '10-Q',
   timestamptz '2026-12-10', 21),
  ('00000000-0000-0000-0000-0000000c01a1', 'T-dart-before', 'dart', '사업보고서',
   timestamptz '2026-12-24 08:00+00', 23),
  -- Not named, read by the old parser after the gate had read raw: read again.
  ('00000000-0000-0000-0000-0000000c01a1', 'T-sec-during', 'sec-submissions', '10-Q',
   timestamptz '2026-12-24 08:00+00', 21),
  ('00000000-0000-0000-0000-0000000c01a1', 'T-dart-during', 'dart', '사업보고서',
   timestamptz '2026-12-24 11:30+00', 23),
  -- Another regulator's, read meanwhile: untouched.
  ('00000000-0000-0000-0000-0000000c01a1', 'T-cninfo-during', 'cninfo', '年度报告',
   timestamptz '2026-12-24 11:30+00', 27),
  -- Named (Dominion's FY2020 10-K) and never read here: due already, and left as it is.
  ('00000000-0000-0000-0000-0000000c01a1', '0001564590-21-008442', 'sec-submissions', '10-K', null, null);

delete from market.one_shot where key = 'segment-columns-2026-12-24';

\i stack/supabase/migrations/20261224130000_a_segment_split_reads_the_column_that_adds_up.sql

do $$
declare
  got text;
  want text := '0000320193-26-000020 v21 | 0001564590-21-008442 v- | 0001628280-26-008116 v0 | '
    '20260318000532 v0 | T-cninfo-during v27 | T-dart-before v23 | T-dart-during v0 | '
    'T-sec-during v0';
begin
  select string_agg(accession_number || ' v' || coalesce(segments_parser_version::text, '-'),
                    ' | ' order by accession_number collate "C")
    into got from market.security_filing
   where security_id = '00000000-0000-0000-0000-0000000c01a1';
  if got is distinct from want then
    raise exception E'the segment column re-queue touched the wrong rows\n got: %\nwant: %', got, want;
  end if;
  raise notice 'ok  only the filings whose reading changes are behind the parser';
end $$;

-- ONE-SHOT: once the lane has read a filing again, a second run must not re-queue it.
update market.security_filing set segments_parser_version = 21
 where accession_number = '0001628280-26-008116';

\i stack/supabase/migrations/20261224130000_a_segment_split_reads_the_column_that_adds_up.sql

do $$
begin
  if (select segments_parser_version from market.security_filing
       where accession_number = '0001628280-26-008116') is distinct from 21 then
    raise exception 'the segment column re-queue ran twice; market.one_shot is what stops that';
  end if;
  -- A FALLBACK, NEVER AN ORDINARY CONCEPT: read as one, sales of goods took Toyota''s split.
  if exists (select 1 from market.segment_total_concept
              where regulator = 'sec' and concept = 'RevenueFromSaleOfGoods' and not fallback)
     or (select count(*) from market.segment_total_concept
          where regulator = 'sec' and metric_code = 'revenue' and fallback) < 22 then
    raise exception 'the segment totals SEC''s filers state are missing, or are not fallbacks';
  end if;
  -- A side line of every other company: scoped to the industry whose revenue it is.
  if exists (select 1 from market.segment_total_concept
              where regulator = 'sec' and sic_from is null
                and concept in ('OperatingLeaseLeaseIncome', 'LeaseIncome',
                                'RevenueFromRenderingOfServices')) then
    raise exception 'a lease or service income concept is read outside its industry';
  end if;
  raise notice 'ok  the re-queue is one-shot and its concepts are scoped fallbacks';
end $$;

rollback;
