-- A LINE A STATEMENT DROPS IS WITHDRAWN, and another source's figure takes its place.
--
-- D1's filing (DART, over Yahoo) stated revenue 1,000, borrowings 60 and 40, and assets 9,000 for the
-- year. Yahoo states revenue 1,010 and long-term debt 55 for the same day. The filing is then read again
-- without its revenue and its long-term debt.
--   Right: Yahoo's 1,010 and 55, a total debt of 95 (Yahoo's 55 and the filing's 40), assets as filed.
-- The candidate rules disagree:
--   - nothing withdrawn (the old rule): 1,000, 60 and a total of 100;
--   - withdrawn and Yahoo not asked again: no revenue, no long-term debt;
--   - the total left as it was: 100.
-- D2's year is Yahoo's alone, and the filing states another day. Nothing of it moves.
-- D3: Yahoo's statement drops a line the filing states. The filing's figure stays.
-- D4: the filing drops its long-term debt and nobody else states one. The total worked out from it goes.
-- D5: a figure served since before the trigger, which its statement does not state and nobody else does.
--     Its statement is read again with another line changed: the figure stays. A sweep would take it, and
--     1,278 of production's figures with it, most of them right.
-- D6: the filing drops a line whose served figure is Yahoo's. Nothing of Yahoo's moves, nor what was
--     worked out from it.

\set ON_ERROR_STOP on

begin;

insert into market.security_type (code, name) values ('equity','Equity') on conflict do nothing;
insert into market.data_source (code, name, priority) values
  ('yfinance','yfinance',100), ('dart','DART',250), ('derived','derived',50) on conflict (code) do nothing;
insert into market.currency (code, name) values ('KRW','Won') on conflict (code) do nothing;
insert into market.countries (iso2, name, flag, drillable) values ('ZW','Dropland','ZW',false)
  on conflict (iso2) do nothing;
insert into market.metric_source_field (metric_code, source_code, statement, field) values
  ('revenue','dart','income','revenue'), ('total_assets','dart','balance','total_assets'),
  ('long_term_debt','dart','balance','long_term_debt'), ('short_term_debt','dart','balance','short_term_debt')
on conflict do nothing;
insert into market.security (security_id, name, security_type_code, country_iso2) values
  ('00000000-0000-0000-0000-000000040001', 'D1 A line dropped', 'equity', 'ZW'),
  ('00000000-0000-0000-0000-000000040002', 'D2 Nothing dropped', 'equity', 'ZW'),
  ('00000000-0000-0000-0000-000000040003', 'D3 The lower source drops it', 'equity', 'ZW'),
  ('00000000-0000-0000-0000-000000040004', 'D4 Dropped, and nobody else states it', 'equity', 'ZW'),
  ('00000000-0000-0000-0000-000000040005', 'D5 Never stated, and nobody else states it', 'equity', 'ZW'),
  ('00000000-0000-0000-0000-000000040006', 'D6 Dropped, and not what is served', 'equity', 'ZW');

insert into market.security_statement
  (security_id, statement, period_ending, period_type, currency, data, source_code, as_of) values
  ('00000000-0000-0000-0000-000000040001','income',date '2025-12-31','annual','KRW',
   '{"revenue": 1000}','dart', timestamptz '2026-03-20'),
  ('00000000-0000-0000-0000-000000040001','balance',date '2025-12-31','annual','KRW',
   '{"total_assets": 9000, "long_term_debt": 60, "short_term_debt": 40}','dart', timestamptz '2026-03-20'),
  ('00000000-0000-0000-0000-000000040001','income',date '2025-12-31','annual','KRW',
   '{"total_revenue": 1010}','yfinance', timestamptz '2026-03-01'),
  ('00000000-0000-0000-0000-000000040001','balance',date '2025-12-31','annual','KRW',
   '{"total_assets": 9001, "long_term_debt": 55}','yfinance', timestamptz '2026-03-01'),
  ('00000000-0000-0000-0000-000000040002','income',date '2025-12-31','annual','KRW',
   '{"total_revenue": 500}','yfinance', timestamptz '2026-03-01'),
  ('00000000-0000-0000-0000-000000040002','income',date '2024-12-31','annual','KRW',
   '{"revenue": 400}','dart', timestamptz '2026-03-20'),
  ('00000000-0000-0000-0000-000000040003','income',date '2025-12-31','annual','KRW',
   '{"revenue": 700}','dart', timestamptz '2026-03-20'),
  ('00000000-0000-0000-0000-000000040003','income',date '2025-12-31','annual','KRW',
   '{"total_revenue": 710, "gross_profit": 70}','yfinance', timestamptz '2026-03-01'),
  ('00000000-0000-0000-0000-000000040004','balance',date '2025-12-31','annual','KRW',
   '{"total_assets": 5000, "long_term_debt": 30}','dart', timestamptz '2026-03-20'),
  ('00000000-0000-0000-0000-000000040005','balance',date '2025-12-31','annual','KRW',
   '{"total_assets": 6000}','dart', timestamptz '2026-03-20'),
  ('00000000-0000-0000-0000-000000040006','balance',date '2025-12-31','annual','KRW',
   '{"long_term_debt": 80, "current_debt": 20}','yfinance', timestamptz '2026-03-01');

create function pg_temp.drain() returns void language plpgsql as $$
begin
  for i in 1..10 loop
    exit when not exists (select 1 from market.security_statement
                           where derived_at is null and security_id::text like '%04000_');
    perform market.derive_security_metrics(1000);
  end loop;
  if exists (select 1 from market.security_statement
              where derived_at is null and security_id::text like '%04000_') then
    raise exception 'the queue does not drain: a withdrawn line asks its statements again for ever';
  end if;
end $$;
create function pg_temp.held(p_company int) returns text language sql as $$
  select string_agg(metric_code || ' ' || trim_scale(value) || ' ' || source_code, ', ' order by metric_code, as_of)
    from market.security_metric where security_id = ('00000000-0000-0000-0000-00000004000' || p_company)::uuid
$$;

do $$
declare v text;
begin
  perform pg_temp.drain();
  v := pg_temp.held(1);
  if v is distinct from 'long_term_debt 60 dart, revenue 1000 dart, short_term_debt 40 dart, '
                     || 'total_assets 9000 dart, total_debt 100 derived' then
    raise exception 'the fixture before the re-read holds [%]', v;
  end if;
  insert into market.ttm_derivation (security_id, derived_at)
  values ('00000000-0000-0000-0000-000000040001', now()), ('00000000-0000-0000-0000-000000040006', now())
    on conflict do nothing;
  insert into market.security_metric
    (security_id, metric_code, period_type, as_of, value, currency_code, source_code, fetched_at)
  values ('00000000-0000-0000-0000-000000040005', 'long_term_debt', 'annual', date '2025-12-31', 77, 'KRW', 'dart', now());
  insert into market.security_statement
    (security_id, statement, period_ending, period_type, currency, data, source_code, as_of, derived_at)
  values ('00000000-0000-0000-0000-000000040006','balance',date '2025-12-31','annual','KRW',
          '{"total_assets": 900, "long_term_debt": 81}','dart', timestamptz '2026-03-20', now());

  update market.security_statement
     set data = case statement when 'income' then '{}'::jsonb
                               else '{"total_assets": 9000, "short_term_debt": 40}'::jsonb end
   where security_id = '00000000-0000-0000-0000-000000040001' and source_code = 'dart';
  update market.security_statement set data = '{"gross_profit": 70}'
   where security_id = '00000000-0000-0000-0000-000000040003' and source_code = 'yfinance';
  update market.security_statement set data = '{"total_assets": 5000}'
   where security_id = '00000000-0000-0000-0000-000000040004';
  update market.security_statement set data = '{"total_assets": 6001}'
   where security_id = '00000000-0000-0000-0000-000000040005';
  v := pg_temp.held(6);
  update market.security_statement set data = '{"total_assets": 900}'
   where security_id = '00000000-0000-0000-0000-000000040006' and source_code = 'dart';
  if pg_temp.held(6) is distinct from v
     or not exists (select 1 from market.ttm_derivation where security_id = '00000000-0000-0000-0000-000000040006') then
    raise exception 'D6 held [%] and now holds [%]: the line dropped was not the figure served', v, pg_temp.held(6);
  end if;
  -- Before anything is worked out again, only what was dropped is missing: the app reads meanwhile.
  v := pg_temp.held(1);
  if v is distinct from 'short_term_debt 40 dart, total_assets 9000 dart' then
    raise exception 'D1 right after the re-read holds [%]: a line still stated must stay served', v;
  end if;
  perform pg_temp.drain();

  v := pg_temp.held(1);
  if v is distinct from 'long_term_debt 55 yfinance, revenue 1010 yfinance, short_term_debt 40 dart, '
                     || 'total_assets 9000 dart, total_debt 95 derived' then
    raise exception 'D1 after the re-read holds [%]: a line its statement dropped must go, and Yahoo''s take its place', v;
  end if;
  if exists (select 1 from market.ttm_derivation where security_id = '00000000-0000-0000-0000-000000040001') then
    raise exception 'D1''s trailing figures are not worked out again';
  end if;
  v := pg_temp.held(2);
  if v is distinct from 'revenue 400 dart, revenue 500 yfinance' then
    raise exception 'D2 holds [%]: nothing of it was dropped', v;
  end if;
  v := pg_temp.held(3);
  if v is distinct from 'gross_profit 70 yfinance, revenue 700 dart' then
    raise exception 'D3 holds [%]: Yahoo dropping a line must not withdraw the filing''s', v;
  end if;
  v := pg_temp.held(4);
  if v is distinct from 'total_assets 5000 dart' then
    raise exception 'D4 holds [%]: the total worked out from a dropped line must go with it', v;
  end if;
  v := pg_temp.held(5);
  if v is distinct from 'long_term_debt 77 dart, total_assets 6001 dart, total_debt 77 derived' then
    raise exception 'D5 holds [%]: a figure nobody else states is not taken by a re-read that never stated it', v;
  end if;
end $$;

\echo 'ok: a line a statement drops is withdrawn'

rollback;
