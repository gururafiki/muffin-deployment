-- The business-lines table is updated for the companies whose figures changed.
--
-- WHY. `security_segment_spine` holds every company's newest business lines, for the readers that
-- need all of them at once: the coverage samples, the industry classification, the curation queue
-- and the Business lines dashboard. (A stock page reads its one company straight from
-- `security_segment_current`.) As a materialized view it was rebuilt whole every hour. That took
-- 7.5 s in September, 118 s on average and 458 s at worst in the last week of December, of 600 s
-- allowed, and grew with every report read. In a quiet hour 70 of 10,853 companies change. Updating
-- 50 took 0.7 s on production, and 500 took 6.6 s (2026-12-27; the user's decision).
--
-- WHAT.
--   * The materialized view becomes a table with the same name and columns.
--   * `segment_spine_due` names the companies to update. Triggers fill it from every statement that
--     changes a segment figure, a member's mapping or a member's label, so a filing read again,
--     a figure withdrawn and rows copied to another listing are all covered, with no clock.
--   * `update_segment_spine` takes some of them and writes only the rows that differ.
--   * `rebuild_segment_spine` computes every company, writes what differs, and counts the companies
--     that nothing had named: what an hourly update would have missed. It runs once a day.
--
-- The hourly pg_cron job runs the rebuild until muffin-ingest's `serving` lane takes both over.

-- ── 1. the view becomes a table ───────────────────────────────────────────────────────────────

do $$
declare
  r record;
begin
  if (select relkind from pg_class where oid = to_regclass('market.security_segment_spine')) <> 'm' then
    raise notice 'security_segment_spine is already a table';
    return;
  end if;

  -- THE FOUR READERS ARE REBUILT FROM THEIR OWN DEFINITIONS AND GRANTS. Dropping the materialized
  -- view takes them with it, and a view that comes back without its ACL is unreadable to the app
  -- while looking right to a superuser.
  create temp table saved_reader on commit drop as
  select c.relname as name, pg_get_viewdef(c.oid) as def, c.relacl as acl
    from pg_class c
   where c.relkind = 'v'
     and c.oid in (select w.ev_class
                     from pg_depend d
                     join pg_rewrite w on w.oid = d.objid and d.classid = 'pg_rewrite'::regclass
                    where d.refobjid = 'market.security_segment_spine'::regclass
                      and w.ev_class <> 'market.security_segment_spine'::regclass);

  create temp table saved_spine on commit drop as select * from market.security_segment_spine;
  drop materialized view market.security_segment_spine cascade;

  create table market.security_segment_spine (
    -- A merged or deleted security takes its lines with it.
    security_id                  uuid not null references market.security (security_id) on delete cascade,
    axis                         text not null,
    kind                         text,
    member_code                  text not null,
    concept_code                 text,
    concept_name                 text,
    revenue                      numeric,
    operating_income             numeric,
    capital_expenditure          numeric,
    depreciation                 numeric,
    cost_of_revenue              numeric,
    total_assets                 numeric,
    operating_margin_pct         numeric,
    gross_margin_pct             numeric,
    capex_to_depreciation        numeric,
    return_on_segment_assets_pct numeric,
    revenue_share_pct            numeric,
    currency_code                text,
    period_ending                date,
    accession_number             text,
    reconciled_to                numeric,
    country_iso2                 text,
    member_label                 text,
    long_lived_assets            numeric,
    goodwill                     numeric,
    primary key (security_id, axis, member_code)
  );
  -- A security deleted since the last rebuild still has its lines in the old copy.
  insert into market.security_segment_spine
  select o.* from saved_spine o join market.security s on s.security_id = o.security_id;

  for r in select * from saved_reader loop
    execute format('create view market.%I as %s', r.name, r.def);
  end loop;
  for r in select s.name, a.grantee, a.privilege_type
             from saved_reader s, lateral aclexplode(s.acl) a loop
    execute format('grant %s on market.%I to %s', r.privilege_type, r.name,
                   case when r.grantee = 0 then 'public'
                        else quote_ident((select rolname from pg_roles where oid = r.grantee)) end);
  end loop;
end $$;

create index if not exists security_segment_spine_concept_idx
  on market.security_segment_spine (concept_code) where concept_code is not null;
create index if not exists security_segment_spine_kind_idx on market.security_segment_spine (kind);
-- The mapping triggers below look companies up by member.
create index if not exists security_segment_spine_member_idx
  on market.security_segment_spine (member_code);

comment on table market.security_segment_spine is
  'Every company''s newest business lines, as security_segment_current serves them one company at a time. Kept by update_segment_spine (hourly, the companies in segment_spine_due) and rebuild_segment_spine (daily, all of them).';

-- READ BY EVERYONE, WRITTEN BY ITS TWO FUNCTIONS ALONE.
alter table market.security_segment_spine enable row level security;
drop policy if exists security_segment_spine_public_read on market.security_segment_spine;
create policy security_segment_spine_public_read on market.security_segment_spine
  for select using (true);
revoke all on market.security_segment_spine from public, anon, authenticated, ingest_rw, metrics_ro;
grant select on market.security_segment_spine to anon, authenticated, ingest_rw, metrics_ro;
grant all on market.security_segment_spine to service_role;

-- ── 2. which companies changed ────────────────────────────────────────────────────────────────

create table if not exists market.segment_spine_due (
  -- NO FOREIGN KEY. Deleting a security cascades to its figures, and that statement's trigger names
  -- a company that is gone; updating it then writes nothing.
  security_id uuid primary key,
  changed_at  timestamptz not null default now()
);
comment on table market.segment_spine_due is
  'Companies whose business lines changed since security_segment_spine was last updated for them. Filled by triggers, emptied by update_segment_spine.';
alter table market.segment_spine_due enable row level security;
revoke all on market.segment_spine_due from public, anon, authenticated, ingest_rw, metrics_ro;
grant select on market.segment_spine_due to ingest_rw, metrics_ro;
grant all on market.segment_spine_due to service_role;

create or replace function market.segment_figures_changed() returns trigger
 language plpgsql security definer set search_path to 'market', 'pg_catalog'
as $function$
begin
  -- DO UPDATE, NOT DO NOTHING. `do nothing` takes no lock on a row already there, so an update
  -- running meanwhile could take the company, read its figures from before this transaction commits,
  -- and leave it named by nobody. The row lock makes that update skip the company until then.
  -- IN ORDER, so two writers naming the same companies wait for each other rather than deadlock.
  if tg_op = 'UPDATE' then
    -- A figure moved to another listing changes both.
    insert into market.segment_spine_due as d (security_id, changed_at)
    select c.security_id, now() from (select security_id from changed union select security_id from replaced) c
     order by 1
    on conflict (security_id) do update set changed_at = excluded.changed_at;
  else
    insert into market.segment_spine_due as d (security_id, changed_at)
    select distinct c.security_id, now() from changed c order by 1
    on conflict (security_id) do update set changed_at = excluded.changed_at;
  end if;
  return null;
end;
$function$;

create or replace function market.segment_member_changed() returns trigger
 language plpgsql security definer set search_path to 'market', 'pg_catalog'
as $function$
begin
  insert into market.segment_spine_due as d (security_id, changed_at)
  select distinct s.security_id, now()
    from changed c join market.security_segment_spine s on s.member_code = c.member_code
   order by 1
  on conflict (security_id) do update set changed_at = excluded.changed_at;
  return null;
end;
$function$;

revoke all on function market.segment_figures_changed(), market.segment_member_changed() from public;

-- ONE TRIGGER PER EVENT: a trigger with a transition table may name only one. An upsert fires both
-- the insert's and the update's, each with the rows it was.
do $$
declare
  t record;
begin
  for t in
    select * from (values
      ('security_segment', 'segment_figures_changed'),
      ('segment_alias',    'segment_member_changed'),
      ('segment_member',   'segment_member_changed')) v (tab, fn)
  loop
    execute format('drop trigger if exists spine_due_insert on market.%I', t.tab);
    execute format('drop trigger if exists spine_due_update on market.%I', t.tab);
    execute format('drop trigger if exists spine_due_delete on market.%I', t.tab);
    execute format('create trigger spine_due_insert after insert on market.%I referencing new table as changed for each statement execute function market.%I()', t.tab, t.fn);
    execute format('create trigger spine_due_update after update on market.%I referencing new table as changed old table as replaced for each statement execute function market.%I()', t.tab, t.fn);
    execute format('create trigger spine_due_delete after delete on market.%I referencing old table as changed for each statement execute function market.%I()', t.tab, t.fn);
  end loop;
end $$;

-- ── 3. the update and the rebuild ─────────────────────────────────────────────────────────────

-- WHAT DIFFERS IS WRITTEN AND NOTHING ELSE: a filing read again usually states what it stated
-- before. `p_companies` null means every company. Returns the rows changed and whose they were.
create or replace function market.write_segment_spine(p_companies uuid[])
 returns table (rows_changed integer, companies uuid[])
 language plpgsql security definer set search_path to 'market', 'pg_catalog'
 -- The whole view hashes more than the container's shared memory holds for parallel workers.
 set max_parallel_workers_per_gather to '0'
as $function$
begin
  -- DYNAMIC, so each call is planned for the companies it names: `= any(array)` as a known value
  -- reaches below the view's windows, and a plan kept for every value would read all of them.
  return query execute $q$
    with fresh as materialized (
      select
        c.security_id, c.axis, c.kind, c.member_code, c.concept_code, c.concept_name, c.revenue,
        c.operating_income, c.capital_expenditure, c.depreciation, c.cost_of_revenue,
        c.total_assets, c.operating_margin_pct, c.gross_margin_pct, c.capex_to_depreciation,
        c.return_on_segment_assets_pct, c.revenue_share_pct, c.currency_code, c.period_ending,
        c.accession_number, c.reconciled_to, c.country_iso2, c.member_label,
        c.long_lived_assets, c.goodwill
        from market.security_segment_current c
       $q$ || case when p_companies is null then '' else 'where c.security_id = any ($1)' end || $q$
    ), gone as (
      delete from market.security_segment_spine s
       where $q$ || case when p_companies is null then '' else 's.security_id = any ($1) and ' end || $q$
             not exists (select 1 from fresh f
                          where f.security_id = s.security_id and f.axis = s.axis
                            and f.member_code = s.member_code)
      returning s.security_id
    ), put as (
      insert into market.security_segment_spine as s (
        security_id, axis, kind, member_code, concept_code, concept_name, revenue,
        operating_income, capital_expenditure, depreciation, cost_of_revenue, total_assets,
        operating_margin_pct, gross_margin_pct, capex_to_depreciation,
        return_on_segment_assets_pct, revenue_share_pct, currency_code, period_ending,
        accession_number, reconciled_to, country_iso2, member_label, long_lived_assets, goodwill)
      select
        f.security_id, f.axis, f.kind, f.member_code, f.concept_code, f.concept_name, f.revenue,
        f.operating_income, f.capital_expenditure, f.depreciation, f.cost_of_revenue,
        f.total_assets, f.operating_margin_pct, f.gross_margin_pct, f.capex_to_depreciation,
        f.return_on_segment_assets_pct, f.revenue_share_pct, f.currency_code, f.period_ending,
        f.accession_number, f.reconciled_to, f.country_iso2, f.member_label,
        f.long_lived_assets, f.goodwill
        from fresh f
      on conflict (security_id, axis, member_code) do update set
        kind = excluded.kind, concept_code = excluded.concept_code,
        concept_name = excluded.concept_name, revenue = excluded.revenue,
        operating_income = excluded.operating_income,
        capital_expenditure = excluded.capital_expenditure,
        depreciation = excluded.depreciation, cost_of_revenue = excluded.cost_of_revenue,
        total_assets = excluded.total_assets,
        operating_margin_pct = excluded.operating_margin_pct,
        gross_margin_pct = excluded.gross_margin_pct,
        capex_to_depreciation = excluded.capex_to_depreciation,
        return_on_segment_assets_pct = excluded.return_on_segment_assets_pct,
        revenue_share_pct = excluded.revenue_share_pct, currency_code = excluded.currency_code,
        period_ending = excluded.period_ending, accession_number = excluded.accession_number,
        reconciled_to = excluded.reconciled_to, country_iso2 = excluded.country_iso2,
        member_label = excluded.member_label, long_lived_assets = excluded.long_lived_assets,
        goodwill = excluded.goodwill
      where (
        s.kind, s.concept_code, s.concept_name, s.revenue, s.operating_income,
        s.capital_expenditure, s.depreciation, s.cost_of_revenue, s.total_assets,
        s.operating_margin_pct, s.gross_margin_pct, s.capex_to_depreciation,
        s.return_on_segment_assets_pct, s.revenue_share_pct, s.currency_code, s.period_ending,
        s.accession_number, s.reconciled_to, s.country_iso2, s.member_label,
        s.long_lived_assets, s.goodwill)
        is distinct from (
        excluded.kind, excluded.concept_code, excluded.concept_name, excluded.revenue,
        excluded.operating_income, excluded.capital_expenditure, excluded.depreciation,
        excluded.cost_of_revenue, excluded.total_assets, excluded.operating_margin_pct,
        excluded.gross_margin_pct, excluded.capex_to_depreciation,
        excluded.return_on_segment_assets_pct, excluded.revenue_share_pct,
        excluded.currency_code, excluded.period_ending, excluded.accession_number,
        excluded.reconciled_to, excluded.country_iso2, excluded.member_label,
        excluded.long_lived_assets, excluded.goodwill)
      returning s.security_id
    ), touched as (select security_id from gone union all select security_id from put)
    select count(*)::integer, coalesce(array_agg(distinct security_id), '{}') from touched
  $q$ using p_companies;
end;
$function$;

create or replace function market.update_segment_spine(p_companies integer default 200)
 returns table (companies integer, rows_changed integer, remaining integer)
 language plpgsql security definer set search_path to 'market', 'pg_catalog'
as $function$
declare
  t0    timestamptz := clock_timestamp();
  t1    timestamptz;
  taken uuid[];
  n     integer := 0;
begin
  -- SKIP LOCKED: a company whose writer has not committed is left for the next call.
  with next as (
    select d.security_id from market.segment_spine_due d
     order by d.changed_at, d.security_id limit p_companies for update skip locked
  ), gone as (
    delete from market.segment_spine_due d using next where d.security_id = next.security_id
    returning d.security_id
  )
  select array_agg(gone.security_id) into taken from gone;

  -- A NEW STATEMENT, SO IT SEES WHAT THE WRITERS OF THESE COMPANIES COMMITTED before their locks
  -- were released to the one above.
  if taken is not null then
    select w.rows_changed into n from market.write_segment_spine(taken) w;
  end if;

  t1 := clock_timestamp();
  insert into market.universe_sample (sampled_at, metric, value)
  values (t1, 'segment_spine.duration_ms', (extract(epoch from t1 - t0) * 1000)::integer),
         (t1, 'segment_spine.rows', (select count(*) from market.security_segment_spine)),
         (t1, 'segment_spine.companies_updated', coalesce(cardinality(taken), 0))
  on conflict do nothing;
  return query select coalesce(cardinality(taken), 0), n,
                      (select count(*)::integer from market.segment_spine_due);
end;
$function$;

-- EVERY COMPANY, AND WHAT THE UPDATES MISSED. A company still waiting in `segment_spine_due` is
-- written too and not counted: it was named, and its turn had not come. It stays named, because its
-- figures may change again before this commits.
create or replace function market.rebuild_segment_spine()
 returns table (rows_changed integer, missed uuid[])
 language plpgsql security definer set search_path to 'market', 'pg_catalog'
as $function$
declare
  waiting uuid[];
begin
  select coalesce(array_agg(d.security_id), '{}') into waiting from market.segment_spine_due d;
  return query
  select w.rows_changed,
         array(select c from unnest(w.companies) c where c <> all (waiting)
                 and not exists (select 1 from market.segment_spine_due d where d.security_id = c)
                order by c)
    from market.write_segment_spine(null) w;
end;
$function$;

-- THE WORKER RUNS THEM; IT CANNOT WRITE THE TABLES THEMSELVES.
revoke all on function market.write_segment_spine(uuid[]) from public;
revoke all on function market.update_segment_spine(integer), market.rebuild_segment_spine()
  from public;
grant execute on function market.update_segment_spine(integer), market.rebuild_segment_spine()
  to ingest_rw, service_role;
-- The screener's table is refreshed by the same lane.
revoke all on function market.refresh_facets() from public;
grant execute on function market.refresh_facets() to ingest_rw, service_role;

drop function if exists market.refresh_segment_spine();

-- ── 4. two companies that are one ─────────────────────────────────────────────────────────────

-- EVERY TABLE THAT NAMES A COMPANY HAS A MERGE RULE. This one is left to itself: the figures that
-- move name the company that keeps them, and the other's lines go with it.
CREATE OR REPLACE FUNCTION market.security_merge_rules()
 RETURNS TABLE(table_name text, treatment text, keys text[])
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'market', 'pg_catalog'
AS $function$
  values
    ('security_statement',        'union', array['source_code', 'statement', 'period_ending', 'period_type']),
    ('security_metric',           'union', array['metric_code', 'period_type', 'as_of']),
    ('security_filer',            'union', array['source_code']),
    ('security_filing',           'union', array['accession_number']),
    ('security_segment',          'union', array['axis', 'member_code', 'parent_key', 'metric_code',
                                                 'period_type', 'period_ending', 'qualifiers']),
    ('security_former_name',      'union', array['name']),
    ('security_price_target',     'union', array['source_code', 'published_at', 'analyst_company']),
    ('security_eps_history',      'union', array['source_code', 'period_ending']),
    -- One source's classification is one statement: two sectors from one source is a question.
    ('security_taxonomy',         'union', array['source_code']),
    ('news_security',             'union', array['url']),
    ('segment_alias',             'union', array['member_code', 'concept_code']),
    ('identifier_probe',          'union', array['scheme', 'provider']),
    ('listing',                   'union', array['exch_code']),
    ('earnings_calendar',         'all',   array[]::text[]),
    ('instruments',               'all',   array[]::text[]),
    ('security_listing',          'all',   array[]::text[]),
    ('security_profile',          'whole', array[]::text[]),
    ('security_officer',          'whole', array[]::text[]),
    ('filer_profile',             'whole', array[]::text[]),
    ('price_bar',                 'line',  array['trade_date']),
    ('security_corporate_action', 'line',  array['ex_date', 'kind']),
    ('security_return',           'line',  array['period_code']),
    ('security_price_span',       'line',  array[]::text[]),
    ('security_fundamentals',     'line',  array[]::text[]),
    ('security_share_stats',      'line',  array['as_of']),
    ('security_estimate',         'line',  array['as_of']),
    ('currency_repair',           'line',  array['repaired_at']),
    ('security_identifier',       'own',   array[]::text[]),
    ('security_provider_symbol',  'own',   array[]::text[]),
    ('fund_holding',              'own',   array[]::text[]),
    ('insider_trade',             'own',   array[]::text[]),
    ('fiscal_calendar',           'own',   array[]::text[]),
    ('fiscal_period',             'own',   array[]::text[]),
    ('ttm_derivation',            'own',   array[]::text[]),
    ('security_segment_spine',    'own',   array[]::text[])
$function$;

-- ── 5. until the lane runs, the hourly job updates ────────────────────────────────────────────

do $$
begin
  if to_regclass('cron.job') is null then
    raise notice '  --  no pg_cron here (the migration tests): nothing to schedule';
    return;
  end if;
  execute $q$
    select cron.schedule('muffin-segment-spine', '16 * * * *',
      $c$set statement_timeout = '600s'; select market.update_segment_spine(1000)$c$)
  $q$;
end $$;
