-- A REVENUE YAHOO DOES NOT TOTAL IS READ FROM ITS TWO PARTS (migration 20261227235500).
--
-- Each company makes two rules disagree. T365-1 states its parts and an operating revenue that is
-- the same; T365-2 states all three, and its total is its own (a bank's lines never add up); T365-3 has
-- operating revenue alone; T365-4's parts and its operating revenue differ, and the parts are right far
-- more often; T365-5 states a total of zero; T365-6 states nothing to read it from; T365-7 has the same
-- lines from another provider that also calls its total `total_revenue`, for which nothing was
-- measured; T365-8 files with the SEC as well.

\set ON_ERROR_STOP on

begin;

insert into market.security_type (code, name) values ('equity','Equity') on conflict do nothing;
insert into market.currency (code, name) values ('JPY','Yen') on conflict do nothing;
insert into market.security (security_id, name, security_type_code)
select ('00000000-0000-0000-0000-00000003650' || i)::uuid, 'T365-' || i, 'equity' from generate_series(1, 8) i;

insert into market.security_statement
  (security_id, statement, period_ending, period_type, source_code, currency, data, as_of) values
  ('00000000-0000-0000-0000-000000036501', 'income', '2025-03-31', 'annual', 'yfinance', 'JPY',
   '{"gross_profit": 40, "cost_of_revenue": 60, "operating_revenue": 100, "net_income": 9}', now()),
  ('00000000-0000-0000-0000-000000036501', 'income', '2025-06-30', 'quarter', 'yfinance', 'JPY',
   '{"gross_profit": 11, "cost_of_revenue": 15, "operating_revenue": 26}', now()),
  ('00000000-0000-0000-0000-000000036501', 'balance', '2025-03-31', 'annual', 'yfinance', 'JPY',
   '{"total_assets": 500, "gross_profit": 1, "cost_of_revenue": 1}', now()),
  ('00000000-0000-0000-0000-000000036502', 'income', '2025-03-31', 'annual', 'yfinance', 'JPY',
   '{"total_revenue": 90, "gross_profit": 40, "cost_of_revenue": 60, "operating_revenue": 80}', now()),
  ('00000000-0000-0000-0000-000000036503', 'income', '2025-03-31', 'annual', 'yfinance', 'JPY',
   '{"operating_revenue": 70, "net_income": 3}', now()),
  ('00000000-0000-0000-0000-000000036504', 'income', '2025-03-31', 'annual', 'yfinance', 'JPY',
   '{"gross_profit": 40, "cost_of_revenue": 60, "operating_revenue": 55}', now()),
  ('00000000-0000-0000-0000-000000036505', 'income', '2025-03-31', 'annual', 'yfinance', 'JPY',
   '{"total_revenue": 0, "gross_profit": 4, "cost_of_revenue": 6, "operating_revenue": 10}', now()),
  ('00000000-0000-0000-0000-000000036506', 'income', '2025-03-31', 'annual', 'yfinance', 'JPY',
   '{"gross_profit": 40, "net_income": 5}', now()),
  ('00000000-0000-0000-0000-000000036507', 'income', '2025-03-31', 'annual', 'sec', 'JPY',
   '{"gross_profit": 40, "cost_of_revenue": 60, "operating_revenue": 100}', now()),
  ('00000000-0000-0000-0000-000000036508', 'income', '2025-03-31', 'annual', 'yfinance', 'JPY',
   '{"gross_profit": 40, "cost_of_revenue": 60, "operating_revenue": 100}', now()),
  ('00000000-0000-0000-0000-000000036508', 'income', '2025-03-31', 'annual', 'sec-xbrl', 'JPY',
   '{"revenue": 101}', now());

do $$
declare
  got text;
begin
  perform market.derive_security_metrics();
  select string_agg(right(security_id::text, 1) || ' ' || period_type || ' ' || value || ' ' || source_code || ' '
                    || coalesce(currency_code, '-'), ', ' order by security_id, as_of)
    into got from market.security_metric
   where security_id::text like '00000000-0000-0000-0000-00000003650%' and metric_code = 'revenue';
  if got is distinct from '1 annual 100 yfinance JPY, 1 quarter 26 yfinance JPY, 2 annual 90 yfinance JPY, '
      || '3 annual 70 yfinance JPY, 4 annual 100 yfinance JPY, 5 annual 0 yfinance JPY, 8 annual 101 sec-xbrl JPY' then
    raise exception 'the revenue of each: %', got;
  end if;

  -- THE STORED STATEMENT IS YAHOO'S, unchanged.
  if exists (select 1 from market.security_statement
              where security_id = '00000000-0000-0000-0000-000000036501' and data ? 'total_revenue') then
    raise exception 'the statement was given a line Yahoo did not send';
  end if;

  -- And a total Yahoo states later takes its place.
  update market.security_statement set data = data || '{"total_revenue": 99}', derived_at = null
   where security_id = '00000000-0000-0000-0000-000000036501' and period_ending = '2025-03-31' and statement = 'income';
  perform market.derive_security_metrics();
  select value::text into got from market.security_metric
   where security_id = '00000000-0000-0000-0000-000000036501' and metric_code = 'revenue' and as_of = '2025-03-31';
  if got is distinct from '99' then raise exception 'the stated total did not win: %', got; end if;
end $$;

rollback;
