-- A SEGMENT FIGURE IS KEYED BY ITS OTHER DIMENSIONS, and every served reader reads only the figures
-- without any. Step 1 of the umbrella's docs/specs/2026-12-06-every-segment-figure-is-kept.md.
--
-- THE SWAP IS SAFE FOR THE LIVE WRITER because muffin-ingest#236 names the constraint
-- (`on conflict on constraint security_segment_pkey`) rather than the seven columns, which would
-- match no index once the key has eight. Rolled before this deploy.
--
-- THE SERVED VIEWS. Everything that serves a split reads `security_segment_latest`:
-- `_current`, `_detail`, `_spine`, `_geography`, `pending_segment_alias`, and the reconciliation
-- guard. Filtering it there, INSIDE the ranking, is what keeps a qualified figure from a newer
-- filing from taking the period's rank and displacing the split the filing that placed it states.
-- `derive_segment_classification` reads `partition_id = 1`, which the check from the first file
-- makes free of qualified rows. `sample_universe`'s company count keeps its meaning (below).

do $$
begin
  -- IDEMPOTENT: a database built from these migrations reaches here once, but the guard's mutation
  -- replay re-applies this file over a database with the old key restored.
  if exists (select 1 from pg_index i join pg_class c on c.oid = i.indexrelid
              where i.indrelid = 'market.security_segment'::regclass and i.indisprimary
                and c.relname = 'security_segment_pkey' and i.indnatts = 7) then
    alter table market.security_segment drop constraint security_segment_pkey;
    alter table market.security_segment
      add constraint security_segment_pkey primary key using index security_segment_qualified_key;
  end if;
end $$;

create or replace view market.security_segment_latest as
WITH ranked AS (
         SELECT g.security_id,
            g.axis,
            g.member_code,
            g.metric_code,
            g.period_type,
            g.period_ending,
            g.period_start,
            g.value,
            g.currency_code,
            g.partition_id,
            g.accession_number,
            g.source_code,
            g.as_of,
            g.reconciled_to,
            g.parent_axis,
            g.parent_member,
            g.parent_key,
            f.filing_date,
            dense_rank() OVER (PARTITION BY g.security_id, g.axis, g.metric_code, g.period_type, g.period_ending ORDER BY f.filing_date DESC NULLS LAST, g.accession_number DESC) AS filing_rank
           FROM market.security_segment g
             LEFT JOIN market.security_filing f ON f.security_id = g.security_id AND f.accession_number = g.accession_number
          WHERE g.qualifiers = ''::text
        )
 SELECT security_id,
    axis,
    member_code,
    parent_axis,
    parent_member,
    metric_code,
    period_type,
    period_ending,
    period_start,
    value,
    currency_code,
    partition_id,
    reconciled_to,
    accession_number,
    filing_date,
    source_code,
    as_of
   FROM ranked
  WHERE filing_rank = 1;

CREATE OR REPLACE FUNCTION market.sample_universe()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'market', 'pg_catalog', 'pg_temp'
AS $function$
declare
  r     record;
  n     bigint;
  ts    timestamptz := now();
  taken integer := 0;
  newest timestamptz;
begin
  perform set_config('statement_timeout', '30s', true);

  -- ESTIMATED rows, exact on-disk size. `reltuples` is -1 for a relation never analysed
  -- (Postgres 14+ distinguishes that from a genuine zero), so it is skipped rather than recorded
  -- as -1. Exact counting all 63 tables was 10,252 ms cold and bought nothing a gauge needs.
  for r in
    select c.relname as tbl, c.reltuples as est, pg_total_relation_size(c.oid) as bytes
      from pg_class c join pg_namespace ns on ns.oid = c.relnamespace
     where ns.nspname = 'market' and c.relkind = 'r'
     order by c.relname
  loop
    if r.est >= 0 then
      insert into market.universe_sample (sampled_at, metric, value)
           values (ts, 'rows_estimate.' || r.tbl, r.est) on conflict do nothing;
      taken := taken + 1;
    end if;
    insert into market.universe_sample (sampled_at, metric, value)
         values (ts, 'bytes.' || r.tbl, r.bytes) on conflict do nothing;
    taken := taken + 1;
  end loop;

  -- Negative-cache populations. EXACT, and they have to be: a 20% jump is an alert, and an
  -- estimate's error bar is wider than that.
  for r in
    select c.relname as tbl, a.attname as col
      from pg_class c join pg_namespace ns on ns.oid = c.relnamespace
      join pg_attribute a on a.attrelid = c.oid
     where ns.nspname = 'market' and c.relkind = 'r'
       and a.attnum > 0 and not a.attisdropped and a.attname like '%\_missing\_at'
     order by c.relname, a.attname
  loop
    begin
      execute format('select count(*) from market.%I where %I is not null', r.tbl, r.col) into n;
      insert into market.universe_sample (sampled_at, metric, value)
           values (ts, format('missing.%s.%s', r.tbl, r.col), n) on conflict do nothing;

      -- ABOUT TO LAPSE. The negative caches expire at 30 days, so a mark older than 23 days is
      -- work returning to a backlog within the week. Without this the backlog simply jumps and
      -- nothing explains it.
      execute format(
        'select count(*) from market.%I where %I is not null and %I < now() - interval ''23 days''',
        r.tbl, r.col, r.col) into n;
      insert into market.universe_sample (sampled_at, metric, value)
           values (ts, format('expiring.%s.%s', r.tbl, r.col), n) on conflict do nothing;
      taken := taken + 2;
    exception when others then null;
    end;
  end loop;

  -- FRESHNESS. The age in hours of the newest row per timestamped table, discovered rather than
  -- listed — 449 ms for all of them, slowest 141 ms. An AGE rather than a timestamp so a panel
  -- can threshold it without knowing when it was sampled.
  for r in
    select c.relname as tbl, a.attname as col
      from pg_class c join pg_namespace ns on ns.oid = c.relnamespace
      join pg_attribute a on a.attrelid = c.oid
     where ns.nspname = 'market' and c.relkind = 'r'
       and a.attnum > 0 and not a.attisdropped and a.attname in ('as_of', 'fetched_at')
     order by c.relname, a.attname
  loop
    begin
      execute format('select max(%I) from market.%I', r.col, r.tbl) into newest;
      if newest is not null then
        insert into market.universe_sample (sampled_at, metric, value)
             values (ts, format('fresh_hours.%s.%s', r.tbl, r.col),
                     extract(epoch from (ts - newest)) / 3600.0) on conflict do nothing;
        taken := taken + 1;
      end if;
    exception when others then null;
    end;
  end loop;

  -- The newest price bar, the single most load-bearing freshness number here. From `price_bar`
  -- since 2026-09-26: `security_price` was retired on 09-12 and this kept reading it for two
  -- weeks, reporting its frozen 09-11 bar as the newest price in the universe. No index leads on
  -- `trade_date`, so the window is what keeps it cheap: it prunes to the current partition.
  begin
    select max(trade_date)::timestamptz into newest from market.price_bar
     where trade_date > current_date - 30;
    if newest is not null then
      insert into market.universe_sample (sampled_at, metric, value)
           values (ts, 'fresh_hours.price_bar.trade_date',
                   extract(epoch from (ts - newest)) / 3600.0) on conflict do nothing;
      taken := taken + 1;
    end if;
  exception when others then null;
  end;

  -- STALENESS AS THE APP SEES IT. `performance.stale_after` is the pipeline's own judgement about
  -- when a number stops being good; this is how much of it has passed that point. 76,209 today.
  begin
    select count(*) into n from market.performance where stale_after < now();
    insert into market.universe_sample (sampled_at, metric, value)
         values (ts, 'stale.performance', n) on conflict do nothing;
    taken := taken + 1;
  exception when others then null;
  end;

  -- GROWTH. Whether the universe is still being extended — i.e. whether `promote-wave` and the
  -- fund ingest are doing anything. A flat line here with a healthy backlog means promotion has
  -- stopped, which nothing else reports.
  begin
    select count(*) into n from market.security where first_seen_at > now() - interval '7 days';
    insert into market.universe_sample (sampled_at, metric, value)
         values (ts, 'growth.securities_7d', n) on conflict do nothing;
    select count(*) into n from market.security where first_seen_at > now() - interval '30 days';
    insert into market.universe_sample (sampled_at, metric, value)
         values (ts, 'growth.securities_30d', n) on conflict do nothing;
    taken := taken + 2;
  exception when others then null;
  end;

  -- THE SCHEDULER ITSELF. With GitHub Actions gone, pg_cron is the only thing driving the
  -- pipeline and its failure is silent — the data just stops. `minutes_since_tick` is what the
  -- "scheduler has gone silent" alert watches; the rotation fires every 5 minutes, so anything
  -- past 30 means it has stopped.
  begin
    insert into market.universe_sample (sampled_at, metric, value)
    select ts, m, v from (
      select 'scheduler.ticks_1h' as m, ticks_1h::numeric as v from market.scheduler_health()
      union all select 'scheduler.failed_1h', failed_1h from market.scheduler_health()
      union all select 'scheduler.minutes_since_tick', minutes_since_tick from market.scheduler_health()
    ) s where v is not null
    on conflict do nothing;
    taken := taken + 3;
  exception when others then null;   -- no pg_cron in the test image
  end;

  -- EXACT, because market-verify.yml asserts floors on exactly these.
  insert into market.universe_sample (sampled_at, metric, value)
  select ts, m, v from (
    select 'equities' as m, count(*)::numeric as v from market.security where security_type_code = 'equity'
    union all select 'identifiers.isin',   count(*) from market.security_identifier where kind_code = 'isin'
    union all select 'identifiers.ticker', count(*) from market.security_identifier where kind_code = 'ticker'
    union all select 'identifiers.cusip',  count(*) from market.security_identifier where kind_code = 'cusip'
    union all select 'tracked_funds.enabled',  count(*) from market.tracked_fund where enabled = true
    union all select 'tracked_funds.ingested', count(*) from market.tracked_fund_latest where last_report_date is not null
  ) s
  on conflict do nothing;

  -- BREADTH, WHICH IS THE NUMBER THAT GATES THE SEGMENT FEATURE. Companies REACHED, not facts
  -- written: while `pending_segments` was ordered by fund weight the queue walked one company's
  -- whole 20-year history before starting the next, so 440 parsed filings belonged to fourteen
  -- securities — and every other signal (`written`, `remaining`, `ok`, the reconciliation guard)
  -- said healthy, because the rows being written were correct. They were the wrong rows first.
  -- Nothing here could see it, because nothing counted companies.
  --
  -- `count(distinct security_id)` over `security_segment` measured 486 ms at 1.92M rows, which is
  -- affordable twice an hour. It is EXACT rather than a `reltuples` estimate because the whole
  -- point is a small integer (14 against 3,500) where a few percent of error is the entire signal.
  begin
    insert into market.universe_sample (sampled_at, metric, value)
    select ts, m, v from (
      select 'segments.companies' as m, count(distinct security_id)::numeric as v
        from market.security_segment
       -- A COMPANY WITH A SPLIT, as before 2026-12-06: a company whose only figures are qualified
       -- (a major customer's revenue, an acquisition's) is not a company with segments.
       where qualifiers = ''
      union all
      select 'segments.filings_parsed', count(*)
        from market.security_filing where segments_parsed_at is not null
      union all
      select 'segments.comparable_concepts', count(*) from (
        select 1 from market.security_segment_spine
         where concept_code is not null
         group by concept_code having count(distinct security_id) >= 2) c
    ) s
    on conflict do nothing;
    taken := taken + 3;
  exception when others then null;   -- the spine may not exist yet on a partially-applied database
  end;

  return taken + 6;
end $function$;

-- EVERY FIGURE A FILING STATES THAT NO SERVED SPLIT SHOWS, for a company's newest three fiscal
-- years: the qualified figures (Toyota's external and intersegment revenue, Santander's countries,
-- a major customer's revenue) and the unplaced ones (partition 0, and the alternative splits at
-- partition 2+, which `security_segment_current` never serves: 323,203 and 44,175 rows on
-- 2026-12-06). Read per security by the stock page's "More from the filing".
--
-- THE FILING IS CHOSEN OVER EVERY ROW OF THE PERIOD, PLACED OR NOT, and only then are the placed
-- ones dropped. Ranking only the unplaced rows would surface an OLDER filing's unplaced member for
-- a period a newer filing restated and placed, so the page would show a figure twice: once in the
-- split, once here at the superseded value. The partition mirrors `security_segment_latest`'s, plus
-- `qualifiers`, so for an unqualified figure the two views choose the same filing.
--
-- `security_id` leads every window partition and the newest-year aggregate, so a read filtered to
-- one security reaches the primary key rather than the 2.8 M-row table.
create or replace view market.security_segment_other as
with newest as (
  select security_id, max(period_ending) as period_ending
    from market.security_segment
   where period_type = 'annual'
   group by security_id
), ranked as (
  select g.security_id, g.source_code, g.axis, g.member_code, g.parent_axis, g.parent_member,
         g.qualifiers, g.metric_code, g.period_type, g.period_ending, g.period_start, g.value,
         g.currency_code, g.partition_id, g.accession_number, f.filing_date,
         dense_rank() over (
           partition by g.security_id, g.axis, g.qualifiers, g.metric_code, g.period_type,
                        g.period_ending
           order by f.filing_date desc nulls last, g.accession_number desc) as filing_rank
    from market.security_segment g
    join newest n on n.security_id = g.security_id
    left join market.security_filing f
      on f.security_id = g.security_id and f.accession_number = g.accession_number
   where g.period_type in ('annual', 'instant')
     and g.period_ending > n.period_ending - interval '3 years'
)
select r.security_id,
       r.source_code,
       r.axis,
       coalesce(sm.kind, a.kind) as kind,
       r.member_code,
       sm.label as member_label,
       sm.country_iso2,
       r.parent_axis,
       r.parent_member,
       r.qualifiers,
       r.metric_code,
       r.period_type,
       r.period_ending,
       r.period_start,
       r.value,
       r.currency_code,
       r.partition_id,
       r.accession_number,
       r.filing_date
  from ranked r
  left join lateral (
    select ax.kind from market.segment_axis ax
     where ax.axis = r.axis
     order by ax.priority desc, ax.taxonomy
     limit 1) a on true
  left join market.segment_member sm on sm.member_code = r.member_code
 where r.filing_rank = 1
   and (r.qualifiers <> '' or r.partition_id <> 1);

comment on view market.security_segment_other is
  'Figures a filing states that no served split shows: qualified (`qualifiers` non-empty) or '
  'unplaced (`partition_id` 0, or an alternative split at 2+), for the company''s newest three '
  'fiscal years, from the newest filing stating each. Never part of a split; never sum them.';

grant select on market.security_segment_other to anon, authenticated, service_role, metrics_ro;
