-- A LINE A STATEMENT DROPS IS WITHDRAWN FROM THE SERVED FIGURES.
--
-- `derive_metrics_page` inserts and updates the lines a statement states. Nothing took back a line an
-- earlier reading of the same statement stated and the newest does not, so its figure stayed served
-- under that source, and no other source's could replace it, being of a lower rank. Measured
-- 2026-12-31 over one company in 32: 56 such figures of the SEC's, depreciation among them, and six of
-- the seven depreciation figures Yahoo also states differ from Yahoo's. (A figure whose whole statement
-- is gone is another case: `security_statement_retract` takes those, and what the old system left
-- behind stays, by the decision of 2026-12-31.)
--
-- The accounts read from Japanese, Korean and Indian reports would do this routinely: a name Yahoo's
-- newer years refute for a company is dropped from every year at once.
--
-- So the page first deletes the lines its statements no longer state, with the free cash flow and total
-- debt worked out from them, and asks the other sources' statements of that day again.
--
-- THE REPAIR AT THE END puts the statements that hold such a figure back in the queue. It is run once.
-- Guard: `tests/a-line-a-statement-drops-is-withdrawn.sql`.

CREATE OR REPLACE FUNCTION market.derive_metrics_page()
 RETURNS integer
 LANGUAGE plpgsql
AS $function$
-- Works out the metrics of the statements in the temporary table `_src`, which
-- `market.derive_security_metrics` fills, and marks them done.
declare
  v_written integer := 0;
  v_extra   integer := 0;
begin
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
  -- A SHARE THAT STANDS FOR A MILLION OLD ONES SAYS NOTHING ABOUT THEM. Meridian (MRDN) has reverse-split
  -- five times, 1 for 810 billion together, so its loss of two cents a share in 2011 would read as 16
  -- billion. Its figures per share and share counts are left out, and any stated before are withdrawn.
  update _src set share_factor = null
   where statement = 'income' and (share_factor < 0.000001 or share_factor > 1000000);
  delete from market.security_metric m
   using _src src, market.metric c
   where src.statement = 'income' and src.share_factor is null
     and c.code = m.metric_code and c.share_count_power <> 0
     and m.security_id = src.security_id and m.period_type = src.metric_period_type
     and m.as_of = src.period_ending and m.source_code = src.source_code;

  -- A LINE THE STATEMENT NO LONGER STATES IS WITHDRAWN, with what was worked out from it. A re-read
  -- drops a line when its name turns out to mean another thing, and an upsert cannot take the old
  -- figure back (migration 20261231110000). The other sources' statements of that day are asked again,
  -- so a figure one of them states takes its place.
  with gone as (
    delete from market.security_metric m
     using _src src
      join market.metric_source_field f
        on f.source_code = src.source_code and f.statement = src.statement
     where jsonb_typeof(src.data -> f.field) is distinct from 'number'
       and m.security_id = src.security_id
       and m.source_code = src.source_code
       and m.metric_code = f.metric_code
       and m.period_type = src.metric_period_type
       and m.as_of       = src.period_ending
    returning m.security_id, m.metric_code, m.period_type, m.as_of
  ),
  worked_out as (
    delete from market.security_metric d
     using gone g
     where d.security_id = g.security_id
       and d.period_type = g.period_type
       and d.as_of       = g.as_of
       and d.source_code = 'derived'
       and ((d.metric_code = 'free_cash_flow'
             and g.metric_code in ('operating_cash_flow', 'capital_expenditure'))
         or (d.metric_code = 'total_debt'
             and g.metric_code in ('long_term_debt', 'short_term_debt')))
    returning d.security_id
  ),
  asked_again as (
    update market.security_statement st
       set derived_at = null
      from (select distinct security_id, period_type, as_of from gone) g
     where st.security_id   = g.security_id
       and st.period_ending = g.as_of
       and case when lower(coalesce(st.period_type, 'annual')) in ('fy', 'annual') then 'annual'
                when lower(st.period_type) like 'q%' then 'quarter'
                else lower(st.period_type) end = g.period_type
       and st.derived_at is not null
    returning st.security_id
  )
  delete from market.ttm_derivation t
   where t.security_id in (select security_id from gone
                           union select security_id from worked_out
                           union select security_id from asked_again);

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
      and (coalesce(m.share_count_power, 0) = 0 or src.share_factor is not null)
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
  return v_written;
end;
$function$;

-- The statements with a figure served that they no longer state.
update market.security_statement st
   set derived_at = null
 where st.derived_at is not null
   and exists (
     select 1
       from market.metric_source_field f
       join market.security_metric m
         on m.metric_code = f.metric_code
        and m.security_id = st.security_id
        and m.as_of       = st.period_ending
        and m.source_code = st.source_code
        and m.period_type = case when lower(coalesce(st.period_type, 'annual')) in ('fy', 'annual') then 'annual'
                                 when lower(st.period_type) like 'q%' then 'quarter'
                                 else lower(st.period_type) end
      where f.source_code = st.source_code and f.statement = st.statement
        and jsonb_typeof(market.lines_to_read(st.source_code, st.statement, st.data) -> f.field)
              is distinct from 'number');
