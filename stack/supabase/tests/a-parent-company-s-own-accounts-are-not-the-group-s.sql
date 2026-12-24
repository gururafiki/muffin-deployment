-- Prada's parent-only accounts leave Hong Kong's queue (migration 20261224190000), with what was read
-- from them, and nothing else does.
--
-- WHY THIS EXISTS AS A TEST: a delete over an empty database removes nothing, so applying the
-- migration proves nothing about it. The fixture holds the rows it must tell apart:
--   * a named filing with a segment row and a printed table: all three gone;
--   * the group's own report of the same year, with both: untouched;
--   * another source's filing under a named accession, with both: untouched, so the source counts.

\set ON_ERROR_STOP on

begin;

insert into market.security_type (code, name) values ('equity','Equity') on conflict do nothing;
insert into market.data_source (code, name, priority) values ('t-other-lane','Another lane',10)
  on conflict (code) do nothing;
insert into market.security (security_id, name, security_type_code) values
  ('00000000-0000-0000-0000-00000000d7a1', 'D7A1 Prada', 'equity') on conflict do nothing;

insert into market.security_filing (security_id, accession_number, source_code, report_type)
select '00000000-0000-0000-0000-00000000d7a1', a, s, 'AR'
  from (values ('2025040201364', 'hkex'), ('2025040201299', 'hkex'),
               ('2024032700690', 't-other-lane')) v(a, s);
insert into market.security_segment
  (security_id, axis, member_code, metric_code, period_ending, period_type, source_code,
   accession_number, value)
select '00000000-0000-0000-0000-00000000d7a1', 'hkex:geography', 'hkex:' || a, 'revenue',
       date '2024-12-31', 'annual', s, a, 1
  from (values ('2025040201364', 'hkex'), ('2025040201299', 'hkex'),
               ('2024032700690', 't-other-lane')) v(a, s);
insert into market.segment_note_table
  (source_code, accession_number, position, rows, outcome, parser_version, as_of)
select s, a, 1, '[]'::jsonb, 'read', 3, now()
  from (values ('2025040201364', 'hkex'), ('2025040201299', 'hkex'),
               ('2024032700690', 't-other-lane')) v(a, s);

\i stack/supabase/migrations/20261224190000_hong_kong_s_statements_are_read_again.sql

do $$
declare
  want text := '2024032700690 t-other-lane | 2025040201299 hkex';
  got text;
begin
  select string_agg(accession_number || ' ' || source_code, ' | ' order by accession_number)
    into got from market.security_filing
   where security_id = '00000000-0000-0000-0000-00000000d7a1';
  if got is distinct from want then raise exception 'filings: got %, want %', got, want; end if;
  select string_agg(accession_number || ' ' || source_code, ' | ' order by accession_number)
    into got from market.security_segment
   where security_id = '00000000-0000-0000-0000-00000000d7a1';
  if got is distinct from want then raise exception 'segments: got %, want %', got, want; end if;
  select string_agg(accession_number || ' ' || source_code, ' | ' order by accession_number)
    into got from market.segment_note_table
   where accession_number in ('2025040201364', '2025040201299', '2024032700690');
  if got is distinct from want then raise exception 'printed tables: got %, want %', got, want; end if;
  if (select version from market.segment_parser where regulator = 'hkex') < 4 then
    raise exception 'Hong Kong''s reports are not behind the new reader';
  end if;
  raise notice 'ok  only the parent company''s own accounts leave the queue';
end $$;

rollback;
