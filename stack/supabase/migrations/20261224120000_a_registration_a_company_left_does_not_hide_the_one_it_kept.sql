-- A company that left one regulator is read from the one it kept, on every listing.
--
-- PetroChina, Sinopec, China Life and Chalco delisted from New York in 2022. Their over-the-counter
-- lines (PCCYF, SNPMF, CILJF, ALMMF) hold the old SEC registration, their Shanghai lines hold CNINFO.
-- Two filers for one issuer is refused, so those lines never gained the CNINFO link and stood at
-- FY2022, while the Shanghai lines serve FY2025. Measured on production 2026-12-24: 4 listings,
-- ~$460 bn of market cap. Hitachi, NTT, Canon and Tokio Marine hold a dead SEC registration the same
-- way, beside a live EDINET one.
--
-- The refusal is right when both are live: which one speaks for the company is a question. So a filer
-- whose newest annual accounts are more than two years older than those of another filer of the same
-- issuer is not counted. It is dormant only BESIDE a live one: an issuer whose one regulator holds
-- old accounts keeps its link.

create or replace function market.issuer_registry_filers()
returns table (issuer_id uuid, security_id uuid, source_code text, filer_id text)
language sql stable
set search_path to 'market', 'pg_catalog'
as $$
  -- The REGISTRY filers of equities that hold an annual accounts filing from that regulator. A
  -- sibling row is never one: once its history is copied it holds accounts itself, and counting it
  -- would make a company's own copy its source.
  -- ONE PASS OVER THE FILINGS: probed per listing, the newest accounts of 1.2 M rows took a minute.
  with accounts as materialized (
    select sf.security_id, ff.source_code, max(coalesce(sf.report_date, sf.filing_date)) as newest
      from market.security_filing sf
      join market.filing_form ff on ff.form_code = sf.report_type
     where ff.is_annual and ff.carries_segments
     group by sf.security_id, ff.source_code
  ), holders as (
    select s.issuer_id, f.security_id, f.source_code, f.filer_id, a.newest,
           max(a.newest) over (partition by s.issuer_id) as company_newest
      from market.security_filer f
      join market.disclosure_source d on d.code = f.source_code and d.enabled
      join market.security s on s.security_id = f.security_id
      join accounts a on a.security_id = f.security_id and a.source_code = f.source_code
     where f.via = 'registry' and s.issuer_id is not null and s.security_type_code = 'equity'
  )
  -- A REGISTRATION THE COMPANY LEFT is not its filer: PetroChina's SEC one, whose last accounts are
  -- FY2022's, beside CNINFO's. Alone, however old, it still is.
  select h.issuer_id, h.security_id, h.source_code, h.filer_id
    from holders h
   where h.newest is null or h.newest >= h.company_newest - interval '24 months'
$$;
