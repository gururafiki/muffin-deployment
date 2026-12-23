-- A SECURITIES FIRM'S BUSINESS LINES ARE SERVED, AND THEIR EXPENDITURE IS KEPT BESIDE THEM
-- (migration 20261223120000).
--
-- The CNINFO reader writes a broker's split on `cninfo:分业务` and its 营业支出 as
-- `operating_expenses`. The serving view drops an axis with no `segment_axis` row, and the foreign
-- key refuses a metric with no `metric` row, so both must exist. The split is served as revenue;
-- the expenditure is written at partition 0 with no target, as a second revenue line is, so it
-- reaches "More from the filing" and is never the cost of revenue.

\set ON_ERROR_STOP on

begin;

-- THE TEST RUNS THE MIGRATION ITSELF from the state before it, with \i.
delete from market.segment_axis where axis = 'cninfo:分业务';
delete from market.metric where code = 'operating_expenses';

\i stack/supabase/migrations/20261223120000_a_securities_firm_s_business_lines_and_their_expenditure.sql

insert into market.security_type (code, name) values ('equity','Equity') on conflict do nothing;
insert into market.countries (iso2, name, flag, drillable) values ('ZS','Segmentland','ZS',false)
  on conflict (iso2) do nothing;
insert into market.currency (code) values ('CNY') on conflict do nothing;
insert into market.data_source (code, name, priority) values ('cninfo','CNINFO',100)
  on conflict (code) do nothing;
insert into market.security (security_id, name, security_type_code, country_iso2) values
  ('00000000-0000-0000-0000-000020122301','B1223 Securities Co','equity','ZS')
on conflict do nothing;

insert into market.security_segment
  (security_id, axis, member_code, metric_code, period_type, period_ending, value,
   currency_code, partition_id, source_code, accession_number, reconciled_to) values
  ('00000000-0000-0000-0000-000020122301','cninfo:分业务','cninfo:B1223财富管理业务','revenue','annual',date '2024-12-31',70,'CNY',1,'cninfo','B-2024',100),
  ('00000000-0000-0000-0000-000020122301','cninfo:分业务','cninfo:B1223投资银行业务','revenue','annual',date '2024-12-31',30,'CNY',1,'cninfo','B-2024',100),
  ('00000000-0000-0000-0000-000020122301','cninfo:分业务','cninfo:B1223财富管理业务','operating_expenses','annual',date '2024-12-31',40,'CNY',0,'cninfo','B-2024',null),
  ('00000000-0000-0000-0000-000020122301','cninfo:分业务','cninfo:B1223投资银行业务','operating_expenses','annual',date '2024-12-31',25,'CNY',0,'cninfo','B-2024',null)
on conflict do nothing;

refresh materialized view market.security_segment_spine;

do $$
declare
  got text;
begin
  select string_agg(member_code || '=' || revenue || '/' || revenue_share_pct, ',' order by member_code)
    into got from market.security_segment_current
   where security_id = '00000000-0000-0000-0000-000020122301';
  if got is distinct from 'cninfo:B1223投资银行业务=30/30.00,cninfo:B1223财富管理业务=70/70.00' then
    raise exception 'a securities firm''s business lines must be served as its split, got %', got;
  end if;

  select string_agg(member_code || '=' || value, ',' order by member_code)
    into got from market.security_segment_other
   where security_id = '00000000-0000-0000-0000-000020122301'
     and metric_code = 'operating_expenses';
  if got is distinct from 'cninfo:B1223投资银行业务=25,cninfo:B1223财富管理业务=40' then
    raise exception 'a securities firm''s expenditure must be shown in More from the filing, got %', got;
  end if;

  if exists (select 1 from market.security_segment_current
              where security_id = '00000000-0000-0000-0000-000020122301'
                and cost_of_revenue is not null) then
    raise exception 'a securities firm''s expenditure was served as cost of revenue';
  end if;
end $$;

rollback;
