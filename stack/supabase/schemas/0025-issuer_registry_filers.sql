CREATE OR REPLACE FUNCTION market.issuer_registry_filers()
 RETURNS TABLE(issuer_id uuid, security_id uuid, source_code text, filer_id text)
 LANGUAGE sql
 STABLE
 SET search_path TO 'market', 'pg_catalog'
AS $function$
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
$function$;
