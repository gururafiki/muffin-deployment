-- ONE COMPANY CANNOT STOP EVERYONE'S FIGURES.
--
-- On 2026-12-27 every run that works out metrics failed from 18:44 with a division by zero. Meridian
-- (MRDN) has reverse-split five times, 1 for 810 billion together, and the factor that puts an old
-- figure on today's share was rounded to ten decimals: zero. A page of statements is worked out in one
-- statement, so nothing after it was worked out for anyone, and 90,000 statements queued up.
--
--   1. The factor keeps ten figures, so it is never zero. Past a million to one, figures per share and
--      share counts are left out: they say nothing about today's share.
--   2. A page that fails is worked out again one company at a time. The company that fails is set aside in
--      `market.derivation_failure` with its error, and the others go on. This was the third time: an
--      unknown currency (20261024160000) and two rows for one key (20261025100100) did the same.
--   3. `data_defect` counts the companies set aside, so the alert "A data-correctness invariant is
--      broken" names it within the hour, instead of a failed run among the runs a restart stopped.
--
-- Guarded by tests/one-company-cannot-stop-the-figures.sql.

create table if not exists market.derivation_failure (
  security_id uuid primary key references market.security (security_id) on delete cascade,
  failed_at   timestamptz not null default now(),
  error       text not null,
  statements  integer not null
);
comment on table market.derivation_failure is
  'Companies whose metrics could not be worked out: set aside by derive_security_metrics so the others go on. Emptied when a company is worked out again.';
alter table market.derivation_failure enable row level security;
revoke all on market.derivation_failure from public, anon, authenticated;
grant select on market.derivation_failure to metrics_ro;
grant select, insert, update, delete on market.derivation_failure to ingest_rw, service_role;

CREATE OR REPLACE FUNCTION market.share_split_factor(p_security_id uuid, p_since date, p_receipt boolean DEFAULT false)
 RETURNS numeric
 LANGUAGE sql
 STABLE PARALLEL SAFE
AS $function$
  -- TEN FIGURES, NOT TEN DECIMALS: five reverse splits can multiply to 0.0000000000012, which ten
  -- decimals make zero.
  select coalesce(round(exp(sum(ln(a.value))), greatest(10, 10 - floor(sum(ln(a.value)) / ln(10.0))::integer)), 1)
    from market.security_corporate_action a
   where a.security_id = p_security_id and a.kind = 'split'
     and a.ex_date > p_since and a.ex_date <= current_date
     and market.is_share_split(a.value)
     -- A RECEIPT'S LARGE "SPLIT" changes how many shares it stands for, not the shares: TAL's 6 in 2017,
     -- Daqo's 5 in 2020. A stock dividend of a few per cent reaches both.
     and (not p_receipt or (a.value > 0.67 and a.value < 1.5))
$function$;

CREATE OR REPLACE FUNCTION market.worker_writes()
 RETURNS SETOF text
 LANGUAGE sql
 IMMUTABLE
AS $function$
  values
    -- Prices, FX, indices and returns.
    ('price_bar'), ('security_return'), ('security_price_span'), ('fx_rate'), ('index_return'),
    -- The universe: discovery, listings, symbology and promotion.
    ('venue_listing'), ('security_listing'), ('security'), ('security_identifier'),
    ('security_provider_symbol'), ('identifier_probe'), ('promotion_probe'), ('issuer'),
    ('fund_holding'),
    -- N-PORT's lookups, learned from filings.
    ('currency'), ('asset_category'), ('issuer_category'), ('coupon_kind'),
    -- Yahoo company data.
    ('security_profile'), ('security_officer'), ('security_fundamentals'), ('security_share_stats'),
    ('security_estimate'), ('security_taxonomy'), ('taxonomy_node'), ('security_corporate_action'),
    ('security_price_target'),
    -- Earnings, news, macro.
    ('earnings_calendar'), ('security_eps_history'), ('news_article'), ('news_security'),
    ('macro_observation'),
    -- SEC: filings, filers, facts, fiscal periods, insiders.
    ('security_filer'), ('security_filing'), ('filer_profile'), ('security_former_name'),
    ('sec_predecessor'), ('fiscal_calendar'), ('fiscal_period'), ('security_statement'),
    ('insider_trade'),
    -- Derived metrics.
    ('security_metric'), ('ttm_derivation'), ('derivation_failure'),
    -- Segments.
    ('security_segment'), ('segment_note_table'), ('edinet_document')
$function$;

-- A company merged into another takes no error with it.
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
    ('derivation_failure',        'own',   array[]::text[]),
    ('security_segment_spine',    'own',   array[]::text[])
$function$;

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

revoke all on function market.derive_metrics_page() from public;
grant execute on function market.derive_metrics_page() to service_role, ingest_rw;

CREATE OR REPLACE FUNCTION market.derive_security_metrics(p_limit integer DEFAULT NULL::integer)
 RETURNS integer
 LANGUAGE plpgsql
AS $function$
declare
  v_written integer := 0;
  v_error   text;
  company   record;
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

  begin
    v_written := market.derive_metrics_page();
    delete from market.derivation_failure f using _src s where f.security_id = s.security_id;
  exception when others then
    -- ONE COMPANY CANNOT STOP THE REST. A page is one statement, so a row nobody foresaw failed it, and
    -- every page after it, for every company: a currency the table did not know (2026-10-24), two rows
    -- for one key (2026-10-25), a share factor of zero (2026-12-27). The page is worked out again one
    -- company at a time. The one that fails is set aside with its error, and `data_defect` counts it,
    -- which raises an alert. A statement of it that changes is tried again; after a fix, set its
    -- `derived_at` to null. (A timeout is not caught here: it says nothing about a company.)
    raise warning 'a page of statements failed (%), so it is worked out one company at a time', sqlerrm;
    v_written := 0;
    create temporary table _page on commit drop as select * from _src;
    for company in select distinct security_id from _page order by 1 loop
      delete from _src;
      insert into _src select * from _page p where p.security_id = company.security_id;
      begin
        v_written := v_written + market.derive_metrics_page();
        delete from market.derivation_failure f where f.security_id = company.security_id;
      exception when others then
        get stacked diagnostics v_error = message_text;
        insert into market.derivation_failure (security_id, failed_at, error, statements)
        select company.security_id, now(), v_error, count(*) from _src
        on conflict (security_id) do update
          set failed_at = excluded.failed_at, error = excluded.error, statements = excluded.statements;
        update market.security_statement st
           set derived_at = now()
          from _src s
         where st.security_id = s.security_id and st.source_code = s.source_code and st.statement = s.statement
           and st.period_ending = s.period_ending and st.period_type = s.period_type;
      end;
    end loop;
    drop table _page;
  end;

  drop table _src;
  return v_written;
end;
$function$;

-- The view's columns are the same, so its grants stay.
create or replace view market.data_defect as
SELECT 'placeholder_cusip'::text AS defect,
    count(*) AS n,
    'security_identifier rows with the all-zero CUSIP placeholder'::text AS detail
   FROM market.security_identifier
  WHERE security_identifier.kind_code = 'cusip'::text AND security_identifier.value = '000000000'::text
UNION ALL
 SELECT 'placeholder_isin'::text AS defect,
    count(*) AS n,
    'security_identifier rows with the all-zero ISIN placeholder'::text AS detail
   FROM market.security_identifier
  WHERE security_identifier.kind_code = 'isin'::text AND security_identifier.value = '000000000000'::text
UNION ALL
 SELECT 'duplicate_constituents'::text AS defect,
    COALESCE(sum(q.rows_ - q.distinct_), 0::numeric) AS n,
    'sector_constituents rows beyond one per security, across ALL sectors'::text AS detail
   FROM ( SELECT sector_constituents.sector_id,
            count(*) AS rows_,
            count(DISTINCT sector_constituents.security_id) AS distinct_
           FROM market.sector_constituents
          GROUP BY sector_constituents.sector_id) q
UNION ALL
 SELECT 'returns_at_minus_100'::text AS defect,
    count(*) AS n,
    'performance rows at exactly -100% — a zero close became a total loss'::text AS detail
   FROM market.performance
  WHERE performance.scope = 'instrument'::text AND performance.change_pct = '-100'::integer::numeric
UNION ALL
 SELECT 'frozen_series'::text AS defect,
    count(*) AS n,
    'symbols whose FRESH refresh is 0.00% on every period it produced (3+ periods)'::text AS detail
   FROM ( SELECT performance.scope_id
           FROM market.performance
          WHERE performance.scope = 'instrument'::text AND performance.as_of > (now() - '2 days'::interval)
          GROUP BY performance.scope_id
         HAVING count(*) FILTER (WHERE performance.change_pct = 0::numeric) >= 3 AND count(*) FILTER (WHERE performance.change_pct IS NOT NULL AND performance.change_pct <> 0::numeric) = 0) q
UNION ALL
 SELECT 'country_with_no_symbols'::text AS defect,
    count(*) AS n,
    'countries with 20+ equities and not one provider symbol'::text AS detail
   FROM ( SELECT s.country_iso2
           FROM market.security s
          WHERE s.security_type_code = 'equity'::text AND s.country_iso2 IS NOT NULL
          GROUP BY s.country_iso2
         HAVING count(*) >= 20 AND NOT (EXISTS ( SELECT 1
                   FROM market.security s2
                  WHERE s2.country_iso2 = s.country_iso2 AND ((EXISTS ( SELECT 1
                           FROM market.security_provider_symbol sp
                          WHERE sp.security_id = s2.security_id)) OR (EXISTS ( SELECT 1
                           FROM market.security_identifier i
                          WHERE i.security_id = s2.security_id AND i.kind_code = 'ticker'::text)))))) q
UNION ALL
 SELECT 'extreme_1y_returns'::text AS defect,
    count(*) AS n,
    'GAUGE not an invariant: 1y returns >= +1000%, expected non-zero and stable'::text AS detail
   FROM market.performance
  WHERE performance.scope = 'instrument'::text AND performance.period = '1y'::text AND performance.change_pct >= 1000::numeric
UNION ALL
 SELECT 'figures_set_aside'::text AS defect,
    count(*) AS n,
    'companies whose figures could not be worked out; market.derivation_failure has each one''s error'::text AS detail
   FROM market.derivation_failure;
