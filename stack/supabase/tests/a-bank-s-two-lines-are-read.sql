-- A BANK'S TWO LINES ARE READ (migration 20261227190000).
--
-- muffin-ingest adds the two tags into a bank's revenue, and finds them by these exact names in this
-- table. Either missing, every bank keeps its fees or nothing, with no error anywhere. And both must
-- reach the metrics: a line of a statement nobody maps is stored and never served.

\set ON_ERROR_STOP on

begin;

do $$
declare
  got text;
begin
  select string_agg(metric_code || ' ' || concept || ' ' || unit, ', ' order by metric_code) into got
    from market.xbrl_fact_concept
   where taxonomy = 'us-gaap' and concept in ('InterestIncomeExpenseNet', 'NoninterestIncome');
  if got is distinct from 'net_interest_income InterestIncomeExpenseNet USD, '
                          || 'noninterest_income NoninterestIncome USD' then
    raise exception 'the reader finds a bank''s two lines by these tags, and found: %', got;
  end if;

  -- One year of a bank as the reader writes it, through the derivation.
  insert into market.security (security_id, name, security_type_code)
  values ('0000000a-0000-4000-8000-0000000000ba', 'A Bank', 'equity');
  insert into market.security_statement
    (security_id, statement, period_ending, period_type, source_code, currency, data, as_of)
  values ('0000000a-0000-4000-8000-0000000000ba', 'income', '2023-12-31', 'annual', 'sec-xbrl', null,
          '{"period_ending": "2023-12-31", "revenue": 8708, "net_interest_income": 5827,
            "noninterest_income": 2881, "computed": ["revenue"]}', now());
  perform market.derive_security_metrics();
  select string_agg(metric_code || '=' || value, ' ' order by metric_code) into got
    from market.security_metric
   where security_id = '0000000a-0000-4000-8000-0000000000ba' and period_type = 'annual';
  if got is distinct from 'net_interest_income=5827 noninterest_income=2881 revenue=8708' then
    raise exception 'a bank''s year derives its three figures and nothing else, not: %', got;
  end if;

  -- A flow, so the trailing year adds its quarters.
  if exists (select 1 from market.metric where code in ('net_interest_income', 'noninterest_income')
                and not is_flow) then
    raise exception 'both lines are flows, or the trailing year takes the newest quarter for them';
  end if;
  raise notice 'ok  a bank''s two lines are read, derived and summed over a year';
end $$;

rollback;
