-- THE RE-READ NAMES ITS REPORTS AND TOUCHES NOTHING ELSE: a report that is not named, one never read (it is due
-- already) and another regulator's filing under the same name keep what they hold.
\set ON_ERROR_STOP on

begin;

insert into market.security (security_id, name, security_type_code) values
  ('00000000-0000-0000-0000-0000000090a1', 'Micro-Star', 'equity'),
  ('00000000-0000-0000-0000-0000000090a2', 'Another', 'equity'),
  ('00000000-0000-0000-0000-0000000090a3', 'Parade', 'equity');
insert into market.data_source (code, name, priority) values ('t-other', 'Another lane', 1) on conflict (code) do nothing;
insert into market.security_filing
  (security_id, accession_number, source_code, report_type, segments_parsed_at, segments_parser_version) values
  ('00000000-0000-0000-0000-0000000090a1', '201304_2377_AI1.pdf', 'mops', 'AI1', timestamptz '2026-12-21', 3),
  ('00000000-0000-0000-0000-0000000090a1', '201604_2377_AI1.pdf', 'mops', 'AI1', timestamptz '2026-12-21', 3),
  ('00000000-0000-0000-0000-0000000090a1', '201404_2377_AI1.pdf', 'mops', 'AI1', null, null),
  ('00000000-0000-0000-0000-0000000090a2', '201404_4966_AI1.pdf', 't-other', 'AI1', timestamptz '2026-12-21', 3),
  ('00000000-0000-0000-0000-0000000090a3', '201404_4966_AI1.pdf', 'mops', 'AI1', timestamptz '2026-12-21', 3);

\i stack/supabase/migrations/20261229201000_ninety_taiwanese_reports_are_read_again_for_their_unit.sql

do $$
declare got text;
begin
  select string_agg(right(security_id::text, 2) || ' ' || left(accession_number, 11) || ' ' ||
                    coalesce(segments_parser_version::text, '-'), ', ' order by security_id, accession_number)
    into got from market.security_filing where security_id::text like '00000000-0000-0000-0000-0000000090a_';
  if got is distinct from 'a1 201304_2377 0, a1 201404_2377 -, a1 201604_2377 3, a2 201404_4966 3, a3 201404_4966 0' then
    raise exception 'the re-read touched the wrong reports: %', got;
  end if;
end $$;

rollback;
