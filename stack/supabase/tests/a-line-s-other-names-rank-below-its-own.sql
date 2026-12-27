-- A LINE'S OTHER NAMES RANK BELOW ITS OWN (migration 20261227140000).
--
-- The company-facts reader takes, per line and period, the highest-ranked tag a filer states. So a
-- fallback at the main tag's rank would replace figures already right, by whichever was filed last;
-- and one tag naming two lines makes the reader refuse the whole vocabulary, and with it every filer.

\set ON_ERROR_STOP on

begin;

do $$
declare
  got text;
begin
  select string_agg(taxonomy || ':' || concept, ', ') into got
    from (select taxonomy, concept
            from (select metric_code, taxonomy, concept from market.xbrl_concept
                  union select metric_code, taxonomy, concept from market.xbrl_fact_concept) v
           group by taxonomy, concept having count(distinct metric_code) > 1) d;
  if got is not null then
    raise exception 'a tag that names two lines stops the reader: %', got;
  end if;

  -- The tags the migration adds, against the best tag read for the line in the same taxonomy.
  with added (metric_code, taxonomy, concept) as (values
    ('capital_expenditure',  'us-gaap',   'PaymentsToAcquireProductiveAssets'),
    ('capital_expenditure',  'ifrs-full', 'PurchaseOfPropertyPlantAndEquipmentIntangibleAssetsOtherThanGoodwillInvestmentPropertyAndOtherNoncurrentAssets'),
    ('dividends_paid',       'us-gaap',   'PaymentsOfOrdinaryDividends'),
    ('dividends_paid',       'ifrs-full', 'DividendsPaidToEquityHoldersOfParentClassifiedAsFinancingActivities'),
    ('long_term_debt',       'us-gaap',   'LongTermDebtAndCapitalLeaseObligations'),
    ('long_term_debt',       'ifrs-full', 'LongtermBorrowings'),
    ('long_term_debt',       'us-gaap',   'LongTermNotesPayable'),
    ('cash_and_equivalents', 'us-gaap',   'Cash'),
    ('buyback',              'us-gaap',   'PaymentsForRepurchaseOfEquity'),
    ('revenue',              'us-gaap',   'RevenuesNetOfInterestExpense'),
    ('revenue',              'us-gaap',   'RealEstateRevenueNet'),
    ('revenue',              'us-gaap',   'RegulatedAndUnregulatedOperatingRevenue')
  ), every as (
    select metric_code, taxonomy, concept, priority from market.xbrl_concept
    union all select metric_code, taxonomy, concept, priority from market.xbrl_fact_concept
  )
  select string_agg(a.concept || coalesce(' at ' || e.priority, ' is not read'), ', ') into got
    from added a
    left join every e using (metric_code, taxonomy, concept)
   where e.priority is null
      or e.priority >= (select max(o.priority) from every o
                         where o.metric_code = a.metric_code and o.taxonomy = a.taxonomy);
  if got is not null then
    raise exception 'each added tag must be read, and below its line''s own: %', got;
  end if;

  -- Total debt counts what falls due this year, so every name for the long-term part goes before it
  -- (20261227180000).
  select string_agg(concept, ' > ' order by priority desc) into got
    from (select concept, priority from market.xbrl_concept
           where metric_code = 'long_term_debt' and taxonomy = 'us-gaap'
          union all select concept, priority from market.xbrl_fact_concept
           where metric_code = 'long_term_debt' and taxonomy = 'us-gaap') d;
  if got is distinct from 'LongTermDebtNoncurrent > LongTermDebtAndCapitalLeaseObligations'
                          || ' > LongTermNotesPayable > LongTermDebt' then
    raise exception 'long-term debt is read in this order: %', got;
  end if;
  raise notice 'ok  a line''s other names rank below its own';
end $$;

rollback;
