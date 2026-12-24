-- The Taiwan re-queue of 2026-12-24 (migration 20261224170100) puts the 16 reports the new reader
-- reads differently behind the parser, and touches nothing else.
--
-- WHY THIS EXISTS AS A TEST: a one-shot over an empty database re-queues nothing, so applying the
-- migration set proves nothing about it. The fixture holds one row of each kind the rule must tell
-- apart:
--   * a named report, read: re-queued (version 0), its read time kept;
--   * the same company's report of another year, read: untouched, so naming is load-bearing;
--   * a named report never read: untouched (it is due already);
--   * a filing of another source under a named accession, read: untouched.

\set ON_ERROR_STOP on

begin;

insert into market.security_type (code, name) values ('equity','Equity') on conflict do nothing;
insert into market.data_source (code, name, priority) values ('t-other-lane','Another lane',10)
  on conflict (code) do nothing;

insert into market.security (security_id, name, security_type_code) values
  ('00000000-0000-0000-0000-00000000d6b1', 'D6B1 Wiwynn', 'equity'),
  ('00000000-0000-0000-0000-00000000d6b2', 'D6B2 Another', 'equity')
on conflict (security_id) do nothing;

insert into market.security_filing
  (security_id, accession_number, source_code, report_type, segments_parsed_at,
   segments_parser_version)
values
  ('00000000-0000-0000-0000-00000000d6b1', '202004_6669_AI1.pdf', 'mops', 'AI1',
   timestamptz '2026-12-21', 3),
  ('00000000-0000-0000-0000-00000000d6b1', '202504_6669_AI1.pdf', 'mops', 'AI1',
   timestamptz '2026-12-21', 3),
  ('00000000-0000-0000-0000-00000000d6b1', '202204_6669_AI1.pdf', 'mops', 'AI1', null, null),
  ('00000000-0000-0000-0000-00000000d6b2', '202304_6669_AI1.pdf', 't-other-lane', 'AI1',
   timestamptz '2026-12-21', 3);

delete from market.one_shot where key = 'mops-requeue-units-2026-12-24';

\i stack/supabase/migrations/20261224170100_taiwan_s_regulator_is_enabled.sql

do $$
declare
  got text;
  want text := concat_ws(' | ',
    'd6b1 202004_6669_AI1.pdf read v0',
    'd6b1 202204_6669_AI1.pdf unread v-',
    'd6b1 202504_6669_AI1.pdf read v3',
    'd6b2 202304_6669_AI1.pdf read v3');
begin
  select string_agg(
           concat_ws(' ', right(security_id::text, 4), accession_number,
                     case when segments_parsed_at is null then 'unread' else 'read' end,
                     'v' || coalesce(segments_parser_version::text, '-')),
           ' | ' order by security_id, accession_number)
    into got
    from market.security_filing
   where security_id::text like '00000000-0000-0000-0000-00000000d6b_';

  if got is distinct from want then
    raise exception E'the Taiwan re-queue touched the wrong rows\n got: %\nwant: %', got, want;
  end if;
  if not exists (select 1 from market.one_shot where key = 'mops-requeue-units-2026-12-24'
                   and reason like 're-queued 1 %') then
    raise exception 'the re-queue must record how many it re-queued';
  end if;
  raise notice 'ok  only the named reports are behind the parser';
end $$;

-- ONE-SHOT: read again by the new reader, a report is not re-queued by the next deploy.
update market.security_filing set segments_parser_version = 3
 where accession_number = '202004_6669_AI1.pdf' and source_code = 'mops';

\i stack/supabase/migrations/20261224170100_taiwan_s_regulator_is_enabled.sql

do $$
begin
  if (select segments_parser_version from market.security_filing
       where accession_number = '202004_6669_AI1.pdf' and source_code = 'mops') is distinct from 3 then
    raise exception 'the Taiwan re-queue ran twice; its key in market.one_shot is what stops that';
  end if;
  raise notice 'ok  the re-queue is one-shot';
end $$;

rollback;
