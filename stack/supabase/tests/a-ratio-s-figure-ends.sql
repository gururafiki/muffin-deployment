-- A PRICE RATIO STOPS USING A FIGURE NOBODY STATES ANY MORE, AND A SPIN-OFF DOES NOT MAKE THE PAST
-- CHEAP (migration 20261227200000).
--
-- The company states its cash flow once, three years ago, and its earnings every year. The ratio on
-- cash flow must end 18 months after that figure while the one on earnings goes on, so a rule that ends
-- everything, or nothing, fails. Its shares cost 100 before it spun a business off and 80 after; the
-- provider restates the 100 as 78.06 (1.281), and the earnings of the time are still the whole
-- company's.

\set ON_ERROR_STOP on

begin;

insert into market.security_type (code, name) values ('equity','Equity') on conflict do nothing;
insert into market.data_source (code, name, priority) values ('sec-xbrl','SEC XBRL',275) on conflict (code) do nothing;
insert into market.identifier_kind (code, name) values ('ticker','Ticker') on conflict do nothing;
insert into market.currency (code, name) values ('USD','US Dollar') on conflict (code) do nothing;
insert into market.security (security_id, name, security_type_code, currency_code) values
  ('00000000-0000-0000-0000-000000020003', 'T200 Spun Off', 'equity', 'USD');
insert into market.security_identifier (kind_code, value, security_id, source_code) values
  ('ticker', 'T200C', '00000000-0000-0000-0000-000000020003', 'sec-xbrl');
insert into market.security_metric (security_id, metric_code, period_type, as_of, value, currency_code, source_code)
select '00000000-0000-0000-0000-000000020003', m, 'ttm', current_date - d, v, 'USD', 'sec-xbrl'
  from (values ('free_cash_flow', 1100, 500::numeric), ('eps_diluted', 1100, 5), ('eps_diluted', 735, 5),
               ('eps_diluted', 370, 5), ('eps_diluted', 5, 5)) x (m, d, v);
insert into market.security_metric (security_id, metric_code, period_type, as_of, value, currency_code, source_code)
select '00000000-0000-0000-0000-000000020003', 'shares_diluted', 'quarter', current_date - d, 100, null, 'sec-xbrl'
  from (values (1100), (735), (370), (5)) x (d);
insert into market.price_bar (security_id, trade_date, close, currency_code, source_code)
select '00000000-0000-0000-0000-000000020003', current_date - d, c, 'USD', 'yfinance'
  from (values (1000, 78.06::numeric), (400, 78.06), (2, 80)) x (d, c);
insert into market.security_corporate_action (security_id, ex_date, kind, value, source_code, observed_symbol) values
  ('00000000-0000-0000-0000-000000020003', current_date - 200, 'split', 1.281, 'yfinance', 'T200');
refresh materialized view market.symbol_security;

do $$
declare got text;
begin
  select string_agg((current_date - date) || ': close ' || round(close, 2) || ' pe ' || coalesce(round(pe_ratio, 2)::text, '-')
                    || ' p/fcf ' || coalesce(round(price_to_fcf, 2)::text, '-')
                    || ' yield ' || coalesce(round(earnings_yield_pct, 2)::text, '-'), ', ' order by date) into got
    from market.security_ratio_series where symbol = 'T200C' and grain = 'weekly';
  if got is distinct from '1000: close 78.06 pe 20.00 p/fcf 20.00 yield 5.00, 400: close 78.06 pe 20.00 p/fcf - yield 5.00, '
                          || '2: close 80.00 pe 16.00 p/fcf - yield 6.25' then
    raise exception 'the three weeks read: %', got;
  end if;
  raise notice 'ok  a ratio''s figure ends, and a spin-off leaves the past as it was';
end $$;

rollback;
