-- A LINE FEW COMPANIES HOLD IS COUNTED (migration 20261227235800).
--
-- Two companies file with the SEC, one of them with a revenue. Of the five that do not: one holds a revenue,
-- one held one three years ago, one holds a quarterly one only, one none, and one is marked as not tradeable
-- and holds one, which counts like any other. A company with no balance sheet and a fund are not counted.

\set ON_ERROR_STOP on

begin;

insert into market.security_type (code, name) values ('equity','Equity'), ('etf','ETF') on conflict do nothing;
insert into market.security (security_id, name, security_type_code, is_tradeable)
select ('00000000-0000-0000-0000-00000003580' || i)::uuid, 'T358-' || i,
       case when i = 8 then 'etf' else 'equity' end, i <> 9 from generate_series(1, 9) i;
insert into market.security_statement (security_id, statement, period_ending, period_type, source_code, data, as_of, derived_at)
select ('00000000-0000-0000-0000-00000003580' || i)::uuid, 'balance', current_date - 100, 'annual',
       case when i <= 2 then 'sec-xbrl' else 'yfinance' end, '{}', now(), now() from generate_series(1, 9) i;
insert into market.security_metric (security_id, metric_code, period_type, as_of, value, source_code)
select ('00000000-0000-0000-0000-00000003580' || i)::uuid, code, period, current_date - age, 1, 'yfinance'
  from (values (1, 'revenue', 'annual', 100), (3, 'revenue', 'annual', 100), (4, 'revenue', 'annual', 1100),
               (5, 'revenue', 'quarter', 100), (7, 'revenue', 'annual', 100), (8, 'revenue', 'annual', 100),
               (9, 'revenue', 'annual', 100)) x (i, code, period, age)
union all
select ('00000000-0000-0000-0000-00000003580' || i)::uuid, 'total_assets', 'annual', current_date - 100, 1, 'yfinance'
  from generate_series(1, 9) i where i <> 7;

do $$
declare
  got text;
  n integer;
begin
  delete from market.universe_sample where metric like 'lines.%';
  n := market.sample_line_shares();
  select string_agg(metric || ' ' || value, ', ' order by metric) into got from market.universe_sample
   where metric in ('lines.sec.revenue', 'lines.other.revenue', 'lines.other.total_assets', 'lines.other.net_income');
  if got is distinct from 'lines.other.net_income 0.00, lines.other.revenue 40.00, lines.other.total_assets 100.00, '
                          || 'lines.sec.revenue 50.00' then
    raise exception 'the share of companies holding each line: %', got;
  end if;
  -- Both populations, every line of the three statements.
  if n <> 2 * (select count(*) from market.metric where category in ('income_statement','balance_sheet','cash_flow')) then
    raise exception '% rows written', n;
  end if;
end $$;

rollback;
