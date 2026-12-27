-- A figure per share stands on today's shares, and a ratio stops using a figure nobody states any more.
--
-- WHY. A price history is restated for every later split; a filing is not. SEC's figures were stored
-- as filed, so NVIDIA's diluted earnings read 6.63 for fiscal 2019, 1.13 for 2020, 3.85 for 2022 and
-- 0.17 for 2023, and its page showed a price of 0.45 times earnings for 2018. About 1,070 companies
-- that file with the SEC have split since 2009.
--
-- MEASURED on stored answers: of the figures filed before a split that Yahoo also states (Yahoo
-- restates its own), 78 agree only once restated and 18 only as filed, those mostly for splits of the
-- last weeks that Yahoo had not applied yet.
--
-- HOW. `security_statement.share_basis` is the day the per-share figures of a row were stated: SEC's
-- filing date, written by muffin-ingest. Null means the day the row was fetched, which is Yahoo's
-- basis. The derivation restates the four per-share metrics for every split since, and a split that
-- arrives re-queues the rows it changes. The statement keeps the figure as stated.
--
-- NOT EVERY "SPLIT" IS ONE. Yahoo files a spin-off's price adjustment under the same kind (GE 1.281).
-- No share count changes with it, so `is_share_split` leaves it to the price: a ratio before a
-- spin-off takes the price as it was then.
--
-- AND A RATIO'S FIGURE ENDS 18 MONTHS AFTER ITS PERIOD. NVIDIA stopped stating the line its free cash
-- flow was computed from, so the 2020 figure priced its shares at 7,736 times cash flow in 2025.

alter table market.security_statement add column if not exists share_basis date;
comment on column market.security_statement.share_basis is
  'The day this row''s per-share figures and share counts were stated: they count every split up to then. Null: the day the row was fetched (as_of).';

alter table market.metric add column if not exists share_count_power smallint
  check (share_count_power in (-1, 1));
comment on column market.metric.share_count_power is
  'How a figure moves when a company splits its shares: 1 a count of shares, -1 a figure per share, null neither.';
update market.metric set share_count_power = case when code like 'eps%' then -1 else 1 end
 where code in ('eps_basic', 'eps_diluted', 'shares_basic', 'shares_diluted');

-- A SPLIT CHANGES THE SHARE COUNT BY A PLAIN RATIO: 4, 1.5, 1.05 (a 5% stock dividend), 1 for 30. A
-- spin-off's adjustment is the price's own (1.281, 1.061). Anything as large as 3 for 2 is a change of
-- shares whatever its digits: AvalonBay's 2.793 was a merger's exchange.
create or replace function market.is_share_split(p_ratio numeric)
 returns boolean language sql immutable parallel safe as $function$
  select p_ratio > 0 and (
    p_ratio >= 1.5 or p_ratio <= 0.67
    or (p_ratio >= 1 and abs(p_ratio * 100 - round(p_ratio * 100)) < 0.001)
    or exists (select 1 from generate_series(1, 10) q
                where abs(p_ratio * q - round(p_ratio * q)) < 0.001 * q
                   or abs(q / p_ratio - round(q / p_ratio)) < 0.001 * q))
$function$;

create index if not exists security_corporate_action_split_idx
  on market.security_corporate_action (security_id, ex_date) include (value) where kind = 'split';

create or replace function market.share_split_factor(p_security_id uuid, p_since date)
 returns numeric language sql stable parallel safe as $function$
  select coalesce(round(exp(sum(ln(a.value))), 10), 1)
    from market.security_corporate_action a
   where a.security_id = p_security_id and a.kind = 'split'
     and a.ex_date > p_since and a.ex_date <= current_date
     and market.is_share_split(a.value)
$function$;

revoke execute on function market.is_share_split(numeric), market.share_split_factor(uuid, date) from public;
grant execute on function market.is_share_split(numeric) to anon, authenticated, service_role, ingest_rw, metrics_ro;
grant execute on function market.share_split_factor(uuid, date) to service_role, ingest_rw;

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
         -- WHAT ONE SHARE OF THIS STATEMENT IS TODAY: the splits since the day its figures were stated.
         case when st.statement = 'income'
              then market.share_split_factor(st.security_id, coalesce(st.share_basis, st.as_of::date))
              else 1 end as share_factor,
         st.data
    from market.security_statement st
   where st.derived_at is null
   order by st.as_of
   limit p_limit;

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
        when  1 then round(f.sign * (src.data ->> f.field)::numeric * src.share_factor)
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

CREATE OR REPLACE FUNCTION market.security_statement_requeue()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
begin
  -- A CORRECTED CURRENCY RE-DERIVES TOO: the metrics carry the statement's currency, so a row
  -- relabelled after it was derived would otherwise keep serving the old (or withheld) label.
  -- So does a new FISCAL LABEL, which the metrics carry the same way.
  if new.as_of is distinct from old.as_of or new.data is distinct from old.data
     or new.currency is distinct from old.currency
     or new.fiscal_year is distinct from old.fiscal_year
     or new.fiscal_period is distinct from old.fiscal_period
     -- And the day its per-share figures were stated, which says which splits they are restated for.
     or new.share_basis is distinct from old.share_basis then
    new.derived_at := null;
  end if;
  return new;
end;
$function$;

-- A SPLIT RE-QUEUES WHAT IT CHANGES, whichever lane wrote it, and so does one withdrawn or corrected.
create or replace function market.split_requeues_statements()
 returns trigger language plpgsql as $function$
begin
  update market.security_statement st set derived_at = null
    from (select security_id, max(ex_date) as ex_date from changed where kind = 'split' group by 1) c
   where st.security_id = c.security_id and st.statement = 'income' and st.derived_at is not null
     and coalesce(st.share_basis, st.as_of::date) < c.ex_date;
  return null;
end;
$function$;

drop trigger if exists split_requeues_on_insert on market.security_corporate_action;
create trigger split_requeues_on_insert after insert on market.security_corporate_action
  referencing new table as changed for each statement execute function market.split_requeues_statements();
drop trigger if exists split_requeues_on_update on market.security_corporate_action;
create trigger split_requeues_on_update after update on market.security_corporate_action
  referencing new table as changed for each statement execute function market.split_requeues_statements();
drop trigger if exists split_requeues_on_delete on market.security_corporate_action;
create trigger split_requeues_on_delete after delete on market.security_corporate_action
  referencing old table as changed for each statement execute function market.split_requeues_statements();

-- Yahoo's own rows from before a split, whose periods it no longer sends. SEC's follow as the filers
-- are read again.
update market.security_statement st set derived_at = null
 where st.source_code = 'yfinance' and st.statement = 'income' and st.derived_at is not null
   and exists (select 1 from market.security_corporate_action a
                where a.security_id = st.security_id and a.kind = 'split' and a.ex_date > st.as_of::date
                  and a.ex_date <= current_date and market.is_share_split(a.value));

create or replace view market.security_ratio_series as
WITH spans AS (
         SELECT ss.symbol,
            m.security_id,
            m.metric_code,
            m.value,
            m.currency_code,
            m.as_of,
            m.period_type,
            -- UNTIL THE NEXT FIGURE, AND NEVER LONGER THAN 18 MONTHS. A line a company stopped stating
            -- kept its last value for ever: NVIDIA's cash flow of 2020 priced its shares in 2025.
            LEAST(lead(m.as_of) OVER (PARTITION BY ss.symbol, m.security_id, m.metric_code ORDER BY m.as_of), m.as_of + 550) AS next_as_of
           FROM market.symbol_security ss
             JOIN market.security_metric m ON m.security_id = ss.security_id
             JOIN market.metric mt ON mt.code = m.metric_code
          WHERE (mt.is_flow AND (m.period_type = 'ttm'::text OR m.period_type = 'annual'::text AND NOT (EXISTS ( SELECT 1
                   FROM market.security_metric t
                  WHERE t.security_id = m.security_id AND t.metric_code = m.metric_code AND t.period_type = 'ttm'::text))) OR NOT mt.is_flow AND (m.period_type = ANY (ARRAY['quarter'::text, 'half'::text]))) AND (m.metric_code = ANY (ARRAY['eps_diluted'::text, 'revenue'::text, 'total_equity'::text, 'free_cash_flow'::text, 'net_income'::text, 'shares_diluted'::text, 'total_assets'::text]))
        ), fx AS (
         SELECT r.currency_code,
            r.usd_per_unit,
            r.as_of,
            lead(r.as_of) OVER (PARTITION BY r.currency_code ORDER BY r.as_of) AS next_as_of
           FROM market.fx_rate r
        ), bars AS (
         SELECT ss.symbol,
            pb.security_id,
            pb.trade_date AS date,
            pb.close,
            'daily'::text AS grain,
            pb.currency_code AS quote_currency,
            s.reporting_currency
           FROM market.price_bar pb
             JOIN market.symbol_security ss ON ss.security_id = pb.security_id
             JOIN market.security s ON s.security_id = pb.security_id
          WHERE pb.trade_date > (CURRENT_DATE - 400)
        UNION ALL
         SELECT w.symbol,
            w.security_id,
            w.date,
            w.close,
            'weekly'::text AS grain,
            w.currency_code AS quote_currency,
            s.reporting_currency
           FROM ( SELECT DISTINCT ON (ss.symbol, (date_trunc('week'::text, pb.trade_date::timestamp with time zone))) ss.symbol,
                    pb.security_id,
                    pb.trade_date AS date,
                    pb.close,
                    pb.currency_code
                   FROM market.price_bar pb
                     JOIN market.symbol_security ss ON ss.security_id = pb.security_id
                  ORDER BY ss.symbol, (date_trunc('week'::text, pb.trade_date::timestamp with time zone)), pb.trade_date DESC) w
             JOIN market.security s ON s.security_id = w.security_id
        ), joined AS (
         SELECT b.symbol,
            b.security_id,
            b.date,
            b.close,
            b.grain,
            b.quote_currency,
            b.reporting_currency,
            max(
                CASE
                    WHEN sp.metric_code = 'eps_diluted'::text THEN sp.value
                    ELSE NULL::numeric
                END) AS eps,
            max(
                CASE
                    WHEN sp.metric_code = 'revenue'::text THEN sp.value
                    ELSE NULL::numeric
                END) AS revenue,
            max(
                CASE
                    WHEN sp.metric_code = 'total_equity'::text THEN sp.value
                    ELSE NULL::numeric
                END) AS equity,
            max(
                CASE
                    WHEN sp.metric_code = 'free_cash_flow'::text THEN sp.value
                    ELSE NULL::numeric
                END) AS fcf,
            max(
                CASE
                    WHEN sp.metric_code = 'net_income'::text THEN sp.value
                    ELSE NULL::numeric
                END) AS net_income,
            max(
                CASE
                    WHEN sp.metric_code = 'shares_diluted'::text THEN sp.value
                    ELSE NULL::numeric
                END) AS shares,
            max(
                CASE
                    WHEN sp.metric_code = 'total_assets'::text THEN sp.value
                    ELSE NULL::numeric
                END) AS assets,
            max(sp.currency_code) AS metric_currency,
            max(
                CASE
                    WHEN sp.metric_code = 'eps_diluted'::text THEN sp.period_type
                    ELSE NULL::text
                END) AS eps_basis,
            max(
                CASE
                    WHEN sp.metric_code = 'revenue'::text THEN sp.period_type
                    ELSE NULL::text
                END) AS revenue_basis,
            max(
                CASE
                    WHEN sp.metric_code = 'net_income'::text THEN sp.period_type
                    ELSE NULL::text
                END) AS ni_basis
           FROM bars b
             JOIN spans sp ON sp.symbol = b.symbol AND sp.security_id = b.security_id AND b.date >= sp.as_of AND b.date < sp.next_as_of
          GROUP BY b.symbol, b.security_id, b.date, b.close, b.grain, b.quote_currency, b.reporting_currency
        ), resolved AS (
         SELECT j.symbol,
            j.security_id,
            j.date,
            j.close,
            j.grain,
            j.quote_currency,
            j.reporting_currency,
            j.eps,
            j.revenue,
            j.equity,
            j.fcf,
            j.net_income,
            j.shares,
            j.assets,
            j.metric_currency,
            COALESCE(j.metric_currency, j.reporting_currency) AS report_currency,
            j.eps_basis,
            j.revenue_basis,
            j.ni_basis
           FROM joined j
        ), priced AS (
         SELECT r.symbol,
            r.security_id,
            r.date,
            r.close,
            r.grain,
            r.quote_currency,
            r.reporting_currency,
            r.eps,
            r.revenue,
            r.equity,
            r.fcf,
            r.net_income,
            r.shares,
            r.assets,
            r.metric_currency,
            r.report_currency,
            r.eps_basis,
            r.revenue_basis,
            r.ni_basis,
                CASE
                    WHEN r.report_currency = 'USD'::text THEN 1::numeric
                    ELSE fr.usd_per_unit
                END AS report_usd,
                CASE
                    WHEN r.quote_currency = 'USD'::text THEN 1::numeric
                    ELSE fq.usd_per_unit
                END AS quote_usd
           FROM resolved r
             LEFT JOIN fx fr ON fr.currency_code = r.report_currency AND r.date >= fr.as_of AND (fr.next_as_of IS NULL OR r.date < fr.next_as_of)
             LEFT JOIN fx fq ON fq.currency_code = r.quote_currency AND r.date >= fq.as_of AND (fq.next_as_of IS NULL OR r.date < fq.next_as_of)
        ), converted AS (
         SELECT p.symbol,
            p.security_id,
            p.date,
            p.close,
            -- THE PRICE BEFORE A BUSINESS WAS SPUN OFF, AS IT WAS. The provider lowers it by the part
            -- that left, and the profit of the time still counts that part.
            p.close * COALESCE(( SELECT round(exp(sum(ln(a.value))), 8)
                   FROM market.security_corporate_action a
                  WHERE a.security_id = p.security_id AND a.kind = 'split'::text AND a.ex_date > p.date AND a.ex_date <= CURRENT_DATE AND a.value > 0::numeric AND NOT market.is_share_split(a.value)), 1::numeric) AS close_then,
            p.grain,
            p.quote_currency,
            p.reporting_currency,
            p.eps,
            p.revenue,
            p.equity,
            p.fcf,
            p.net_income,
            p.shares,
            p.assets,
            p.metric_currency,
            p.report_currency,
            p.report_usd,
            p.quote_usd,
            p.eps_basis,
            p.revenue_basis,
            p.ni_basis,
            p.report_currency IS NOT NULL AND p.quote_currency IS NOT NULL AND p.report_currency = p.quote_currency AS same_currency,
            p.report_currency IS NOT NULL AND p.quote_currency IS NOT NULL AND p.report_currency <> p.quote_currency AND p.report_usd IS NOT NULL AND p.quote_usd IS NOT NULL AND p.quote_usd > 0::numeric AS convertible,
                CASE
                    WHEN p.report_currency = p.quote_currency THEN 1::numeric
                    WHEN p.report_usd IS NOT NULL AND p.quote_usd IS NOT NULL AND p.quote_usd > 0::numeric THEN p.report_usd / p.quote_usd
                    ELSE NULL::numeric
                END AS fx
           FROM priced p
        )
 SELECT symbol,
    security_id,
    date,
    grain,
    close,
    report_currency,
    quote_currency,
    same_currency OR convertible AS currency_comparable,
    convertible AS fx_converted,
        CASE
            WHEN fx IS NOT NULL AND (eps * fx) > 0::numeric THEN round(close_then / (eps * fx), 4)
            ELSE NULL::numeric
        END AS pe_ratio,
        CASE
            WHEN fx IS NOT NULL AND revenue > 0::numeric AND shares > 0::numeric THEN round(close_then / (revenue * fx / shares), 4)
            ELSE NULL::numeric
        END AS ps_ratio,
        CASE
            WHEN fx IS NOT NULL AND equity > 0::numeric AND shares > 0::numeric THEN round(close_then / (equity * fx / shares), 4)
            ELSE NULL::numeric
        END AS pb_ratio,
        CASE
            WHEN fx IS NOT NULL AND fcf > 0::numeric AND shares > 0::numeric THEN round(close_then / (fcf * fx / shares), 4)
            ELSE NULL::numeric
        END AS price_to_fcf,
        CASE
            WHEN fx IS NOT NULL AND (eps * fx) > 0::numeric THEN round(eps * fx / close_then * 100::numeric, 4)
            ELSE NULL::numeric
        END AS earnings_yield_pct,
        CASE
            WHEN fx IS NOT NULL AND fcf > 0::numeric AND shares > 0::numeric THEN round(fcf * fx / shares / close_then * 100::numeric, 4)
            ELSE NULL::numeric
        END AS fcf_yield_pct,
        CASE
            WHEN revenue > 0::numeric AND revenue_basis = ni_basis THEN round(net_income / revenue * 100::numeric, 4)
            ELSE NULL::numeric
        END AS net_margin_pct,
        CASE
            WHEN equity > 0::numeric THEN round(net_income / equity * 100::numeric, 4)
            ELSE NULL::numeric
        END AS roe_pct,
        CASE
            WHEN assets > 0::numeric THEN round(net_income / assets * 100::numeric, 4)
            ELSE NULL::numeric
        END AS roa_pct,
    eps_basis
   FROM converted;
