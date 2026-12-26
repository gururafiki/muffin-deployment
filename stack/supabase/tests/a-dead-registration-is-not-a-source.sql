-- A REGULATOR COUNTS WHILE THE COMPANY STILL FILES WITH IT (migration 20261226230500).
--
-- THE FIXTURE MAKES THE RULES DISAGREE. Every company holds an SEC registration and an annual report
-- under it; only the report's age and the second regulator differ:
--   A  a 20-F of ten years ago, and a DART report of last year -> held by DART (SEC under the old rule);
--   B  a 20-F of ten years ago, in a country nobody covers      -> none;
--   C  a 20-F of ten years ago, in Korea, nothing at DART       -> resolvable by DART;
--   D  a 20-F two years old, and a DART report of last year     -> held by SEC, which has priority: a
--      late filer is not a dead registration;
--   E  a 20-F with no year end, received last year              -> held by SEC, by the day received.
\set ON_ERROR_STOP on
begin;
insert into market.security_type (code, name) values ('equity','Equity') on conflict do nothing;
insert into market.countries (iso2, name, flag, drillable) values
  ('KR','Korea, Republic of','KR',true), ('KY','Cayman Islands','KY',false)
on conflict (iso2) do nothing;
update market.disclosure_source set enabled = true where code in ('sec', 'dart');
insert into market.disclosure_coverage (source_code, country_iso2) values ('dart', 'KR') on conflict do nothing;

insert into market.security (security_id, name, security_type_code, country_iso2, cik) values
  ('00000000-0000-0000-0000-0000002612a1','T2612 read at home','equity','KR', 2612001),
  ('00000000-0000-0000-0000-0000002612b1','T2612 read nowhere','equity','KY', 2612002),
  ('00000000-0000-0000-0000-0000002612c1','T2612 not yet read','equity','KR', 2612003),
  ('00000000-0000-0000-0000-0000002612d1','T2612 a late filer','equity','KR', 2612004),
  ('00000000-0000-0000-0000-0000002612e1','T2612 no year end', 'equity','KY', 2612005)
on conflict (security_id) do nothing;
insert into market.security_filer (security_id, source_code, filer_id) values
  ('00000000-0000-0000-0000-0000002612a1', 'dart', '02612001'),
  ('00000000-0000-0000-0000-0000002612d1', 'dart', '02612004')
on conflict do nothing;
insert into market.security_filing
  (security_id, accession_number, report_date, filing_date, report_type, source_code) values
  ('00000000-0000-0000-0000-0000002612a1', 'T2612-a', current_date - 3650, current_date - 3560, '20-F', 'sec-submissions'),
  ('00000000-0000-0000-0000-0000002612a1', 'T2612-A', current_date - 360, current_date - 270, '사업보고서', 'dart'),
  ('00000000-0000-0000-0000-0000002612b1', 'T2612-b', current_date - 3650, current_date - 3560, '20-F', 'sec-submissions'),
  ('00000000-0000-0000-0000-0000002612c1', 'T2612-c', current_date - 3650, current_date - 3560, '20-F', 'sec-submissions'),
  ('00000000-0000-0000-0000-0000002612d1', 'T2612-d', current_date - 730, current_date - 600, '20-F', 'sec-submissions'),
  ('00000000-0000-0000-0000-0000002612d1', 'T2612-D', current_date - 360, current_date - 270, '사업보고서', 'dart'),
  ('00000000-0000-0000-0000-0000002612e1', 'T2612-e', null, current_date - 270, '20-F', 'sec-submissions')
on conflict do nothing;

do $$
declare
  got text;
  expected constant text[][] := array[
    ['00000000-0000-0000-0000-0000002612a1', 'held/dart/02612001'],
    ['00000000-0000-0000-0000-0000002612b1', 'none/-/-'],
    ['00000000-0000-0000-0000-0000002612c1', 'resolvable/dart/-'],
    ['00000000-0000-0000-0000-0000002612d1', 'held/sec/2612004'],
    ['00000000-0000-0000-0000-0000002612e1', 'held/sec/2612005']];
begin
  for i in 1 .. array_length(expected, 1) loop
    select concat_ws('/', capability, coalesce(segment_source, '-'), coalesce(filer_id, '-')) into got
      from market.security_disclosure where security_id = expected[i][1]::uuid;
    if got is distinct from expected[i][2] then
      raise exception 'security % reads % rather than %', expected[i][1], got, expected[i][2];
    end if;
  end loop;
end $$;
rollback;
