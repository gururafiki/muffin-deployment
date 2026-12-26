-- A REGULATOR COUNTS WHILE THE COMPANY STILL FILES WITH IT.
--
-- `security_disclosure` names the regulator a company's business lines come from. A company counted
-- as `held` by a regulator once ANY annual report of it was on file, however old, and SEC has the
-- highest priority. Measured on production 2026-12-26: 25 companies read `held: sec` on a
-- registration that ended years ago. 18 of them are read by another regulator (Hitachi, Canon,
-- Advantest, PetroChina, China Life, Aviva), so coverage counted them under the wrong one. The
-- other 7 have none (Deutsche Telekom, E.ON, Infineon, Mercedes-Benz, Swisscom), so $0.4 T of
-- companies nobody reads for us looked like the SEC reader's misses.
--
-- THE RULE: an annual report from the last three years. A company files its accounts within a year
-- of their date, so three years leaves room for a late one and none for a dead registration.
--
-- 25 more companies (ESEF 19, MOPS 5, HKEX 1) hold only older reports: 23 read `resolvable`, the
-- regulator covers them and the report is missing, and 2 are in a country no enabled source covers.
--
-- The columns do not change, so the grants stay. Test:
-- tests/a-dead-registration-is-not-a-source.sql.

create or replace view market.security_disclosure as
with enabled_source as materialized (
    select code, priority from market.disclosure_source where enabled
), held as materialized (
    select distinct on (f.security_id) f.security_id, f.source_code, f.filer_id
      from market.security_filer f
      join enabled_source d on d.code = f.source_code
     where exists (
        select 1
          from market.security_filing sf
          join market.filing_form ff on ff.source_code = f.source_code and ff.form_code = sf.report_type
         where sf.security_id = f.security_id and ff.is_annual and ff.carries_segments
           and coalesce(sf.report_date, sf.filing_date) >= current_date - interval '3 years')
     order by f.security_id, d.priority desc, f.source_code
), by_country as materialized (
    select distinct on (c.country_iso2) c.country_iso2, c.source_code
      from market.disclosure_coverage c
      join enabled_source d on d.code = c.source_code
     order by c.country_iso2, d.priority desc, c.source_code
)
select s.security_id,
       coalesce(h.source_code, bc.source_code) as segment_source,
       h.source_code is not null as filer_id_held,
       case when h.source_code is not null then 'held'
            when bc.source_code is not null then 'resolvable'
            else 'none' end as capability,
       h.filer_id
  from market.security s
  left join held h on h.security_id = s.security_id
  left join by_country bc on bc.country_iso2 = coalesce(s.provider_country_iso2, s.country_iso2);
