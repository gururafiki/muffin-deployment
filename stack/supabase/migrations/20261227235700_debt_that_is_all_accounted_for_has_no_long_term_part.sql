-- A COMPANY WHOSE DEBT IS ALL SHORT-TERM, OR ALL LEASES, HAS A TOTAL.
--
-- Total debt is long-term plus short-term debt, worked out from the long-term line. Yahoo leaves that
-- line out where there is none, so the newest year of about 2,700 companies showed no total debt: 1,338
-- whose debt is all current, and 1,351 with leases and no borrowings (leases are not counted as debt
-- here). Measured 2026-12-27 on Yahoo's own `total_debt`, which its other lines account for in full.
--
-- Where something is left over (1,012 yearly statements with a current part, 733 without) nothing is
-- read: the remainder equals the long-term debt in only 83% of the statements that state both.
--
-- `market.lines_to_read` holds this rule and the one for revenue (migration 20261227235500), which
-- moves here from inside the derivation. Guarded by
-- tests/debt-that-is-all-accounted-for-has-no-long-term-part.sql.

CREATE OR REPLACE FUNCTION market.lines_to_read(p_source text, p_statement text, p_data jsonb)
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE PARALLEL SAFE
AS $function$
  -- A statement's lines as the derivation reads them: Yahoo's own, and the two it leaves out where its
  -- other lines settle them. The stored statement is never changed.
  select case
    when p_source <> 'yfinance' then p_data
    -- NO TOTAL REVENUE: one company in nine, mostly small Japanese and Korean ones. Gross profit plus
    -- cost of revenue comes to the total in 99.9% of the statements that state it, operating
    -- revenue alone in 99.6%. A stated total always wins, zero included.
    when p_statement = 'income' and jsonb_typeof(p_data -> 'total_revenue') is distinct from 'number' then
      p_data || jsonb_build_object('total_revenue', coalesce(
        market.stated(p_data, 'gross_profit') + market.stated(p_data, 'cost_of_revenue'),
        market.stated(p_data, 'operating_revenue')))
    -- NO LONG-TERM DEBT LINE, and leases and current debt already account for all of the debt: there is
    -- none. Where something is left over it is not said what, so nothing is read.
    when p_statement = 'balance' and jsonb_typeof(p_data -> 'long_term_debt') is distinct from 'number'
         and abs(market.stated(p_data, 'total_debt') - coalesce(market.stated(p_data, 'capital_lease_obligations'), 0)
                 - coalesce(market.stated(p_data, 'current_debt'), 0)) <= 0.01 * market.stated(p_data, 'total_debt')
      then p_data || '{"long_term_debt": 0}'::jsonb
    else p_data end
$function$;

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
         market.lines_to_read(st.source_code, st.statement, st.data) as data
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

-- The statements this changes, once.
update market.security_statement st
   set derived_at = null
 where st.source_code = 'yfinance'
   and st.statement = 'balance'
   and st.derived_at is not null
   and jsonb_typeof(st.data -> 'long_term_debt') is distinct from 'number'
   and jsonb_typeof(market.lines_to_read(st.source_code, st.statement, st.data) -> 'long_term_debt') = 'number';
