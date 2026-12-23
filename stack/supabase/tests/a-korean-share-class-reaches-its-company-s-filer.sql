-- A Korean share class reaches its company's DART filer through the KRX issuer code in its ISIN
-- (digits 4-8), holes only, refused when the code names two filers or when the LEI link and the
-- KRX link disagree (migration 20261223040000).
--
-- What the rule must do:
--   K1  common KR7111110001 (registry dart k1, an annual report); preferred KR7111115000 (no
--       issuer, no filer) -> linked dart:k1 by the KRX code ALONE; KR4111110000 (an equity whose
--       ISIN is not a share's) -> never; KR7111119002 (a bond) -> never
--   K2  two registry filers under one code (k2a, k2b) -> a third line KR7222225001 is REFUSED
--   K3  common KR7333330003 holds only a quarterly report (not accounts) -> its preferred is not linked
--   K4  preferred KR7444445000 shares issuer I4 with a SEC registry filer (sec:444) while its code
--       names dart:k4 -> REFUSED
--   K5  common KR7555550005 (dart k5) and preferred KR7555555000 share issuer I5 -> both links
--       name dart:k5 -> linked once

\set ON_ERROR_STOP on

begin;

update market.segment_parser set version = 20 where regulator in ('sec', 'dart');

insert into market.security_type (code, name) values ('equity','Equity'), ('bond','Bond')
  on conflict do nothing;
insert into market.data_source (code, name, priority) values
  ('sec-submissions','SEC submissions',100), ('dart','DART',100), ('t-krx','KRX test',100)
on conflict (code) do nothing;

insert into market.issuer (issuer_id, name) values
  ('00000000-0000-0000-0000-0000000303a4', 'I4'), ('00000000-0000-0000-0000-0000000303a5', 'I5');

insert into market.security (security_id, name, security_type_code, issuer_id) values
  ('00000000-0000-0000-0000-000000030301', 'K1 common',    'equity', null),
  ('00000000-0000-0000-0000-000000030302', 'K1 preferred', 'equity', null),
  ('00000000-0000-0000-0000-000000030303', 'K1 other',     'equity', null),
  ('00000000-0000-0000-0000-000000030304', 'K1 bond',      'bond',   null),
  ('00000000-0000-0000-0000-000000030305', 'K2 a',         'equity', null),
  ('00000000-0000-0000-0000-000000030306', 'K2 b',         'equity', null),
  ('00000000-0000-0000-0000-000000030307', 'K2 c',         'equity', null),
  ('00000000-0000-0000-0000-000000030308', 'K3 common',    'equity', null),
  ('00000000-0000-0000-0000-000000030309', 'K3 preferred', 'equity', null),
  ('00000000-0000-0000-0000-000000030310', 'K4 ADR',       'equity', '00000000-0000-0000-0000-0000000303a4'),
  ('00000000-0000-0000-0000-000000030311', 'K4 common',    'equity', null),
  ('00000000-0000-0000-0000-000000030312', 'K4 preferred', 'equity', '00000000-0000-0000-0000-0000000303a4'),
  ('00000000-0000-0000-0000-000000030313', 'K5 common',    'equity', '00000000-0000-0000-0000-0000000303a5'),
  ('00000000-0000-0000-0000-000000030314', 'K5 preferred', 'equity', '00000000-0000-0000-0000-0000000303a5');

insert into market.security_identifier (kind_code, value, security_id, source_code) values
  ('isin', 'KR7111110001', '00000000-0000-0000-0000-000000030301', 't-krx'),
  ('isin', 'KR7111115000', '00000000-0000-0000-0000-000000030302', 't-krx'),
  ('isin', 'KR4111110000', '00000000-0000-0000-0000-000000030303', 't-krx'),
  ('isin', 'KR7111119002', '00000000-0000-0000-0000-000000030304', 't-krx'),
  ('isin', 'KR7222220002', '00000000-0000-0000-0000-000000030305', 't-krx'),
  ('isin', 'KR7222221000', '00000000-0000-0000-0000-000000030306', 't-krx'),
  ('isin', 'KR7222225001', '00000000-0000-0000-0000-000000030307', 't-krx'),
  ('isin', 'KR7333330003', '00000000-0000-0000-0000-000000030308', 't-krx'),
  ('isin', 'KR7333335002', '00000000-0000-0000-0000-000000030309', 't-krx'),
  ('isin', 'US4444440004', '00000000-0000-0000-0000-000000030310', 't-krx'),
  ('isin', 'KR7444440005', '00000000-0000-0000-0000-000000030311', 't-krx'),
  ('isin', 'KR7444445000', '00000000-0000-0000-0000-000000030312', 't-krx'),
  ('isin', 'KR7555550005', '00000000-0000-0000-0000-000000030313', 't-krx'),
  ('isin', 'KR7555555000', '00000000-0000-0000-0000-000000030314', 't-krx');

update market.security set cik = 444 where security_id = '00000000-0000-0000-0000-000000030310';
insert into market.security_filer (security_id, source_code, filer_id, via) values
  ('00000000-0000-0000-0000-000000030301', 'dart', 'k1',  'registry'),
  ('00000000-0000-0000-0000-000000030305', 'dart', 'k2a', 'registry'),
  ('00000000-0000-0000-0000-000000030306', 'dart', 'k2b', 'registry'),
  ('00000000-0000-0000-0000-000000030308', 'dart', 'k3',  'registry'),
  ('00000000-0000-0000-0000-000000030311', 'dart', 'k4',  'registry'),
  ('00000000-0000-0000-0000-000000030313', 'dart', 'k5',  'registry');

insert into market.security_filing
  (security_id, accession_number, filing_date, report_date, report_type, source_code, is_xbrl,
   segments_parsed_at, segments_parser_version) values
  ('00000000-0000-0000-0000-000000030301', 'k1-ar', '2025-03-01', '2024-12-31', '사업보고서', 'dart', true, now(), 20),
  ('00000000-0000-0000-0000-000000030305', 'k2a-ar', '2025-03-01', '2024-12-31', '사업보고서', 'dart', true, now(), 20),
  ('00000000-0000-0000-0000-000000030306', 'k2b-ar', '2025-03-01', '2024-12-31', '사업보고서', 'dart', true, now(), 20),
  ('00000000-0000-0000-0000-000000030308', 'k3-q',  '2025-05-01', '2025-03-31', '분기보고서', 'dart', true, now(), 20),
  ('00000000-0000-0000-0000-000000030310', 'k4-10k', '2025-02-01', '2024-12-31', '10-K', 'sec-submissions', true, now(), 20),
  ('00000000-0000-0000-0000-000000030311', 'k4-ar', '2025-03-01', '2024-12-31', '사업보고서', 'dart', true, now(), 20),
  ('00000000-0000-0000-0000-000000030313', 'k5-ar', '2025-03-01', '2024-12-31', '사업보고서', 'dart', true, now(), 20);

do $$
declare
  r record;
  c record;
  links text;
begin
  select string_agg(s.name || '=' || l.source_code || ':' || l.filer_id, ',' order by s.name) into links
    from market.issuer_sibling_links() l join market.security s using (security_id)
   where s.security_id::text like '%0303%';
  if links is distinct from 'K1 preferred=dart:k1,K5 preferred=dart:k5' then
    raise exception 'sibling links are % rather than K1 preferred=dart:k1,K5 preferred=dart:k5', links;
  end if;

  select * into r from market.extend_filers_to_issuer_siblings();
  if (r.inserted, r.retracted, r.refused) is distinct from (2, 0, 0) then
    raise exception 'extend returned inserted %, retracted %, refused % rather than 2, 0, 0',
      r.inserted, r.retracted, r.refused;
  end if;

  -- THE LINK BRINGS THE HISTORY: the preferred line is a holder to copy, and its copy is the
  -- common's annual report.
  select string_agg(s.name || '=' || h.source_code, ',' order by s.name) into links
    from market.filer_holders_to_copy() h join market.security s using (security_id)
   where s.security_id::text like '%0303%';
  if links is distinct from 'K1 preferred=dart,K5 preferred=dart' then
    raise exception 'holders to copy are % rather than K1 preferred=dart,K5 preferred=dart', links;
  end if;
  select * into c from market.copy_filer_history('00000000-0000-0000-0000-000000030302', 'dart');
  if c.filings is distinct from 1 then
    raise exception 'the preferred line copied % filings rather than 1', c.filings;
  end if;

  -- A second run neither retracts the link nor makes the preferred line a source.
  select * into r from market.extend_filers_to_issuer_siblings();
  if (r.inserted, r.retracted, r.refused) is distinct from (0, 0, 0) then
    raise exception 'a second run returned inserted %, retracted %, refused % rather than 0, 0, 0',
      r.inserted, r.retracted, r.refused;
  end if;
end $$;

rollback;
