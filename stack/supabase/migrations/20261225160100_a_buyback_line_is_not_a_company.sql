-- A BUYBACK LINE IS NOT A COMPANY. Decided by the user 2026-12-25: remove the thirteen and stop adding them
-- (umbrella docs/deferred/2026-12-25-some-companies-are-held-twice.md).
--
-- WHY. A Swiss company opens a "second trading line" to buy back its own shares, and closes it afterwards.
-- The directory lists it as a line with a share class of its own and Yahoo prices it, so the weekly
-- promotion took thirteen of them for companies: ABB, Accelleron, Alcon, Amrize, Geberit, Lindt (twice),
-- Logitech, PolyPeptide, Swiss Life, Swiss Re, TX Group and UBS.
--
-- HOW ONE IS KNOWN. SIX names it by adding `E` to the company's own ticker (`ABBN`, `ABBNE`; a second one
-- `NOVNEE`). The directory's names spell it many ways (`2 LINIE`, `-NEW`, `BB LNE`, or nothing for
-- Calida), so the ticker decides, with the first five letters of the two names equal. Over the whole
-- directory on 2026-12-25 that is 26 tickers, all second lines. With four letters `CATE` (Catena) read
-- as Caterpillar's.
--
-- WHAT.
--   1. `market.second_line` names them. The weekly candidates and the app's "listed, not tracked yet"
--      search leave them out.
--   2. The thirteen are deleted, with what hangs off them. Each company has its own record, and the lines
--      held nothing that record lacks: compared row by row before this was written. (`ALCE` held SEC
--      filings of Aedis Energy, whose US ticker is `ALCE`: see 20261225160000.)
--      Calida, Holcim and Valiant have one too, found after the user was asked about thirteen, so
--      they are left for the next question.
--
-- Guard: tests/a-buyback-line-is-not-a-company.sql.

create or replace view market.second_line as
select distinct b.figi, b.share_class_figi, b.ticker, b.name, a.ticker as company_ticker
  from market.venue_listing b
  cross join (values (1), (2)) n (k)
  join market.venue_listing a
    on a.exch_code = b.exch_code
   and a.ticker = left(b.ticker, -n.k)
   and left(a.name, 5) = left(b.name, 5)
 where b.exch_code in ('SW', 'SE')
   and right(b.ticker, n.k) = repeat('E', n.k);

comment on view market.second_line is
  'Swiss second trading lines: opened to buy back shares, named by adding E to the company''s ticker. '
  'Not companies: never promoted, never offered for tracking. Decided 2026-12-25.';

grant select on market.second_line to anon, authenticated, service_role, ingest_rw;

create or replace view market.promotion_candidate as
WITH live AS (
         SELECT v.figi,
            v.composite_figi,
            v.share_class_figi,
            v.exch_code,
            v.ticker,
            v.name,
            v.provider_symbol,
            v.security_type,
            e.country_iso2,
            e.promotion_enabled,
            e.promotion_tier,
            e.preference,
            count(*) OVER w AS listings,
            min(e.country_iso2) OVER w AS country_min,
            max(e.country_iso2) OVER w AS country_max
           FROM market.venue_listing v
             JOIN market.exchange e ON e.exch_code = v.exch_code
          WHERE v.absent_since IS NULL AND v.share_class_figi IS NOT NULL
          WINDOW w AS (PARTITION BY v.share_class_figi)
        ), chosen AS (
         SELECT DISTINCT ON (l.share_class_figi) l.figi,
            l.composite_figi,
            l.share_class_figi,
            l.exch_code,
            l.ticker,
            l.name,
            l.provider_symbol,
            l.security_type,
            l.country_iso2,
            l.promotion_enabled,
            l.promotion_tier,
            l.preference,
            l.listings,
            l.country_min,
            l.country_max
           FROM live l
          WHERE l.promotion_enabled AND l.country_min = l.country_max AND l.name IS NOT NULL AND (l.security_type = ANY (ARRAY['Common Stock'::text, 'REIT'::text])) AND l.ticker !~ '^[0-9]{5,}[A-Z]$'::text
          ORDER BY l.share_class_figi, l.preference, l.exch_code, l.figi
        )
 SELECT share_class_figi,
    figi,
    composite_figi,
    exch_code,
    ticker,
    name,
    country_iso2,
    provider_symbol,
    security_type,
    promotion_tier,
    preference,
    listings
   FROM chosen ch
  WHERE NOT (EXISTS ( SELECT 1
           FROM market.security_identifier si
          WHERE si.kind_code = 'share_class_figi'::text AND si.value = ch.share_class_figi)) AND NOT (EXISTS ( SELECT 1
           FROM market.security_identifier si
          WHERE si.kind_code = 'figi'::text AND si.value = COALESCE(ch.composite_figi, ch.figi))) AND NOT (EXISTS ( SELECT 1
           FROM market.security_provider_symbol ps
          WHERE upper(ps.symbol) = upper(ch.provider_symbol))) AND NOT (EXISTS ( SELECT 1
           FROM market.security_identifier ti
          WHERE ti.kind_code = 'ticker'::text AND upper(ti.value) = upper(ch.provider_symbol))) AND NOT (EXISTS ( SELECT 1
           FROM market.promotion_probe pp
          WHERE pp.figi = ch.figi AND pp.outcome <> 'priced'::text AND pp.observed_at > (now() - '90 days'::interval))) AND NOT (EXISTS ( SELECT 1
           FROM market.second_line sl
          WHERE sl.share_class_figi = ch.share_class_figi));

create or replace view market.untracked_listing as
SELECT figi,
    composite_figi,
    exch_code,
    ticker,
    name,
    country_iso2,
    provider_symbol
   FROM market.venue_listing l
  WHERE name IS NOT NULL AND absent_since IS NULL AND NOT (EXISTS ( SELECT 1
           FROM market.security_identifier si
          WHERE si.kind_code = 'figi'::text AND si.value = l.composite_figi)) AND NOT (EXISTS ( SELECT 1
           FROM market.security_provider_symbol ps
          WHERE upper(ps.symbol) = upper(l.provider_symbol))) AND NOT (EXISTS ( SELECT 1
           FROM market.security_identifier ti
          WHERE ti.kind_code = 'ticker'::text AND upper(ti.value) = upper(l.provider_symbol))) AND NOT (EXISTS ( SELECT 1
           FROM market.second_line sl
          WHERE sl.figi = l.figi));

create temp table gone on commit drop as
select distinct i.security_id
  from market.second_line l
  join market.security_identifier i on i.kind_code = 'share_class_figi' and i.value = l.share_class_figi
  join market.security_provider_symbol p on p.security_id = i.security_id and p.provider_code = 'yfinance'
 where p.symbol in ('ABBNE.SW', 'ACLNE.SW', 'ALCE.SW', 'AMRZE.SW', 'GEBNE.SW', 'LISNE.SW', 'LISPE.SW',
                    'LOGNE.SW', 'PPGNE.SW', 'SLHNE.SW', 'SRENE.SW', 'TXGNE.SW', 'UBSGE.SW')
   -- The company itself stays, so it must be there.
   and exists (select 1 from market.venue_listing v
                 join market.security_identifier c on c.kind_code = 'share_class_figi' and c.value = v.share_class_figi
                where v.exch_code in ('SW', 'SE') and v.ticker = l.company_ticker)
   and not exists (select 1 from market.fund_holding h where h.security_id = i.security_id)
   and not exists (select 1 from market.instruments n where n.security_id = i.security_id);

-- Its key to a security is set to null on delete, which would leave dates belonging to nobody.
delete from market.earnings_calendar c using gone g where c.security_id = g.security_id;
delete from market.security s using gone g where s.security_id = g.security_id;

drop table gone;

refresh materialized view market.symbol_security;
