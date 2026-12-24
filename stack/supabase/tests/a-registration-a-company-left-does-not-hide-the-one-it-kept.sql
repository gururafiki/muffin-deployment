-- A listing holding only a registration its company left gains the filer the company kept (migration
-- 20261224120000).
--
--   I1  X (registry sec, newest 20-F FY2022), Y (registry cninfo, newest report filed 2026-03),
--       Z (nothing), X2 (the same CIK as X), T (an old sibling link to sec 990009, with a filing it
--       copied) -> X, X2, Z and T linked to cninfo: a copy is never what a company files
--   I2  U (sec, FY2024), V (cninfo, filed 2026-03) -> both live: REFUSED, no link
--   I3  W (sec, FY2010 only), W2 (nothing) -> W2 linked to sec: old accounts with no live rival
--   I4  R (sec, FY2025), R2 (the same CIK, holding only a 10-K of FY2015), S (nothing) -> S linked
--       to sec, and nothing refused
--       S2 (already linked to sec 990004, holding the 10-K it copied) -> left exactly as it is: were
--       a copy counted as a holder, every link would be dropped with its filings and made again
--   I5  P (a sibling link to sec 990010 and the 10-K it copied, and nobody registered as 990010)
--       -> retracted: a copy does not keep its own link alive

\set ON_ERROR_STOP on

begin;

insert into market.security_type (code, name) values ('equity','Equity') on conflict do nothing;
insert into market.data_source (code, name, priority) values
  ('sec-submissions','SEC submissions',100), ('cninfo','CNINFO',100)
on conflict (code) do nothing;
insert into market.issuer (issuer_id, name) values
  ('00000000-0000-0000-0000-0000000d0a01', 'I1'), ('00000000-0000-0000-0000-0000000d0a02', 'I2'),
  ('00000000-0000-0000-0000-0000000d0a03', 'I3'), ('00000000-0000-0000-0000-0000000d0a04', 'I4'),
  ('00000000-0000-0000-0000-0000000d0a05', 'I5');
insert into market.security (security_id, name, security_type_code, issuer_id) values
  ('00000000-0000-0000-0000-0000000d0b01', 'X',  'equity', '00000000-0000-0000-0000-0000000d0a01'),
  ('00000000-0000-0000-0000-0000000d0b02', 'X2', 'equity', '00000000-0000-0000-0000-0000000d0a01'),
  ('00000000-0000-0000-0000-0000000d0b03', 'Y',  'equity', '00000000-0000-0000-0000-0000000d0a01'),
  ('00000000-0000-0000-0000-0000000d0b04', 'Z',  'equity', '00000000-0000-0000-0000-0000000d0a01'),
  ('00000000-0000-0000-0000-0000000d0b05', 'U',  'equity', '00000000-0000-0000-0000-0000000d0a02'),
  ('00000000-0000-0000-0000-0000000d0b12', 'T',  'equity', '00000000-0000-0000-0000-0000000d0a01'),
  ('00000000-0000-0000-0000-0000000d0b06', 'V',  'equity', '00000000-0000-0000-0000-0000000d0a02'),
  ('00000000-0000-0000-0000-0000000d0b07', 'W',  'equity', '00000000-0000-0000-0000-0000000d0a03'),
  ('00000000-0000-0000-0000-0000000d0b08', 'W2', 'equity', '00000000-0000-0000-0000-0000000d0a03'),
  ('00000000-0000-0000-0000-0000000d0b09', 'R',  'equity', '00000000-0000-0000-0000-0000000d0a04'),
  ('00000000-0000-0000-0000-0000000d0b10', 'R2', 'equity', '00000000-0000-0000-0000-0000000d0a04'),
  ('00000000-0000-0000-0000-0000000d0b11', 'S',  'equity', '00000000-0000-0000-0000-0000000d0a04'),
  ('00000000-0000-0000-0000-0000000d0b14', 'S2', 'equity', '00000000-0000-0000-0000-0000000d0a04'),
  ('00000000-0000-0000-0000-0000000d0b13', 'P',  'equity', '00000000-0000-0000-0000-0000000d0a05');

update market.security set cik = 990001 where security_id in
  ('00000000-0000-0000-0000-0000000d0b01', '00000000-0000-0000-0000-0000000d0b02');
update market.security set cik = 990002 where security_id = '00000000-0000-0000-0000-0000000d0b05';
update market.security set cik = 990003 where security_id = '00000000-0000-0000-0000-0000000d0b07';
update market.security set cik = 990004 where security_id in
  ('00000000-0000-0000-0000-0000000d0b09', '00000000-0000-0000-0000-0000000d0b10');
insert into market.security_filer (security_id, source_code, filer_id, via) values
  ('00000000-0000-0000-0000-0000000d0b03', 'cninfo', 'd0c1', 'registry'),
  ('00000000-0000-0000-0000-0000000d0b06', 'cninfo', 'd0c2', 'registry'),
  ('00000000-0000-0000-0000-0000000d0b12', 'sec', '990009', 'issuer_sibling'),
  ('00000000-0000-0000-0000-0000000d0b13', 'sec', '990010', 'issuer_sibling'),
  ('00000000-0000-0000-0000-0000000d0b14', 'sec', '990004', 'issuer_sibling');

insert into market.security_filing
  (security_id, accession_number, filing_date, report_date, report_type, source_code) values
  ('00000000-0000-0000-0000-0000000d0b01', 'd0-x',  '2023-04-28', '2022-12-31', '20-F', 'sec-submissions'),
  ('00000000-0000-0000-0000-0000000d0b02', 'd0-x',  '2023-04-28', '2022-12-31', '20-F', 'sec-submissions'),
  ('00000000-0000-0000-0000-0000000d0b03', 'd0-y',  '2026-03-30', null,         '年度报告', 'cninfo'),
  ('00000000-0000-0000-0000-0000000d0b12', 'd0-t',  '2026-02-20', '2025-12-31', '10-K', 'sec-submissions'),
  ('00000000-0000-0000-0000-0000000d0b14', 'd0-r',  '2026-02-20', '2025-12-31', '10-K', 'sec-submissions'),
  ('00000000-0000-0000-0000-0000000d0b13', 'd0-p',  '2026-02-20', '2025-12-31', '10-K', 'sec-submissions'),
  ('00000000-0000-0000-0000-0000000d0b05', 'd0-u',  '2025-04-28', '2024-12-31', '20-F', 'sec-submissions'),
  ('00000000-0000-0000-0000-0000000d0b06', 'd0-v',  '2026-03-30', null,         '年度报告', 'cninfo'),
  ('00000000-0000-0000-0000-0000000d0b07', 'd0-w',  '2011-03-01', '2010-12-31', '10-K', 'sec-submissions'),
  ('00000000-0000-0000-0000-0000000d0b09', 'd0-r',  '2026-02-20', '2025-12-31', '10-K', 'sec-submissions'),
  ('00000000-0000-0000-0000-0000000d0b10', 'd0-r2', '2016-02-20', '2015-12-31', '10-K', 'sec-submissions');

do $$
declare
  r record;
  links text;
begin
  select * into r from market.extend_filers_to_issuer_siblings();
  select string_agg(s.name || '=' || f.source_code || ':' || f.filer_id, ',' order by s.name)
    into links
    from market.security_filer f join market.security s using (security_id)
   where f.via = 'issuer_sibling' and s.security_id::text like '%0d0b__';
  if links is distinct from
     'S=sec:990004,S2=sec:990004,T=cninfo:d0c1,W2=sec:990003,X=cninfo:d0c1,X2=cninfo:d0c1,Z=cninfo:d0c1' then
    raise exception 'a registration a company left still speaks for it, or a live one no longer does: %', links;
  end if;
  if r.refused <> 1 then
    raise exception '% issuers refused rather than the one with two live regulators', r.refused;
  end if;
  -- T's and P's links go; S2's stays, and the filing it copied with it.
  if r.retracted <> 2 then
    raise exception '% links retracted rather than the two nobody is registered under', r.retracted;
  end if;
  if not exists (select 1 from market.security_filing
                  where security_id = '00000000-0000-0000-0000-0000000d0b14' and accession_number = 'd0-r') then
    raise exception 'a link that was right lost the filing it had copied';
  end if;
  -- The old registration itself stays: its filings are still the company's, and are kept.
  if not exists (select 1 from market.security_filer
                  where security_id = '00000000-0000-0000-0000-0000000d0b01' and source_code = 'sec') then
    raise exception 'the SEC registration row was removed';
  end if;
  raise notice 'ok  a listing is read from the regulator its company still files with';
end $$;

rollback;
