-- Four lines are read from SEC's company facts under the names that mean them, and Yahoo's two debt
-- and asset lines go where they belong.
--
-- WHY. A line is resolved through an ordered list of tags, and the order had never been measured. Each
-- figure below was compared with Yahoo's for the same company and year, over 1,975 filers' stored
-- answers (2026-12-27):
--
--   depreciation     `Depreciation` ranked first, though the line is depreciation AND amortisation.
--                    Where a filer states both, the full figure is Yahoo's 2,063 times and the partial
--                    one 22. Right: 1,702 of 7,253 -> about 5,300.
--   net income and   IFRS filers' were read with the minority owners' share in them, US filers' without.
--   total equity     Owners' share right 222 to 4, and 216 to 4.
--   short-term debt  Only the part of long-term debt falling due was read: no commercial paper, no bank
--                    loan. Right: 1,581 -> 3,278, and none stated for 44 instead of 1,914.
--   cost of revenue  `CostOfRevenue` is the whole; it is right 33 to 13 where a filer states both.
--
-- `fact_priority` IS THE COMPANY-FACTS READER'S OWN ORDER for a tag the two readers share. The segment
-- readers keep `priority`: what a business line's depreciation means is a different question.
--
-- The sums (depreciation plus amortisation of intangibles; the parts of current debt) are made in
-- muffin-ingest (`sec_facts.SUMS`), per filing, and rank between the names of the whole and of a part.
--
-- LONG-LIVED ASSETS ARE NOT ALL NON-CURRENT ONES. Yahoo's `total_non_current_assets` was served as
-- "long-lived assets" beside a filing's own figure a third its size. It becomes a line of its own.
-- And Yahoo's current debt was read with leases in it, beside a long-term debt without them.

alter table market.xbrl_concept add column if not exists fact_priority integer;
comment on column market.xbrl_concept.fact_priority is
  'The rank the company-facts reader gives this tag, where it differs from the one the segment readers use (priority).';

update market.xbrl_concept c set fact_priority = v.rank
  from (values
    ('depreciation',    'us-gaap',   'Depreciation',                              60),
    ('depreciation',    'us-gaap',   'DepreciationDepletionAndAmortization',      95),
    ('depreciation',    'ifrs-full', 'DepreciationAndAmortisationExpense',        90),
    ('net_income',      'ifrs-full', 'ProfitLossAttributableToOwnersOfParent',   110),
    ('total_equity',    'ifrs-full', 'EquityAttributableToOwnersOfParent',       110),
    ('cost_of_revenue', 'us-gaap',   'CostOfRevenue',                            110)
  ) v (metric_code, taxonomy, concept, rank)
 where c.metric_code = v.metric_code and c.taxonomy = v.taxonomy and c.concept = v.concept;

insert into market.metric (code, name, category, unit, is_derived, sort_order, is_flow, notes)
select 'noncurrent_assets', 'Non-current assets', category, unit, false, sort_order, is_flow,
       'Everything held for more than a year: goodwill, investments and property together'
  from market.metric where code = 'long_lived_assets'
on conflict (code) do nothing;
update market.metric set notes = 'What falls due within a year: loans, notes and the current part of long-term debt; leases are not counted'
 where code = 'short_term_debt';

insert into market.xbrl_fact_concept (metric_code, taxonomy, concept, priority, unit) values
  ('depreciation', 'us-gaap', 'DepreciationAmortizationAndAccretionNet', 100, 'USD'),
  ('depreciation', 'us-gaap', 'DepreciationAndAmortization', 90, 'USD'),
  ('depreciation', 'ifrs-full', 'AdjustmentsForDepreciationAndAmortisationExpense', 100, 'USD'),
  ('depreciation', 'ifrs-full', 'AdjustmentsForDepreciationAndAmortisationExpenseAndImpairmentLossReversalOfImpairmentLossRecognisedInProfitOrLoss', 80, 'USD'),
  ('net_income', 'us-gaap', 'ProfitLoss', 70, 'USD'),
  ('short_term_debt', 'us-gaap', 'DebtCurrent', 110, 'USD'),
  ('short_term_debt', 'us-gaap', 'LongTermDebtAndCapitalLeaseObligationsCurrent', 95, 'USD'),
  ('short_term_debt', 'us-gaap', 'ShortTermBorrowings', 90, 'USD'),
  ('short_term_debt', 'us-gaap', 'CommercialPaper', 80, 'USD'),
  ('short_term_debt', 'us-gaap', 'OtherShortTermBorrowings', 75, 'USD'),
  ('short_term_debt', 'us-gaap', 'NotesPayableCurrent', 60, 'USD'),
  ('short_term_debt', 'us-gaap', 'LinesOfCreditCurrent', 50, 'USD'),
  ('short_term_debt', 'ifrs-full', 'CurrentBorrowingsAndCurrentPortionOfNoncurrentBorrowings', 110, 'USD'),
  ('short_term_debt', 'ifrs-full', 'ShorttermBorrowings', 90, 'USD'),
  ('noncurrent_assets', 'us-gaap', 'AssetsNoncurrent', 100, 'USD'),
  ('noncurrent_assets', 'ifrs-full', 'NoncurrentAssets', 100, 'USD')
on conflict (metric_code, taxonomy, concept) do update
  set priority = excluded.priority, unit = excluded.unit;

insert into market.metric_source_field (metric_code, source_code, statement, field) values
  ('noncurrent_assets', 'sec-xbrl', 'balance', 'noncurrent_assets'),
  ('noncurrent_assets', 'yfinance', 'balance', 'total_non_current_assets')
on conflict (metric_code, source_code) do update
  set statement = excluded.statement, field = excluded.field;
delete from market.metric_source_field where metric_code = 'long_lived_assets' and source_code = 'yfinance';
update market.metric_source_field set field = 'current_debt'
 where metric_code = 'short_term_debt' and source_code = 'yfinance';

-- WHAT YAHOO'S ROWS ALREADY DERIVED, moved in place: re-deriving 330,000 balance sheets for two lines
-- would take the derivation most of an hour.
update market.security_metric set metric_code = 'noncurrent_assets', fetched_at = now()
 where metric_code = 'long_lived_assets' and source_code = 'yfinance';

create temporary table _debt on commit drop as
select m.security_id, m.period_type, m.as_of,
       case when jsonb_typeof(st.data -> 'current_debt') = 'number'
            then (st.data ->> 'current_debt')::numeric end as stated
  from market.security_metric m
  join market.security_statement st
    on st.security_id = m.security_id and st.source_code = 'yfinance' and st.statement = 'balance'
   and st.period_ending = m.as_of and st.period_type = m.period_type
 where m.metric_code = 'short_term_debt' and m.source_code = 'yfinance'
   and m.value is distinct from (st.data ->> 'current_debt')::numeric;

update market.security_metric m set value = d.stated, fetched_at = now()
  from _debt d
 where d.stated is not null and m.metric_code = 'short_term_debt' and m.source_code = 'yfinance'
   and m.security_id = d.security_id and m.period_type = d.period_type and m.as_of = d.as_of;
delete from market.security_metric m using _debt d
 where d.stated is null and m.metric_code = 'short_term_debt' and m.source_code = 'yfinance'
   and m.security_id = d.security_id and m.period_type = d.period_type and m.as_of = d.as_of;

update market.security_metric t set value = l.value + coalesce(s.value, 0), fetched_at = now()
  from _debt d
  join market.security_metric l
    on l.security_id = d.security_id and l.period_type = d.period_type and l.as_of = d.as_of
   and l.metric_code = 'long_term_debt'
  left join market.security_metric s
    on s.security_id = d.security_id and s.period_type = d.period_type and s.as_of = d.as_of
   and s.metric_code = 'short_term_debt'
 where t.metric_code = 'total_debt' and t.source_code = 'derived'
   and t.security_id = d.security_id and t.period_type = d.period_type and t.as_of = d.as_of
   and t.value is distinct from l.value + coalesce(s.value, 0);
