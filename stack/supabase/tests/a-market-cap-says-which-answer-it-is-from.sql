-- A company's market cap outlives an answer that left it out, dated by the answer it came from, and the
-- sector list is ordered by it.
--
-- WHY THIS EXISTS. 94 companies, Kweichow Moutai and TCS among them, showed a market cap of August
-- 2026 in December: Yahoo had left the figure out of that week's answer, the lane erased last week's,
-- and the page fell back to a column nothing had written since. The sector list read that column for
-- every company.

\set ON_ERROR_STOP on
begin;

insert into market.security_type (code, name) values ('equity', 'Equity') on conflict do nothing;
insert into market.data_source (code, name, priority) values ('yfinance', 'yfinance', 100) on conflict do nothing;
insert into market.currency (code) values ('GBP'), ('GBX'), ('USD'), ('AUD') on conflict do nothing;
insert into market.taxonomy_node (taxonomy_id, code, name, level) values ('muffin', 't2716-sector', 'T2716', 1) on conflict do nothing;
insert into market.security (security_id, name, security_type_code, currency_code, market_cap, market_cap_at) values
  -- visited since: its own cap stands, whatever the old column says
  ('00000000-0000-0000-0000-000122716001', 'T2716 Visited', 'equity', 'USD', 900, '2026-08-12'),
  -- quoted in pence, reports in dollars: the old label would convert it by the wrong rate
  ('00000000-0000-0000-0000-000122716002', 'T2716 Left out', 'equity', 'USD', 500, '2026-08-12'),
  -- no answer at all
  ('00000000-0000-0000-0000-000122716003', 'T2716 Never asked', 'equity', 'AUD', 70, '2026-08-13'),
  -- a cap with no currency from anywhere is not a figure
  ('00000000-0000-0000-0000-000122716004', 'T2716 No currency', 'equity', null, 60, '2026-08-13');
insert into market.security_price_span (security_id, quote_currency) values
  ('00000000-0000-0000-0000-000122716002', 'GBX');
insert into market.security_fundamentals (security_id, source_code, as_of, market_cap, market_cap_currency) values
  ('00000000-0000-0000-0000-000122716001', 'yfinance', '2026-12-20', 100, 'USD'),
  ('00000000-0000-0000-0000-000122716002', 'yfinance', '2026-12-26', null, null);
insert into market.security_taxonomy (security_id, node_id, source_code, as_of)
select s.security_id, n.node_id, 'yfinance', now()
  from market.security s, market.taxonomy_node n
 where s.name like 'T2716 %' and n.code = 't2716-sector';

\i stack/supabase/migrations/20261227160000_a_market_cap_outlives_an_answer_without_one.sql

do $$
declare got text;
begin
  select string_agg(format('%s %s %s %s', replace(s.name, 'T2716 ', ''), f.market_cap, f.market_cap_currency,
                           to_char(f.market_cap_as_of at time zone 'utc', 'YYYY-MM-DD')), '; ' order by s.name) into got
    from market.security s join market.security_fundamentals f using (security_id) where s.name like 'T2716 %';
  if got is distinct from 'Left out 500 GBP 2026-08-12; Never asked 70 AUD 2026-08-13; Visited 100 USD 2026-12-20' then
    raise exception 'the caps held are: %', got;
  end if;
  select string_agg(replace(name, 'T2716 ', '') || ' ' || market_cap, '; ' order by market_cap desc, name) into got
    from market.sector_constituents where sector_id = 't2716-sector' and name <> 'T2716 No currency';
  if got is distinct from 'Left out 500; Visited 100; Never asked 70' then
    raise exception 'the sector list is ordered by: %', got;
  end if;
  raise notice 'ok  a cap keeps its value, its currency and its date';
end $$;
rollback;
