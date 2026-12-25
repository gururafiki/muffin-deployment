-- A COMPANY IS SHOWN UNDER THE SYMBOL ITS PRICE COMES FROM (the user, 2026-12-25).
--
-- `security_symbol` preferred the legacy `market.listing` row marked primary, chosen by the retired edge
-- resources from the evidence they had. For 1,081 of 16,539 companies that is another line than the one
-- the price lane asks Yahoo for: Tencent read `TCTZF` over the chart of `0700.HK`, Bajaj Finance `BAF.NS`
-- over `BAJFINANCE.NS`, 102 Taiwanese companies `.TW` over `.TWO`.
--
-- MEASURED BEFORE CHANGING IT, over all 1,081 (2026-12-25):
--   * Yahoo's own name for the priced symbol is the company's in 1,071; nine more are the same company
--     renamed, respelt or merged (Helix, now Hornbeck, `HOS`), and one has no price at all (below);
--   * no symbol that names one company today would name two;
--   * every symbol shown today still leads to its company, through `symbol_alias`.
--
-- TWO PRICED SYMBOLS ARE CORRECTED FIRST, since the rule would now show them:
--   * Futu is asked as `FUTUN.MX`, a Mexican line of a company listed on Nasdaq as `FUTU`;
--   * e& is asked as `ETISALAT.AE`, its name until 2022. Yahoo prices neither spelling (the Emirates are
--     outside what it serves), so this changes only the label.
-- The trigger on the table clears what was recorded under the old symbol, so Futu's history reloads.

update market.security_provider_symbol p set symbol = v.right_one
  from (values ('FUTUN.MX', 'FUTU'), ('ETISALAT.AE', 'EAND.AE')) v (wrong_one, right_one)
 where p.provider_code = 'yfinance' and p.symbol = v.wrong_one
   and not exists (select 1 from market.security_provider_symbol o
                    where o.provider_code = 'yfinance' and o.symbol = v.right_one);

-- FOUR CURATED ENTRIES NAMED ANOTHER COMPANY. `market.instruments` was linked to its securities by any
-- symbol that matched, and a local ticker can be a famous one elsewhere: the Boeing page served BAE
-- Systems (`BA` in London), Caterpillar's served Catapult Sports (`CAT` in Sydney) and SAP's served
-- Sappi (`SAP` in Johannesburg). ExxonMobil's pointed at the security its new holding company replaced
-- in July. Linked by ISIN, as the depositary receipts already are.
update market.instruments i set security_id = d.security_id
  from (values ('BA', 'US0970231058'), ('CAT', 'US1491231015'), ('SAP', 'DE0007164600'),
               ('XOM', 'US30233Q1085')) v (symbol, isin)
  join market.security_identifier d on d.kind_code = 'isin' and d.value = v.isin
 where i.symbol = v.symbol and i.security_id is distinct from d.security_id;

-- The same three sources, the priced symbol first. The columns do not change, so the grants and
-- everything built on the view stay.
create or replace view market.security_symbol as
select s.security_id,
       coalesce(ps.symbol,
                (select l.provider_symbol from market.listing l
                  where l.security_id = s.security_id and l.is_primary limit 1),
                t.value) as symbol
  from market.security s
  left join lateral (select i.value from market.security_identifier i
                      where i.security_id = s.security_id and i.kind_code = 'ticker'
                      order by i.value limit 1) t on true
  left join market.security_provider_symbol ps
         on ps.security_id = s.security_id and ps.provider_code = 'yfinance'
 where coalesce(ps.symbol,
                (select l.provider_symbol from market.listing l
                  where l.security_id = s.security_id and l.is_primary limit 1),
                t.value) is not null;

refresh materialized view market.symbol_security;

-- ANOTHER NAME FOR A COMPANY, and the symbol it is shown under: what an old link or a search for a US
-- over-the-counter ticker needs. A name that is some company's own symbol is never an alias, and one
-- that would lead to two companies leads to neither.
create or replace view market.symbol_alias as
with named as (
  select l.provider_symbol as symbol, l.security_id from market.listing l where l.provider_symbol is not null
  union
  select i.value, i.security_id from market.security_identifier i where i.kind_code = 'ticker'
)
select n.symbol,
       (min(n.security_id::text))::uuid as security_id,
       min(c.symbol) as current_symbol
  from named n
  join market.symbol_security c on c.security_id = n.security_id
 where n.symbol <> c.symbol
   and not exists (select 1 from market.symbol_security x where x.symbol = n.symbol)
 group by n.symbol
having count(distinct n.security_id) = 1;

comment on view market.symbol_alias is
  'Another symbol a company is known by, and the one it is shown under. For old links and search.';
grant select on market.symbol_alias to anon, authenticated, service_role;
