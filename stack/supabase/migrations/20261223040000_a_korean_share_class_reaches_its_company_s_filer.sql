-- A KOREAN SHARE CLASS REACHES ITS COMPANY'S FILER (Phase 6c's reader gaps; Phase 6c decision 1:
-- the company key is the regulator filer, and every listing of a company maps to it).
--
-- WHY. DART's registry lists one stock code per company, the common's, so a preferred line never
-- held a DART filer, and the sibling links (shared LEI issuer, CNINFO orgId) do not reach it: Korean
-- preferred lines carry no LEI issuer. Measured 2026-12-23, four large preferred lines held no filer
-- while their common did: Samsung Electro-Mechanics (KR7009151002, beside KR7009150004), Korea
-- Investment Holdings (071055 beside 071050), Amorepacific (090435) and LG H&H (051905), each with
-- its own price history.
--
-- THE KEY. A Korean equity ISIN is KR7, the five-character issuer code KRX assigns the issuer, the
-- issue type, two characters and a check digit, so digits 4-8 are shared by every share class of a
-- company: KR7009150004 and KR7009151002, KR7071050009 and KR7071051007. It is a regulator's own
-- identifier, like CNINFO's orgId, never a name match. The rule is the LEI rule's: holes only, one
-- filer per issuer code or the code is refused, and a share class whose LEI link and KRX link name
-- different filers is refused too.
create or replace function market.issuer_sibling_links()
 returns table(security_id uuid, source_code text, filer_id text)
 language sql
 stable
 set search_path to 'market', 'pg_catalog'
as $function$
  with held as materialized (select * from market.issuer_registry_filers()),
  by_issuer as materialized (
    select h.issuer_id, min(h.source_code) source_code, min(h.filer_id) filer_id
      from held h
     group by h.issuer_id
    -- ONE FILER PER ISSUER, or the issuer is refused: two filer ids is a question, not a choice.
    having count(distinct (h.source_code, h.filer_id)) = 1
  ),
  -- THE REGISTRY FILERS OF KOREAN EQUITIES HOLDING ACCOUNTS, by KRX issuer code (ISIN digits 4-8).
  krx_held as materialized (
    select substr(i.value, 4, 5) issuer_code, f.security_id, f.source_code, f.filer_id
      from market.security_filer f
      join market.disclosure_source d on d.code = f.source_code and d.enabled
      join market.security s on s.security_id = f.security_id
      join market.security_identifier i
        on i.security_id = f.security_id and i.kind_code = 'isin'
       and i.value ~ '^KR7[0-9A-Z]{9}$'
     where f.via = 'registry' and s.security_type_code = 'equity'
       and exists (select 1
                     from market.security_filing sf
                     join market.filing_form ff
                       on ff.source_code = f.source_code and ff.form_code = sf.report_type
                    where sf.security_id = f.security_id and ff.is_annual and ff.carries_segments)
  ),
  by_krx as materialized (
    select k.issuer_code, min(k.source_code) source_code, min(k.filer_id) filer_id
      from krx_held k
     group by k.issuer_code
    having count(distinct (k.source_code, k.filer_id)) = 1
  ),
  candidates as (
    select s.security_id, i.source_code, i.filer_id
      from by_issuer i
      join market.security s on s.issuer_id = i.issuer_id
     where s.security_type_code = 'equity'
    union
    select si.security_id, k.source_code, k.filer_id
      from by_krx k
      join market.security_identifier si
        on si.kind_code = 'isin' and si.value ~ '^KR7[0-9A-Z]{9}$'
       and substr(si.value, 4, 5) = k.issuer_code
      join market.security s on s.security_id = si.security_id
     where s.security_type_code = 'equity'
  )
  select c.security_id, min(c.source_code), min(c.filer_id)
    from candidates c
   -- HOLES ONLY: a listing holding its own registry filer with accounts is served already.
   where not exists (select 1 from held h where h.security_id = c.security_id)
     and not exists (select 1 from krx_held k where k.security_id = c.security_id)
   group by c.security_id
  -- A LEI LINK AND A KRX LINK NAMING DIFFERENT FILERS is a question, not a choice.
  having count(distinct (c.source_code, c.filer_id)) = 1
$function$;

revoke all on function market.issuer_sibling_links() from public, anon, authenticated;
grant execute on function market.issuer_sibling_links() to ingest_rw, service_role;
