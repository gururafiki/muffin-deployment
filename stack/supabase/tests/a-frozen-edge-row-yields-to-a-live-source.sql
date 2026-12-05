-- A FROZEN EDGE ROW YIELDS TO A LIVE SOURCE, AND KEEPS WHAT NOTHING ELSE STATES.
--
-- Decided by the user on 2026-12-05: `sec` (openbb's SEC statements, frozen since Phase 5) ranks
-- below every other source. Measured that day in a rolled-back run on production:
--   - SMFG's revenue moves from -1.82 T / -2.30 T yen to Yahoo's 4.43 T / 5.07 T;
--   - 11,348 metric values in 1,127 companies move from `sec` to Yahoo;
--   - BlackRock's 2008-2021, which no other source states, stays.
--
-- The rank alone does not move a metric. `derive_security_metrics` keeps an existing row unless the
-- new one ranks at least as high, and a Yahoo statement that lost its key to `sec` is never derived
-- again. So migration 20261205100000 re-queues it. This test rebuilds the state before that
-- migration (`sec` at 250, both derived), applies the real file with `\i`, and derives again.
--
-- The fixture makes the rules disagree:
--   - key 1: `sec` and Yahoo state different revenue; only the re-queue moves it to Yahoo;
--   - key 2: `sec` alone; any rule that clears frozen rows loses it;
--   - key 3: a live SEC filing (`sec-xbrl`) holds the period, and `sec` holds a metric the filing
--     does not state. The filing already outranked `sec`, so the re-queue must leave it alone.

\set ON_ERROR_STOP on

begin;

insert into market.security_type (code, name) values ('equity','Equity') on conflict do nothing;
insert into market.currency (code, name) values ('USD','US Dollar') on conflict (code) do nothing;
insert into market.data_source (code, name, priority) values
  ('yfinance','yfinance',100), ('sec','SEC',250), ('sec-xbrl','SEC company facts',275)
on conflict (code) do nothing;
insert into market.countries (iso2, name, flag, drillable) values ('ZF','Frozenland','ZF',false)
  on conflict (iso2) do nothing;
insert into market.security (security_id, name, security_type_code, country_iso2) values
  ('00000000-0000-0000-0000-000000012051', 'T1205 Frozen', 'equity', 'ZF')
on conflict (security_id) do nothing;

-- The state before the migration: `sec` at the rank it held until 2026-12-05.
update market.data_source set priority = 250 where code = 'sec';

do $$
begin
  if not exists (select 1 from market.metric_source_field
                  where metric_code = 'revenue' and source_code = 'sec' and statement = 'income' and field = 'total_revenue')
     or not exists (select 1 from market.metric_source_field
                  where metric_code = 'revenue' and source_code = 'yfinance' and statement = 'income' and field = 'total_revenue') then
    raise exception 'the fixture needs the sec and yfinance spellings of revenue (total_revenue)';
  end if;
end $$;

insert into market.security_statement
  (security_id, statement, period_ending, period_type, currency, data, source_code, as_of)
values
  -- key 1: contested by Yahoo
  ('00000000-0000-0000-0000-000000012051', 'income', date '2024-03-31', 'annual', 'USD',
   '{"total_revenue": -2301}'::jsonb, 'sec', now() - interval '3 days'),
  ('00000000-0000-0000-0000-000000012051', 'income', date '2024-03-31', 'annual', 'USD',
   '{"total_revenue": 5066}'::jsonb, 'yfinance', now() - interval '2 days'),
  -- key 2: held by `sec` alone
  ('00000000-0000-0000-0000-000000012051', 'income', date '2012-03-31', 'annual', 'USD',
   '{"total_revenue": 900}'::jsonb, 'sec', now() - interval '3 days'),
  -- key 3: `sec` states net income for a period a live filing also holds
  ('00000000-0000-0000-0000-000000012051', 'income', date '2023-03-31', 'annual', 'USD',
   '{"net_income": 77}'::jsonb, 'sec', now() - interval '3 days');

select market.derive_security_metrics(null);

-- key 3: the live filing's own statement, derived and settled.
insert into market.security_metric
  (security_id, metric_code, period_type, as_of, value, currency_code, source_code)
values ('00000000-0000-0000-0000-000000012051', 'revenue', 'annual', date '2023-03-31', 4433, 'USD', 'sec-xbrl');
insert into market.security_statement
  (security_id, statement, period_ending, period_type, currency, data, source_code, as_of, derived_at)
values ('00000000-0000-0000-0000-000000012051', 'income', date '2023-03-31', 'annual', 'USD',
        '{"Revenues": 4433}'::jsonb, 'sec-xbrl', now() - interval '2 days', now());

do $$
declare src text;
begin
  -- Before the migration `sec` held key 1, which is the state the migration repairs.
  select source_code into src from market.security_metric
   where security_id = '00000000-0000-0000-0000-000000012051' and metric_code = 'revenue'
     and period_type = 'annual' and as_of = date '2024-03-31';
  if src is distinct from 'sec' then
    raise exception 'the fixture did not reproduce the state before the migration: key 1 is held by %, not sec', src;
  end if;
end $$;

\i stack/supabase/migrations/20261205100000_a_frozen_edge_statement_ranks_below_every_live_source.sql

do $$
declare n integer;
begin
  -- The live filing's statement was not re-queued: it already outranked `sec`.
  if not exists (select 1 from market.security_metric
                  where security_id = '00000000-0000-0000-0000-000000012051' and metric_code = 'net_income'
                    and as_of = date '2023-03-31' and source_code = 'sec') then
    raise exception 'the fixture did not give key 3 a sec metric, so the next assertion would prove nothing';
  end if;
  select count(*) into n from market.security_statement
   where security_id = '00000000-0000-0000-0000-000000012051' and source_code = 'sec-xbrl' and derived_at is null;
  if n <> 0 then
    raise exception 'the migration re-queued a statement whose source already outranked sec';
  end if;
end $$;

select market.derive_security_metrics(null);

do $$
declare v numeric; src text;
begin
  select value, source_code into v, src from market.security_metric
   where security_id = '00000000-0000-0000-0000-000000012051' and metric_code = 'revenue'
     and period_type = 'annual' and as_of = date '2024-03-31';
  if (v, src) is distinct from (5066::numeric, 'yfinance') then
    raise exception 'a period Yahoo states still serves the frozen sec figure (% from %) — the rank moved, the derived metric did not', v, src;
  end if;

  select value, source_code into v, src from market.security_metric
   where security_id = '00000000-0000-0000-0000-000000012051' and metric_code = 'revenue'
     and period_type = 'annual' and as_of = date '2012-03-31';
  if (v, src) is distinct from (900::numeric, 'sec') then
    raise exception 'a period only the frozen sec rows state was lost or changed (% from %) — nothing replaces it, so it must stay', v, src;
  end if;

  select value, source_code into v, src from market.security_metric
   where security_id = '00000000-0000-0000-0000-000000012051' and metric_code = 'revenue'
     and period_type = 'annual' and as_of = date '2023-03-31';
  if (v, src) is distinct from (4433::numeric, 'sec-xbrl') then
    raise exception 'the live filing''s metric changed (% from %)', v, src;
  end if;

  if (select count(*) from market.security_statement
       where security_id = '00000000-0000-0000-0000-000000012051' and source_code = 'sec') <> 3 then
    raise exception 'a frozen sec statement was deleted — the rank change must not remove a row';
  end if;
end $$;

rollback;

\echo 'ok: a frozen edge row yields to a live source and keeps what nothing else states'
