-- DEBT THAT IS ALL ACCOUNTED FOR HAS NO LONG-TERM PART (migration 20261227235700).
--
-- T357-1: leases and current debt are all of it. T357-2: current debt alone is. T357-3: leases alone, so
-- no debt at all. T357-4: something is left over and nothing says what. T357-5: the other lines account
-- for all of it, and Yahoo states a long-term part all the same (a finance lease counted in both): its own
-- figure stands. T357-6: no total stated. T357-7: the same lines from another provider. T357-8: a rounding
-- unit is left over, which is no debt of its own.

\set ON_ERROR_STOP on

begin;

insert into market.security_type (code, name) values ('equity','Equity') on conflict do nothing;
insert into market.currency (code, name) values ('JPY','Yen') on conflict do nothing;
insert into market.security (security_id, name, security_type_code)
select ('00000000-0000-0000-0000-00000003570' || i)::uuid, 'T357-' || i, 'equity' from generate_series(1, 8) i;

insert into market.security_statement
  (security_id, statement, period_ending, period_type, source_code, currency, data, as_of)
select ('00000000-0000-0000-0000-00000003570' || i)::uuid, st, '2025-03-31', pt, src, 'JPY', d::jsonb, now()
  from (values
    (1, 'balance', 'annual',  'yfinance', '{"total_debt": 100, "capital_lease_obligations": 30, "current_debt": 70}'),
    (1, 'balance', 'quarter', 'yfinance', '{"total_debt": 90, "capital_lease_obligations": 30, "current_debt": 60}'),
    (2, 'balance', 'annual',  'yfinance', '{"total_debt": 100, "current_debt": 100}'),
    (3, 'balance', 'annual',  'yfinance', '{"total_debt": 50, "capital_lease_obligations": 50}'),
    (4, 'balance', 'annual',  'yfinance', '{"total_debt": 100, "capital_lease_obligations": 10, "current_debt": 40}'),
    (5, 'balance', 'annual',  'yfinance', '{"total_debt": 100, "capital_lease_obligations": 40, "current_debt": 60, "long_term_debt": 25}'),
    (6, 'balance', 'annual',  'yfinance', '{"current_debt": 5, "capital_lease_obligations": 2}'),
    (7, 'balance', 'annual',  'sec-xbrl', '{"total_debt": 100, "current_debt": 100, "short_term_debt": 100}'),
    (8, 'balance', 'annual',  'yfinance', '{"total_debt": 1000, "capital_lease_obligations": 300, "current_debt": 695}')
  ) x (i, st, pt, src, d);

do $$
declare
  got text;
begin
  -- Only a balance sheet has this line.
  if market.lines_to_read('yfinance', 'cash', '{"total_debt": 100, "current_debt": 100}') ? 'long_term_debt' then
    raise exception 'a cash-flow statement was given a long-term debt';
  end if;

  perform market.derive_security_metrics();
  select string_agg(right(security_id::text, 1) || ' ' || left(period_type, 1) || ' ' || metric_code || ' ' || value, ', '
                    order by security_id, period_type, metric_code)
    into got from market.security_metric
   where security_id::text like '00000000-0000-0000-0000-00000003570%' and metric_code like '%debt';
  if got is distinct from '1 a long_term_debt 0, 1 a short_term_debt 70, 1 a total_debt 70, '
      || '1 q long_term_debt 0, 1 q short_term_debt 60, 1 q total_debt 60, '
      || '2 a long_term_debt 0, 2 a short_term_debt 100, 2 a total_debt 100, '
      || '3 a long_term_debt 0, 3 a total_debt 0, 4 a short_term_debt 40, '
      || '5 a long_term_debt 25, 5 a short_term_debt 60, 5 a total_debt 85, 6 a short_term_debt 5, '
      || '7 a short_term_debt 100, 8 a long_term_debt 0, 8 a short_term_debt 695, 8 a total_debt 695' then
    raise exception 'the debt of each: %', got;
  end if;
  if exists (select 1 from market.security_statement
              where security_id::text like '00000000-0000-0000-0000-00000003570%' and data ? 'long_term_debt'
                and right(security_id::text, 1) <> '5') then
    raise exception 'a statement was given a line Yahoo did not send';
  end if;
end $$;

rollback;
