-- TEN COMPANIES WERE PRICED ON A LINE NOBODY TRADES. Each is incorporated in one country and listed
-- in New York, and OpenFIGI's lookup for the home country answered with a secondary line there:
-- Chubb as `AEX.SW`, Garmin as `GRMN.SW`, Arm as `0ADF.L`, Bunge as `Q23.SW`. Yahoo holds no company
-- data for eight of them, so their pages had no market cap, no price in 60 days and no
-- fundamentals.
--
-- MEASURED 2026-12-25: every equity with a US ticker and no market cap on its priced line. Of the 21,
-- nine are share-buyback lines, one (Luxfer) has no price under its US ticker either, and one
-- (Okeanis, Oslo) has a market cap. For these ten, Yahoo's chart names the same company under the
-- US ticker, in dollars, with 0.2 to 69 million shares a day.
--
-- The trigger on the table clears what was recorded under the old symbol, so each price history
-- reloads at the company's next visit.

update market.security_provider_symbol p set symbol = v.right_one
  from (values ('AEX.SW', 'CB'), ('GRMN.SW', 'GRMN'), ('0ADF.L', 'ARM'), ('Q23.SW', 'BG'),
               ('BVN.LM', 'BVN'), ('RIGN.SW', 'RIG'), ('1CG.SW', 'CRSP'), ('49G.SW', 'ONON'),
               ('DRUG.TO', 'DRUG'), ('EU.TO', 'EU')) v (wrong_one, right_one)
 where p.provider_code = 'yfinance' and p.symbol = v.wrong_one
   -- The company's own US ticker, or this is some other company's line.
   and exists (select 1 from market.security_identifier i
                where i.security_id = p.security_id and i.kind_code = 'ticker' and i.value = v.right_one)
   and not exists (select 1 from market.security_provider_symbol o
                    where o.provider_code = 'yfinance' and o.symbol = v.right_one);

refresh materialized view market.symbol_security;
