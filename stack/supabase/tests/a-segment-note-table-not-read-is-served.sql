-- The stock page shows, as printed, every table of the newest report's segment note (the user,
-- 2026-12-07; read tables too since 2026-12-12, so a read table's other rows are on a page),
-- never an older report's.
begin;

insert into market.data_source (code, name) values ('test-note', 'test') on conflict do nothing;
insert into market.security (security_id, name, security_type_code)
values ('00000000-0000-0000-0000-00000000ab01', 'Note Co', 'equity');
insert into market.security_filing (security_id, accession_number, filing_date, report_type, source_code)
values
  ('00000000-0000-0000-0000-00000000ab01', 'OLD-1', '2025-06-20', 'annual', 'test-note'),
  ('00000000-0000-0000-0000-00000000ab01', 'NEW-1', '2026-06-20', 'annual', 'test-note'),
  ('00000000-0000-0000-0000-00000000ab01', 'NONOTE', '2026-09-01', 'annual', 'test-note');
insert into market.segment_note_table
  (source_code, accession_number, position, heading, rows, kind, outcome, scale, parser_version, as_of)
values
  ('test-note', 'OLD-1', 0, 'old', '[["", "A"]]', 'business', 'no_anchor', 1e6, 1, now()),
  ('test-note', 'NEW-1', 0, 'split', '[["", "A", "B"], ["売上高", "6", "4"]]', 'business', 'read', 1e6, 1, now()),
  ('test-note', 'NEW-1', 1, 'のれん', '[["", "A"], ["残高", "3"]]', 'skip', 'skipped_kind', 1e6, 1, now()),
  ('test-note', 'NEW-1', 2, '主要な製品', '[["A", "部品"]]', 'business', 'no_unit', null, 1, now());

do $$
declare got text;
begin
  select string_agg(accession_number || ':' || position || ':' || outcome, ',' order by position) into got
    from market.security_segment_note_table
   where security_id = '00000000-0000-0000-0000-00000000ab01';
  if got is distinct from 'NEW-1:0:read,NEW-1:1:skipped_kind,NEW-1:2:no_unit' then
    raise exception 'the page must show every table of the newest report''s note, got %', got;
  end if;
  if (select rows->1->>1 from market.security_segment_note_table
       where security_id = '00000000-0000-0000-0000-00000000ab01' and position = 1) is distinct from '3' then
    raise exception 'a table''s cells must be served as stored';
  end if;
  begin
    insert into market.segment_note_table (source_code, accession_number, position, rows, outcome, parser_version, as_of)
    values ('test-note', 'NEW-1', 9, '{}', 'read', 1, now());
    raise exception 'rows that are not an array must be refused';
  exception when check_violation then null;
  end;
  begin
    insert into market.segment_note_table (source_code, accession_number, position, rows, outcome, parser_version, as_of)
    values ('test-note', 'NEW-1', 9, '[]', 'guessed', 1, now());
    raise exception 'an outcome outside the reader''s vocabulary must be refused';
  exception when check_violation then null;
  end;
end $$;

rollback;
