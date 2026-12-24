-- The one-shot of migration 20261224200000 re-queues the filings whose stored revenue split comes
-- near its total without reaching it, and the note filings it names, and nothing else.
--
-- WHY THIS EXISTS AS A TEST: a one-shot over an empty database matches nothing. Each fixture filing
-- is kept in or out by exactly one clause. Two securities share every filing (GOOG and GOOGL), and
-- only one of them holds the near split: both rows are re-queued, or the filing is read for one.
--   re-queued:
--     near        a revenue split 0.3% off its total
--     bank        a total income split 0.3% off
--     cell        one parent's lines 0.3% off; the flat split adds up
--     dart-near   a Korean report's
--     S100CNGE    a Japanese report, named
--   untouched:
--     exact       a split that adds up, to the unit
--     part        a split of 97% of the revenue: the filer's choice
--     profit      only its operating income is near
--     unplaced    a split that adds up, beside a small line in no split
--     edinet-near a Japanese report near its total, rounded as printed, not named
--     queued      near, and already behind the parser (not counted)

\set ON_ERROR_STOP on

begin;

insert into market.security_type (code, name) values ('equity','Equity') on conflict do nothing;
insert into market.security (security_id, name, security_type_code) values
  ('00000000-0000-0000-0000-0000000ec001', 'EC01', 'equity'),
  ('00000000-0000-0000-0000-0000000ec002', 'EC02', 'equity')
on conflict (security_id) do nothing;

insert into market.security_filing
  (security_id, accession_number, source_code, segments_parsed_at, segments_parser_version,
   report_type, report_date)
select sid::uuid, acc, 'sec-submissions', now(), case when acc = 'ec-queued' then 0 else 22 end,
       '10-K', '2025-12-31'::date
  from unnest(array['ec-near', 'ec-bank', 'ec-cell', 'ec-dart-near', 'S100CNGE', 'ec-exact',
                    'ec-part', 'ec-profit', 'ec-unplaced', 'ec-edinet-near', 'ec-queued']) acc,
       unnest(array['00000000-0000-0000-0000-0000000ec001',
                    '00000000-0000-0000-0000-0000000ec002']) sid;

-- Two lines each, of a total of 1,000 m; one year per filing keeps the key distinct.
insert into market.security_segment
  (security_id, axis, member_code, metric_code, period_type, period_ending, value, partition_id,
   accession_number, source_code, parent_axis, parent_member, reconciled_to)
select '00000000-0000-0000-0000-0000000ec001', 'x:axis', 'x:' || line, metric, 'annual',
       make_date(2000 + y, 12, 31), case line when 'a' then 600e6 else rest end, part, acc, src,
       case when parent is not null then 'x:parents' end, parent,
       case when part = 1 then 1000e6 end
  from (values
    (1, 'ec-near', 'sec-segments', 'revenue', null, 403e6, 1),
    (2, 'ec-bank', 'sec-segments', 'total_income', null, 397e6, 1),
    (3, 'ec-cell', 'sec-segments', 'revenue', null, 400e6, 1),
    (3, 'ec-cell', 'sec-segments', 'revenue', 'x:p', 403e6, 1),
    (4, 'ec-dart-near', 'dart', 'revenue', null, 403e6, 1),
    (5, 'ec-exact', 'sec-segments', 'revenue', null, 400000001, 1),
    (6, 'ec-part', 'sec-segments', 'revenue', null, 370e6, 1),
    (7, 'ec-profit', 'sec-segments', 'operating_income', null, 403e6, 1),
    (8, 'ec-unplaced', 'sec-segments', 'revenue', null, 400e6, 1),
    (9, 'ec-edinet-near', 'edinet', 'revenue', null, 403e6, 1),
    (10, 'ec-queued', 'sec-segments', 'revenue', null, 403e6, 1)
  ) v(y, acc, src, metric, parent, rest, part), unnest(array['a', 'b']) line;
insert into market.security_segment
  (security_id, axis, member_code, metric_code, period_type, period_ending, value, partition_id,
   accession_number, source_code)
values ('00000000-0000-0000-0000-0000000ec001', 'x:axis', 'x:c', 'revenue', 'annual',
        '2008-12-31', 3e6, 0, 'ec-unplaced', 'sec-segments');

-- Not recorded, or a migration that does nothing would pass where the real one already ran.
delete from market.one_shot where key = 'segment-exact-splits-2026-12-24';

\i stack/supabase/migrations/20261224200000_a_split_near_its_total_is_read_again.sql

do $$
declare
  got text;
  want text := 'S100CNGE,ec-bank,ec-cell,ec-dart-near,ec-near,ec-queued';
begin
  select string_agg(accession_number, ',' order by accession_number collate "C") into got
    from (select accession_number from market.security_filing
           where security_id in ('00000000-0000-0000-0000-0000000ec001',
                                 '00000000-0000-0000-0000-0000000ec002')
             and segments_parser_version = 0
           group by 1 having count(*) = 2) q;
  if got is distinct from want then
    raise exception 'the re-queue took the wrong filings: got %, want %', got, want;
  end if;
  if exists (select 1 from market.security_filing
              where accession_number in ('ec-exact', 'ec-part', 'ec-profit', 'ec-unplaced',
                                         'ec-edinet-near')
                and segments_parser_version <> 22) then
    raise exception 'a filing nothing is wrong with was re-queued';
  end if;
  if (select reason from market.one_shot where key = 'segment-exact-splits-2026-12-24')
     is distinct from 're-queued 10 filings whose split came near its total' then
    raise exception 'the one-shot counted wrongly: %',
      (select reason from market.one_shot where key = 'segment-exact-splits-2026-12-24');
  end if;
end $$;

-- A second run leaves alone what was read since.
update market.security_filing set segments_parser_version = 22 where accession_number = 'ec-near';
\i stack/supabase/migrations/20261224200000_a_split_near_its_total_is_read_again.sql
do $$
begin
  if exists (select 1 from market.security_filing
              where accession_number = 'ec-near' and segments_parser_version <> 22) then
    raise exception 'the one-shot ran twice';
  end if;
end $$;

rollback;
