-- A bank's net interest income and its other income are read, and its revenue is their sum.
--
-- WHY. Most US banks tag no total. Of 302 banks among SEC's filers, the reader served the fees as
-- revenue where a bank tags its contract revenue (Fifth Third: 577m for 2023, of 8.7bn), and nothing
-- where it tags none. Over their stored answers: 499 yearly and 1,332 quarterly figures of the first
-- kind, none of them right, and 3,066 yearly and 10,513 quarterly periods of the second.
--
-- The sum of the two lines is a median 2% from Yahoo's revenue for the same bank and period (Yahoo
-- leaves some gains out). Where a bank states a total as well and the two differ, the sum is right or
-- closer in 123 of 130 figures. muffin-ingest adds them (`sec_facts.bank_revenue`); it finds the two
-- tags through this table, so its half does nothing until this one is applied.
--
-- Both lines are kept as figures of their own. Yahoo states the first under the same name.

insert into market.metric (code, name, category, unit, is_derived, sort_order, is_flow, notes) values
  ('net_interest_income', 'Net interest income', 'income_statement', 'currency', false, 12, true,
   'What a lender earns in interest less what it pays'),
  ('noninterest_income', 'Non-interest income', 'income_statement', 'currency', false, 14, true,
   'A lender''s fees, trading and other income')
on conflict (code) do update set name = excluded.name, category = excluded.category,
  unit = excluded.unit, sort_order = excluded.sort_order, is_flow = excluded.is_flow,
  notes = excluded.notes;

insert into market.xbrl_fact_concept (metric_code, taxonomy, concept, priority, unit) values
  ('net_interest_income', 'us-gaap', 'InterestIncomeExpenseNet', 100, 'USD'),
  ('noninterest_income',  'us-gaap', 'NoninterestIncome', 100, 'USD')
on conflict (metric_code, taxonomy, concept) do update
  set priority = excluded.priority, unit = excluded.unit;

-- `sec-xbrl-ytd` carries the same lines as `sec-xbrl`: a quarter computed from year-to-date facts.
insert into market.metric_source_field (metric_code, source_code, statement, field) values
  ('net_interest_income', 'sec-xbrl',     'income', 'net_interest_income'),
  ('net_interest_income', 'sec-xbrl-ytd', 'income', 'net_interest_income'),
  ('net_interest_income', 'yfinance',     'income', 'net_interest_income'),
  ('noninterest_income',  'sec-xbrl',     'income', 'noninterest_income'),
  ('noninterest_income',  'sec-xbrl-ytd', 'income', 'noninterest_income')
on conflict (metric_code, source_code) do update
  set statement = excluded.statement, field = excluded.field;
