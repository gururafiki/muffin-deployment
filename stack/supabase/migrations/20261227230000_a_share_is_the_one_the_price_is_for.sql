-- A figure per share is for the share we price, and a share count is a number of shares.
--
-- WHY, TWO THINGS READ ON THE PAGES.
--
-- A RECEIPT STANDS FOR SEVERAL SHARES. TSMC reports to the SEC per ordinary share (44.67 for 2024) and
-- is priced by its New York receipt, which stands for five. Yahoo states its figures per receipt
-- (327.35 for 2025). So TSMC's income statement jumped sevenfold in a year it grew by half, and a
-- yearly figure priced against a receipt gave a price-to-earnings five times too high. About 40
-- companies: Alibaba 8, Futu 8, PDD 4, Chunghwa 10, Cemex 3, Santander Chile 400, LATAM 2,000.
--
-- A COUNT STATED IN THOUSANDS OR MILLIONS. McDonald's tags 716.4 diluted shares, meaning millions, and
-- its page priced sales per share a million times off. About 15 filers.
--
-- HOW THE UNIT IS LEARNED (`learn_share_units`), from what the companies and Yahoo state:
--   1. The two share counts of the same periods stand at one steady ratio: at least three periods, and
--      three quarters of them within 3%. Where the filing states no count, earnings per share do.
--   2. The ratio is a plain one: 5, 0.25, 1.5, 400. Not a thousand or a million, which is how a count is
--      stated; and earnings per share do not say one for one (Bradesco's filing counts one share class).
--   3. YAHOO'S COUNT OF PRICED UNITS SAYS THE FILING IS THE ONE COUNTING SOMETHING ELSE. Digital Realty's
--      and FirstEnergy's also stand at a steady 4, and there it is Yahoo's statements that are split four
--      ways too often. Those are left alone: the filing outranks them, and Yahoo puts them right in time.
--   4. A share split the receipt did not follow (Alibaba 2019, one for eight, the receipt going from one
--      share to eight) shows as a jump of the yearly count by the unit itself. Before it, one was one.
-- Only periods after the last split of the priced line are compared: a figure stated before one is on
-- another basis for a reason that is not a receipt.
--
-- MEASURED on the stored statements before writing this: over 3,348 companies both sides state, 3,230
-- agree at one share for one. The ratios found equal the published ones for every company checked.

create table if not exists market.security_share_unit (
  security_id     uuid not null references market.security (security_id) on delete cascade,
  source_code     text not null references market.data_source (code),
  shares_per_unit numeric not null check (shares_per_unit > 0 and shares_per_unit <> 1),
  applies_from    date,
  periods         integer not null,
  measured_at     timestamptz not null default now(),
  primary key (security_id, source_code)
);
comment on table market.security_share_unit is
  'How many of the shares a company''s filings count one unit of the priced line stands for: 5 for TSMC''s receipt. No row: one for one. Written by learn_share_units.';
comment on column market.security_share_unit.applies_from is
  'The first period it holds for, where the company split its shares and the receipt did not. Null: every period.';
alter table market.security_share_unit enable row level security;
drop policy if exists security_share_unit_public_read on market.security_share_unit;
create policy security_share_unit_public_read on market.security_share_unit for select using (true);
revoke all on market.security_share_unit from public, anon, authenticated, ingest_rw, metrics_ro;
grant select on market.security_share_unit to anon, authenticated, ingest_rw, metrics_ro;
grant all on market.security_share_unit to service_role;

-- What each source calls the lines a share count is judged by. One row a source, read once a query: the
-- same lookup per statement took over 100 seconds for the statements held.
create or replace function market.share_fields()
 returns table (source_code text, shares_diluted text, shares_basic text, net_income text, eps_diluted text, eps_basic text)
 language sql stable parallel safe as $function$
  select f.source_code,
         max(f.field) filter (where f.metric_code = 'shares_diluted'), max(f.field) filter (where f.metric_code = 'shares_basic'),
         max(f.field) filter (where f.metric_code = 'net_income'),
         max(f.field) filter (where f.metric_code = 'eps_diluted'), max(f.field) filter (where f.metric_code = 'eps_basic')
    from market.metric_source_field f where f.statement = 'income' group by 1
$function$;

-- The number a statement states under a name, or nothing: zero says as little as an absence here.
create or replace function market.stated(p_data jsonb, p_field text)
 returns numeric language sql immutable parallel safe as $function$
  select case when jsonb_typeof(p_data -> p_field) = 'number' then nullif((p_data ->> p_field)::numeric, 0) end
$function$;

-- A COUNT IS HELD TO NET INCOME OVER EARNINGS PER SHARE, and moved by a thousand or a million where only
-- that brings it within a factor of three. The candidates stand a thousand apart, so none is a guess.
create or replace function market.counted_shares(p_stated numeric, p_net_income numeric, p_eps numeric)
 returns numeric language sql immutable parallel safe as $function$
  select coalesce((select p_stated * k from (values (1000::numeric), (1000000), (0.001), (0.000001)) v (k)
                    where p_stated > 0 and p_net_income <> 0 and p_eps <> 0
                      and p_stated * k * abs(p_eps) between abs(p_net_income) / 3 and abs(p_net_income) * 3),
                  p_stated)
$function$;

drop function if exists market.share_split_factor(uuid, date);
create or replace function market.share_split_factor(p_security_id uuid, p_since date, p_receipt boolean default false)
 returns numeric language sql stable parallel safe as $function$
  select coalesce(round(exp(sum(ln(a.value))), 10), 1)
    from market.security_corporate_action a
   where a.security_id = p_security_id and a.kind = 'split'
     and a.ex_date > p_since and a.ex_date <= current_date
     and market.is_share_split(a.value)
     -- A RECEIPT'S LARGE "SPLIT" changes how many shares it stands for, not the shares: TAL's 6 in 2017,
     -- Daqo's 5 in 2020. A stock dividend of a few per cent reaches both.
     and (not p_receipt or (a.value > 0.67 and a.value < 1.5))
$function$;

-- Learns the units of these companies and re-queues the income statements of those that changed.
create or replace function market.learn_share_units(p_ids uuid[])
 returns integer language plpgsql security definer set search_path to 'market', 'pg_catalog' as $function$
declare
  v_changed uuid[];
begin
  with stated as materialized (
    select st.security_id, st.source_code, st.period_type, st.period_ending, st.currency,
           coalesce(market.stated(st.data, f.shares_diluted), market.stated(st.data, f.shares_basic)) as shares,
           market.stated(st.data, f.net_income) as net_income,
           coalesce(market.stated(st.data, f.eps_diluted), market.stated(st.data, f.eps_basic)) as eps
      from market.security_statement st
      join market.share_fields() f on f.source_code = st.source_code
     where st.security_id = any (p_ids) and st.statement = 'income'
       and (st.source_code = 'yfinance' or (st.source_code = 'sec-xbrl'
            -- Every year, for the jump of 4; quarters only where Yahoo has any, which is five years back.
            and (st.period_type = 'annual' or st.period_ending > current_date - 2000)))
  ), figures as materialized (
    select t.*, coalesce(t.counted_shares, abs(t.net_income / t.eps)) as counted
      from (select s.*, market.counted_shares(s.shares, s.net_income, s.eps) as counted_shares from stated s) t
  ), last_split as (
    select a.security_id, max(a.ex_date) as ex_date
      from market.security_corporate_action a
     where a.security_id = any (p_ids) and a.kind = 'split' and a.ex_date <= current_date
       and (a.value >= 1.5 or a.value <= 0.67)
     group by 1
  ), pairs as materialized (
    select s.security_id, s.period_ending, s.counted as filed, y.counted as yahoo,
           case when s.currency = y.currency and s.eps * y.eps > 0 and least(abs(s.eps), abs(y.eps)) >= 0.05
                then y.eps / s.eps end as by_earnings,
           case when s.counted_shares > 0 and y.counted_shares > 0 then s.counted_shares / y.counted_shares
                when s.currency = y.currency and s.eps * y.eps > 0 and least(abs(s.eps), abs(y.eps)) >= 0.05
                then y.eps / s.eps end as ratio
      from figures s
      join figures y on y.security_id = s.security_id and y.period_type = s.period_type
                    and y.source_code = 'yfinance' and abs(y.period_ending - s.period_ending) <= 10
      left join last_split l on l.security_id = s.security_id
     where s.source_code = 'sec-xbrl' and s.period_ending > coalesce(l.ex_date, '-infinity')
  ), middle as (
    select security_id, percentile_disc(0.5) within group (order by ratio) as ratio, count(ratio) as periods,
           percentile_disc(0.5) within group (order by by_earnings) as by_earnings
      from pairs group by 1
  ), steady as (
    -- EARNINGS THAT AGREE ONE FOR ONE OUTWEIGH THE COUNTS: Bradesco's filing counts one class of its shares.
    select m.security_id, case when m.by_earnings between 0.85 and 1.15 then 1 else m.ratio end as ratio, c.agreed
      from middle m
      cross join lateral (select count(*)::integer as agreed from pairs p
                           where p.security_id = m.security_id and abs(p.ratio / m.ratio - 1) <= 0.03) c
     where c.agreed >= 3 and c.agreed >= 0.75 * m.periods
  ), judged as (
    -- `receipt`: the filing's count is the one that is not of the line we price, by Yahoo's count of it.
    select s.security_id, s.agreed, u.unit,
           abs(ln(n.yahoo / q.units)) <= 0.5 and abs(ln(n.yahoo / q.units)) < abs(ln(n.filed / q.units)) as receipt
      from steady s
      left join lateral (
        select v.q as unit from (values (round(s.ratio)), (1 / nullif(round(1 / s.ratio), 0)), (1.5), (2 / 3.0)) v (q)
         where (v.q >= 1.5 or (v.q > 0 and v.q <= 0.67)) and abs(v.q / s.ratio - 1) <= 0.03
           -- That is how a count is stated, not what a share is (Vale, in thousands).
           and v.q not in (1000, 1000000, 0.001, 0.000001)
         order by abs(v.q / s.ratio - 1) limit 1) u on true
      left join lateral (
        select p.filed, p.yahoo from pairs p
         where p.security_id = s.security_id and p.filed > 0 and p.yahoo > 0
           -- A period that shows the ratio: Yahoo had put Digital Realty's last quarter right.
           and abs(p.ratio / s.ratio - 1) <= 0.03
         order by p.period_ending desc limit 1) n on true
      left join lateral (
        select coalesce(nullif(k.v ->> 'impliedSharesOutstanding', ''), nullif(k.v ->> 'sharesOutstanding', ''))::numeric as units
          from (select f.raw -> 'defaultKeyStatistics' as v from market.security_fundamentals f
                 where f.security_id = s.security_id and f.source_code = 'yfinance') k
         where coalesce(nullif(k.v ->> 'impliedSharesOutstanding', ''), nullif(k.v ->> 'sharesOutstanding', ''))::numeric > 0) q on true
  ), own_split as (
    -- The company split its shares by the unit and the receipt stayed: the yearly count jumps by it.
    select j.security_id, max(c.period_ending) as since
      from judged j
      join (select f.security_id, f.period_ending, f.counted,
                   lag(f.counted) over (partition by f.security_id order by f.period_ending) as before
              from figures f where f.source_code = 'sec-xbrl' and f.period_type = 'annual' and f.counted > 0) c
        on c.security_id = j.security_id and c.counted / c.before between j.unit * 0.8 and j.unit * 1.25
     where j.receipt and (j.unit >= 3 or j.unit <= 0.34)
     group by 1
  ), units as (
    select j.security_id, d.code as source_code, round(j.unit, 10) as shares_per_unit, o.since as applies_from, j.agreed
      from judged j
      join market.data_source d on d.code in ('sec', 'sec-xbrl', 'sec-xbrl-ytd')
      left join own_split o on o.security_id = j.security_id
     where j.receipt and j.unit is not null
  ), gone as (
    -- Only where the figures say so: a company whose periods cannot be compared keeps what it had.
    delete from market.security_share_unit u using judged j
     where u.security_id = j.security_id
       and (j.unit is null or j.receipt is not null)
       and not exists (select 1 from units n where n.security_id = u.security_id and n.source_code = u.source_code)
    returning u.security_id
  ), kept as (
    insert into market.security_share_unit as u (security_id, source_code, shares_per_unit, applies_from, periods)
    select security_id, source_code, shares_per_unit, applies_from, agreed from units
    on conflict (security_id, source_code) do update
      set shares_per_unit = excluded.shares_per_unit, applies_from = excluded.applies_from,
          periods = excluded.periods, measured_at = now()
      where (u.shares_per_unit, u.applies_from) is distinct from (excluded.shares_per_unit, excluded.applies_from)
    returning u.security_id
  )
  select array(select security_id from gone union select security_id from kept) into v_changed;

  update market.security_statement st set derived_at = null
   where st.security_id = any (v_changed) and st.statement = 'income' and st.derived_at is not null;
  return cardinality(v_changed);
end;
$function$;

revoke execute on function market.share_split_factor(uuid, date, boolean), market.learn_share_units(uuid[]),
  market.share_fields(), market.stated(jsonb, text), market.counted_shares(numeric, numeric, numeric) from public;
grant execute on function market.share_split_factor(uuid, date, boolean), market.learn_share_units(uuid[]),
  market.share_fields(), market.stated(jsonb, text), market.counted_shares(numeric, numeric, numeric) to service_role, ingest_rw;

CREATE OR REPLACE FUNCTION market.derive_security_metrics(p_limit integer DEFAULT NULL::integer)
 RETURNS integer
 LANGUAGE plpgsql
AS $function$
declare
  v_written integer := 0;
  v_extra   integer := 0;
begin
  -- The page, chosen by an INDEXED predicate. `derived_at is null` is served by
  -- `security_statement_underived_idx`; the NOT EXISTS this replaces had to be evaluated per row.
  create temporary table _src on commit drop as
  select st.security_id, st.statement, st.period_ending,
         -- AN UNKNOWN CURRENCY IS WITHHELD, NOT A REASON TO STOP. `security_metric.currency_code`
         -- references `market.currency`, so one statement labelled with a code that table lacks
         -- failed the whole page, and every page after it, for every security.
         (select c.code from market.currency c where c.code = st.currency) as currency,
         st.source_code,
         coalesce(st.period_type, 'annual') as period_type,
         case when lower(coalesce(st.period_type, 'annual')) in ('fy', 'annual') then 'annual'
              when lower(st.period_type) like 'q%' then 'quarter'
              else lower(st.period_type) end as metric_period_type,
         st.fiscal_year,
         st.fiscal_period,
         st.as_of,
         coalesce(st.share_basis, st.as_of::date) as share_basis,
         1::numeric as share_factor,
         -- What the share count should come to: a count stated in thousands is a thousand times off it.
         market.stated(st.data, n.net_income) as net_income,
         coalesce(market.stated(st.data, n.eps_diluted), market.stated(st.data, n.eps_basic)) as eps,
         st.data
    from market.security_statement st
    left join market.share_fields() n on n.source_code = st.source_code and st.statement = 'income'
   where st.derived_at is null
   order by st.as_of
   limit p_limit;

  -- WHAT ONE SHARE OF EACH STATEMENT IS ON THE LINE WE PRICE, TODAY. First what a share is: one unit of
  -- the priced line may stand for several of the shares the company reports (migration
  -- 20261227230000). Then the splits since the day the figures were stated. A receipt's own
  -- "split" is a change of how many shares it stands for, which the first already says.
  perform market.learn_share_units(array(select distinct security_id from _src where statement = 'income'));
  update _src src
     set share_factor = market.share_split_factor(src.security_id, src.share_basis,
           -- By source: Yahoo states its figures per receipt, so a change of the receipt is one for them.
           exists (select 1 from market.security_share_unit u
                    where u.security_id = src.security_id and u.source_code = src.source_code))
         / coalesce((select u.shares_per_unit from market.security_share_unit u
                      where u.security_id = src.security_id and u.source_code = src.source_code
                        and (u.applies_from is null or src.period_ending >= u.applies_from)), 1)
   where src.statement = 'income';

  create temporary table _touched on commit drop as
  with ins as (
    insert into market.security_metric
      (security_id, metric_code, period_type, as_of, value, currency_code, source_code, fetched_at,
       fiscal_year, fiscal_period)
    -- ONE STATEMENT PER METRIC KEY (5 in the header): the best source, then the newest.
    select distinct on (src.security_id, f.metric_code, src.metric_period_type, src.period_ending)
      src.security_id,
      f.metric_code,
      src.metric_period_type,
      src.period_ending,
      -- IN THE METRIC'S OWN SIGN: an outflow is negative (migration 20261108235000), and a
      -- provider that states it as a positive payment carries `sign = -1`.
      -- ON TODAY'S SHARES: a price is, so a figure per share stated before a split is not comparable
      -- with one until it is restated (migration 20261227200000).
      case m.share_count_power
        when -1 then round(f.sign * (src.data ->> f.field)::numeric / src.share_factor, 6)
        when  1 then round(f.sign * market.counted_shares((src.data ->> f.field)::numeric, src.net_income, src.eps)
                           * src.share_factor)
        else f.sign * (src.data ->> f.field)::numeric end,
      src.currency,
      src.source_code,
      now(),
      src.fiscal_year,
      src.fiscal_period
    from _src src
    join market.metric_source_field f
      on f.source_code = src.source_code
     and f.statement   = src.statement
    join market.metric m on m.code = f.metric_code
    where jsonb_typeof(src.data -> f.field) = 'number'
    order by src.security_id, f.metric_code, src.metric_period_type, src.period_ending,
             market.source_priority(src.source_code) desc, src.as_of desc, src.source_code
    on conflict (security_id, metric_code, period_type, as_of) do update
      set value = excluded.value,
          currency_code = excluded.currency_code,
          source_code = excluded.source_code,
          fetched_at = excluded.fetched_at,
          fiscal_year = excluded.fiscal_year,
          fiscal_period = excluded.fiscal_period
      -- A FILING BEATS A PROVIDER'S SUMMARY. Without this the resource that ran last wins and the
      -- served number depends on cron ordering — 17 years of XBRL quietly replaced by 4 periods of
      -- yfinance, with nothing to show for it but a shorter chart.
      where market.source_priority(excluded.source_code)
         >= market.source_priority(market.security_metric.source_code)
        and (market.security_metric.value, market.security_metric.currency_code,
             market.security_metric.source_code, market.security_metric.fiscal_year,
             market.security_metric.fiscal_period)
            is distinct from
            (excluded.value, excluded.currency_code, excluded.source_code, excluded.fiscal_year,
             excluded.fiscal_period)
    returning security_id, period_type, as_of
  )
  select security_id, period_type, as_of from ins;

  get diagnostics v_written = row_count;

  insert into market.security_metric
    (security_id, metric_code, period_type, as_of, value, currency_code, source_code, fetched_at,
     fiscal_year, fiscal_period)
  select ocf.security_id, 'free_cash_flow', ocf.period_type, ocf.as_of,
         ocf.value - abs(capex.value), ocf.currency_code, 'derived', now(),
         ocf.fiscal_year, ocf.fiscal_period
    from market.security_metric ocf
    join (select distinct security_id, period_type, as_of from _touched) t
      on t.security_id = ocf.security_id and t.period_type = ocf.period_type and t.as_of = ocf.as_of
    join market.security_metric capex
      on capex.security_id = ocf.security_id
     and capex.period_type = ocf.period_type
     and capex.as_of       = ocf.as_of
     and capex.metric_code = 'capital_expenditure'
   where ocf.metric_code = 'operating_cash_flow'
     and not exists (
       select 1 from market.security_metric x
        where x.security_id = ocf.security_id and x.period_type = ocf.period_type
          and x.as_of = ocf.as_of and x.metric_code = 'free_cash_flow'
          and x.source_code <> 'derived')
  on conflict (security_id, metric_code, period_type, as_of) do update
    set value = excluded.value, currency_code = excluded.currency_code,
        source_code = excluded.source_code, fetched_at = excluded.fetched_at,
        fiscal_year = excluded.fiscal_year, fiscal_period = excluded.fiscal_period
    where market.source_priority(excluded.source_code)
       >= market.source_priority(market.security_metric.source_code)
      and (market.security_metric.value, market.security_metric.currency_code,
           market.security_metric.source_code, market.security_metric.fiscal_year,
           market.security_metric.fiscal_period)
          is distinct from
          (excluded.value, excluded.currency_code, excluded.source_code, excluded.fiscal_year,
           excluded.fiscal_period);
  get diagnostics v_extra = row_count;
  v_written := v_written + v_extra;

  insert into market.security_metric
    (security_id, metric_code, period_type, as_of, value, currency_code, source_code, fetched_at,
     fiscal_year, fiscal_period)
  select ltd.security_id, 'total_debt', ltd.period_type, ltd.as_of,
         ltd.value + coalesce(std.value, 0), ltd.currency_code, 'derived', now(),
         ltd.fiscal_year, ltd.fiscal_period
    from market.security_metric ltd
    join (select distinct security_id, period_type, as_of from _touched) t
      on t.security_id = ltd.security_id and t.period_type = ltd.period_type and t.as_of = ltd.as_of
    left join market.security_metric std
      on std.security_id = ltd.security_id
     and std.period_type = ltd.period_type
     and std.as_of       = ltd.as_of
     and std.metric_code = 'short_term_debt'
   where ltd.metric_code = 'long_term_debt'
  on conflict (security_id, metric_code, period_type, as_of) do update
    set value = excluded.value, currency_code = excluded.currency_code,
        source_code = excluded.source_code, fetched_at = excluded.fetched_at,
        fiscal_year = excluded.fiscal_year, fiscal_period = excluded.fiscal_period
    where market.source_priority(excluded.source_code)
       >= market.source_priority(market.security_metric.source_code)
      and (market.security_metric.value, market.security_metric.currency_code,
           market.security_metric.source_code, market.security_metric.fiscal_year,
           market.security_metric.fiscal_period)
          is distinct from
          (excluded.value, excluded.currency_code, excluded.source_code, excluded.fiscal_year,
           excluded.fiscal_period);
  get diagnostics v_extra = row_count;
  v_written := v_written + v_extra;

  -- MARK WHAT WAS PROCESSED, keyed at the statement's own grain. Without this the page cannot
  -- advance and every call returns the same rows — the defect migration 92 exists to correct.
  -- THE PROVIDER IS PART OF THE GRAIN: once two providers can hold one period, marking without it
  -- would mark the second done with only the first derived.
  update market.security_statement st
     set derived_at = now()
    from _src s
   where st.security_id    = s.security_id
     and st.source_code    = s.source_code
     and st.statement      = s.statement
     and st.period_ending  = s.period_ending
     and st.period_type    = s.period_type;

  drop table _touched;
  drop table _src;
  return v_written;
end;
$function$;

-- Two records of one company become one: the unit is about the line priced.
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
    ('listing_legacy',            'union', array['exch_code']),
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
    ('security_share_unit',       'line',  array['source_code']),
    ('security_identifier',       'own',   array[]::text[]),
    ('security_provider_symbol',  'own',   array[]::text[]),
    ('fund_holding',              'own',   array[]::text[]),
    ('insider_trade',             'own',   array[]::text[]),
    ('fiscal_calendar',           'own',   array[]::text[]),
    ('fiscal_period',             'own',   array[]::text[]),
    ('ttm_derivation',            'own',   array[]::text[]),
    ('security_segment_spine',    'own',   array[]::text[])
$function$;

-- What is held already: every company with both kinds of statement, then the counts stated in
-- thousands or millions.
select market.learn_share_units(array(
  select security_id from market.security_statement where statement = 'income' and source_code = 'sec-xbrl'
  intersect
  select security_id from market.security_statement where statement = 'income' and source_code = 'yfinance'));

update market.security_statement st set derived_at = null
  from (select s.security_id, s.source_code, s.period_type, s.period_ending,
               market.stated(s.data, n.shares_diluted) as diluted, market.stated(s.data, n.shares_basic) as basic,
               market.stated(s.data, n.net_income) as net_income,
               coalesce(market.stated(s.data, n.eps_diluted), market.stated(s.data, n.eps_basic)) as eps
          from market.security_statement s
          join market.share_fields() n on n.source_code = s.source_code
         where s.statement = 'income') f
 where st.statement = 'income' and st.security_id = f.security_id and st.source_code = f.source_code
   and st.period_type = f.period_type and st.period_ending = f.period_ending and st.derived_at is not null
   and (market.counted_shares(f.diluted, f.net_income, f.eps) is distinct from f.diluted
        or market.counted_shares(f.basic, f.net_income, f.eps) is distinct from f.basic);
