-- THE LIST OF UNMAPPED BUSINESS LINES READS THE FUND HOLDINGS ONCE (migration 20261227170000).
--
-- It looked each company's fund weight up again for every business line, which took over a minute
-- on production and failed the dashboard panel at its limit. On a fixture either form takes
-- milliseconds, so the scans are counted and not the time.

\set ON_ERROR_STOP on

begin;

insert into market.security_type (code, name) values ('equity','Equity'), ('etf','ETF') on conflict do nothing;
insert into market.countries (iso2, name, flag, drillable) values ('ZQ','Curationland','ZQ',false)
  on conflict (iso2) do nothing;
insert into market.data_source (code, name, priority) values ('sec-nport','SEC N-PORT',100)
  on conflict (code) do nothing;
insert into market.security (security_id, name, security_type_code, country_iso2)
select ('00000000-0000-0000-0000-0000122713' || lpad(n::text, 2, '0'))::uuid, 'B1227c ' || n, 'equity', 'ZQ'
  from generate_series(1, 40) n;
insert into market.security (security_id, name, security_type_code, country_iso2)
select ('00000000-0000-0000-0000-0000122714' || lpad(n::text, 2, '0'))::uuid, 'B1227c Fund ' || n, 'etf', 'ZQ'
  from generate_series(1, 2) n;

-- Every company states `Shared`; company 1 alone states `Alone`, and `Mapped` is not on the list.
insert into market.segment_concept (code, name) values ('t1227c','Mapped') on conflict do nothing;
insert into market.security_segment_spine (security_id, axis, member_code, kind, revenue, revenue_share_pct, concept_code)
select security_id, 'srt:ProductOrServiceAxis', 'tc:SharedMember', 'product', 10, 10, null
  from market.security where name like 'B1227c _' or name like 'B1227c __'
union all select '00000000-0000-0000-0000-000012271301', 'srt:ProductOrServiceAxis', 'tc:AloneMember', 'product', 90, 90, null
union all select '00000000-0000-0000-0000-000012271302', 'srt:ProductOrServiceAxis', 'tc:MappedMember', 'product', 90, 90, 't1227c';

-- Company 1 is held by both funds, company 2 by one with more.
insert into market.fund_holding (fund_id, security_id, as_of, weight, market_value, source_code) values
  ('00000000-0000-0000-0000-000012271401','00000000-0000-0000-0000-000012271301',date '2026-09-30',2,20,'sec-nport'),
  ('00000000-0000-0000-0000-000012271402','00000000-0000-0000-0000-000012271301',date '2026-09-30',3,30,'sec-nport'),
  ('00000000-0000-0000-0000-000012271401','00000000-0000-0000-0000-000012271302',date '2026-09-30',7,70,'sec-nport'),
  -- An older report's weight is not the fund's weight now.
  ('00000000-0000-0000-0000-000012271401','00000000-0000-0000-0000-000012271303',date '2026-06-30',99,990,'sec-nport');

do $$
declare
  plan json;
  scans bigint;
  got text;
begin
  select string_agg(member_code || ' ' || best_weight || ' ' || securities, ', ' order by member_code)
    into got from market.pending_segment_alias where member_code like 'tc:%';
  if got is distinct from 'tc:AloneMember 3 1, tc:SharedMember 7 40' then
    raise exception 'each line must carry its companies'' largest fund weight, got %', got;
  end if;

  execute 'explain (analyze, format json) select * from market.pending_segment_alias' into plan;
  select sum((node ->> 'Actual Loops')::bigint) into scans
    from jsonb_path_query(plan::jsonb, 'strict $.** ? (exists(@."Relation Name"))') node
   where node ->> 'Relation Name' = 'fund_holding';
  if scans is null then
    raise exception 'the plan reads no holdings: the walk found nothing, so it proves nothing';
  end if;
  -- The current holdings read the table for each fund's newest report and again for its rows.
  if scans > 4 then
    raise exception 'the holdings must be read once and not once a line: % scans', scans;
  end if;
  raise notice 'ok  the curation list reads the holdings once (% scans)', scans;
end $$;

rollback;
