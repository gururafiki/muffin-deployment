-- YAHOO LEAVES THE MARKET CAP OUT OF SOME ANSWERS, AND THE LANE THEN ERASED THE ONE IT HELD. Each
-- week's visit rewrites `security_fundamentals`, and an answer without `marketCap` wrote a null
-- over last week's figure. Measured 2026-12-27: 94 of 16,155 companies had an enterprise value and no
-- cap, Kweichow Moutai, TCS, KEPCO and Ping An among them, and every one of the large ones had been
-- answered with its share count a week earlier. Their pages fell back to `security.market_cap`,
-- a column last written in August 2026.
--
-- So a cap stays until an answer states another (muffin-ingest writes it that way), and
-- `market_cap_as_of` says which day it is from.
--
-- The sector page read the August column for EVERY company, because it was left out when the other
-- readers moved (umbrella docs/deferred/2026-10-10-the-native-cap-readers-left-on-the-legacy-column.md).
-- It orders a country's sector list by it.

alter table market.security_fundamentals add column if not exists market_cap_as_of timestamptz;
comment on column market.security_fundamentals.market_cap_as_of is
  'The answer the market cap is from. Older than as_of when a later answer left the cap out.';

update market.security_fundamentals set market_cap_as_of = as_of
 where market_cap is not null and market_cap_as_of is null;

-- The caps only the old column still holds, each with the date it was read. A cap is in the major unit
-- of its quote currency, whatever the company reports in: the old column's own label was the
-- reporting currency for a dozen of them (Santos and Computershare in USD, quoted in AUD).
insert into market.security_fundamentals as f
       (security_id, source_code, as_of, market_cap, market_cap_currency, market_cap_as_of)
select s.security_id, 'yfinance', coalesce(s.market_cap_at, now()), s.market_cap, u.major, s.market_cap_at
  from market.security s
  join market.security_currency c on c.security_id = s.security_id
 cross join lateral (select case c.currency_code when 'GBX' then 'GBP' when 'ILA' then 'ILS'
                                                 when 'ZAC' then 'ZAR' when 'KWF' then 'KWD'
                                                 else c.currency_code end as major) u
  join market.currency held on held.code = u.major
 where s.market_cap > 0 and s.market_cap_at is not null
on conflict (security_id) do update
   set market_cap = excluded.market_cap,
       market_cap_currency = excluded.market_cap_currency,
       market_cap_as_of = excluded.market_cap_as_of
 where f.market_cap is null;

create or replace view market.sector_constituents as
WITH sector_weight AS MATERIALIZED (
         SELECT DISTINCT ON (tf.represents_code, h_1.security_id) tf.represents_code,
            h_1.security_id,
            h_1.weight,
            h_1.market_value,
            h_1.as_of,
            fi.value AS fund_symbol
           FROM market.fund_holding_current h_1
             JOIN market.security_identifier fi ON fi.security_id = h_1.fund_id AND fi.kind_code = 'ticker'::text
             JOIN market.tracked_fund tf ON tf.symbol = fi.value
          ORDER BY tf.represents_code, h_1.security_id, h_1.weight DESC NULLS LAST
        ), industry AS MATERIALIZED (
         SELECT DISTINCT ON (st2.security_id, n.parent_id) st2.security_id,
            n.parent_id,
            n.name
           FROM market.security_taxonomy st2
             JOIN market.taxonomy_node n ON n.node_id = st2.node_id AND n.taxonomy_id = 'muffin'::text AND n.level = 2
          ORDER BY st2.security_id, n.parent_id, n.name
        )
 SELECT DISTINCT ON (tn.code, s.security_id) tn.code AS sector_id,
    s.security_id,
    s.name,
    sym.symbol,
    COALESCE(s.provider_country_iso2, s.country_iso2) AS country_iso2,
    ind.name AS industry,
    h.weight,
    h.fund_symbol,
    COALESCE(f.market_cap, s.market_cap) AS market_cap,
    s.currency_code,
    h.market_value,
    h.as_of
   FROM market.security_taxonomy st
     JOIN market.taxonomy_node tn ON tn.node_id = st.node_id AND tn.taxonomy_id = 'muffin'::text AND tn.level = 1
     JOIN market.data_source ds ON ds.code = st.source_code
     JOIN market.security s ON s.security_id = st.security_id
     LEFT JOIN market.security_fundamentals f ON f.security_id = s.security_id
     LEFT JOIN market.symbol_security sym ON sym.security_id = s.security_id
     LEFT JOIN industry ind ON ind.security_id = s.security_id AND ind.parent_id = tn.node_id
     LEFT JOIN sector_weight h ON h.security_id = s.security_id AND h.represents_code = tn.code
  ORDER BY tn.code, s.security_id, ds.priority DESC, st.as_of DESC;

notify pgrst, 'reload schema';
