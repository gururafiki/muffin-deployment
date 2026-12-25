-- TWO BUDAPEST LINES YAHOO RENAMED IN 2024 ARE NAMED HERE, because the ladder cannot spell them.
--
-- It writes OpenFIGI's ticker and the venue's suffix, and Yahoo moved both lines in July 2024.
-- Measured on Yahoo's chart, 2026-12-25:
--   MTELEKOM.BD  Magyar Telekom: bars that stop on 2024-07-24, typed as a mutual fund.
--   MTEL.BD      the same line today: a live quote and no history.
--   RICHT.BD     Richter, OpenFIGI's ticker: a live quote and no history.
--   RGEDF        Richter's over-the-counter line: bars every day, $0.1 m a day.
-- So Magyar Telekom, which holds no symbol, is priced on the line that is quoted today rather than on
-- a two-year-old close, and Richter keeps the line that has a history. Both are ordinary rows: a held
-- symbol that answers is never replaced by the ladder.

insert into market.security_provider_symbol (security_id, provider_code, symbol)
select i.security_id, 'yfinance', v.symbol
  from (values ('HU0000073507', 'MTEL.BD'), ('HU0000123096', 'RGEDF')) v (isin, symbol)
  join market.security_identifier i on i.kind_code = 'isin' and i.value = v.isin
 where exists (select 1 from market.data_source d where d.code = 'yfinance')
   and not exists (select 1 from market.security_provider_symbol o
                    where o.provider_code = 'yfinance' and o.symbol = v.symbol)
on conflict (security_id, provider_code) do nothing;

refresh materialized view market.symbol_security;
