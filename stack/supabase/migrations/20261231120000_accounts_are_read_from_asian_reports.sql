-- JAPAN'S, KOREA'S AND INDIA'S YEARLY ACCOUNTS ARE READ FROM THE COMPANIES' OWN REPORTS
-- (the umbrella's docs/specs/2026-12-31-accounts-from-asian-reports.md; decided 2026-12-31, the user).
--
-- Outside the SEC every company's accounts came from Yahoo: four or five years. The yearly reports held
-- for the business lines state the whole accounts, 14 years of a Japanese company, 11 of a Korean one
-- and 8 of an Indian one. muffin-ingest's `facets.filed_accounts` reads them into `security_statement`
-- under the regulator's own source, which outranks Yahoo's line by line.
--
-- `accounts_line`   THE NAMES ARE DATA. One row is one way a regulator's reports state a line: every
--                   name of `needs`, and any of `adds`, added up, less `less`. The highest priority
--                   goes first. `refuted_by` says when Yahoo's figures for a company mean that the
--                   name is another line there: `any` difference, only a `far` one, or `never`.
-- `accounts_reader` The reader's version. Raising it reads every filer again.
-- `security_filer`  gains when, and by which version, a filer's accounts were last read.
--
-- SIGNS. A metric's outflow is negative. Japan states its payments negative; Korea and India state them
-- as positive amounts, hence -1.
--
-- `label_fiscal_periods` finds a year within 20 days of its end, not 10: 45 Japanese companies close on
-- the 20th or the 15th, which Yahoo dates by the month's last day. No stored row changes its label
-- (measured 2026-12-31).
--
-- Guard: `tests/accounts-are-read-from-asian-reports.sql`. Idempotent.

create table if not exists market.accounts_line (
  source_code text not null references market.data_source (code),
  metric_code text not null references market.metric (code),
  priority integer not null,
  needs text[] not null default '{}',
  adds text[] not null default '{}',
  less text[] not null default '{}',
  refuted_by text not null default 'far',
  as_of timestamptz not null default now(),
  primary key (source_code, metric_code, priority),
  constraint accounts_line_states_something check (cardinality(needs) + cardinality(adds) > 0),
  constraint accounts_line_refuted_by check (refuted_by in ('any', 'far', 'never'))
);
comment on table market.accounts_line is
  'How a regulator''s yearly reports state each line of the accounts: the sum of every name in `needs` '
  'and any in `adds`, less `less`, tried by priority, highest first. `refuted_by`: when Yahoo''s '
  'figures for a company show the name is another line there. Read by muffin-ingest''s '
  '`facets.filed_accounts`.';

create table if not exists market.accounts_reader (
  source_code text primary key references market.data_source (code),
  version integer not null,
  as_of timestamptz not null default now()
);
comment on table market.accounts_reader is
  'The version of the accounts reader per regulator. A filer read by an older one is read again.';

do $$
declare t text;
begin
  foreach t in array array['accounts_line', 'accounts_reader'] loop
    execute format('grant select on market.%I to service_role, ingest_rw, anon, authenticated, metrics_ro', t);
    execute format('grant insert, update, delete on market.%I to service_role', t);
    -- Control tables: the worker reads its own version and vocabulary and never writes them.
    execute format('revoke insert, update, delete, truncate on market.%I from ingest_rw', t);
    execute format('alter table market.%I enable row level security', t);
    execute format('drop policy if exists %I on market.%I', t || '_read', t);
    execute format('create policy %I on market.%I for select using (true)', t || '_read', t);
  end loop;
end $$;

alter table market.security_filer add column if not exists accounts_version integer;
alter table market.security_filer add column if not exists accounts_read_at timestamptz;
comment on column market.security_filer.accounts_version is
  'The `accounts_reader` version that last read this filer''s yearly accounts; null when none has.';

CREATE OR REPLACE FUNCTION market.label_fiscal_periods(p_security_ids uuid[])
 RETURNS integer
 LANGUAGE plpgsql
AS $function$
declare v_labelled integer := 0;
begin
  with matched as (
    select st.security_id, st.source_code, st.statement, st.period_ending, st.period_type,
           p.fiscal_year, p.fiscal_period, p.distance
      from market.security_statement st
      left join lateral (
        select fp.fiscal_year, fp.fiscal_period, abs(fp.period_end - st.period_ending) as distance
          from market.fiscal_period fp
          join market.fiscal_calendar fc on fc.security_id = fp.security_id and fc.regime = fp.regime
         where fp.security_id = st.security_id
           and fp.is_canonical
           -- The widest window, so the period index serves the range; the rule narrows it below.
           and fp.period_end between st.period_ending - 25 and st.period_ending + 25
           and abs(fp.period_end - st.period_ending)
               <= case when st.period_type = 'quarter' and fc.is_52_53_week then 25
                       -- A YEAR CLOSING ON THE 20TH: Yahoo dates it by the month's end, eleven days
                       -- later, and the report by its own day. Two years never end that close.
                       when st.period_type in ('annual', 'FY') then 20
                       else 10 end
           -- `FY` is the retired spelling of `annual` (2,259 rows until step 2b converts them).
           and fp.fiscal_period = any (case st.period_type
                                         when 'annual'  then array['FY']
                                         when 'FY'      then array['FY']
                                         when 'quarter' then array['Q1', 'Q2', 'Q3', 'Q4']
                                         when 'half'    then array['H1', 'H2']
                                       end)
         order by abs(fp.period_end - st.period_ending), fp.period_end desc
         limit 1) p on true
     where st.security_id = any (p_security_ids)),
  ranked as (
    select m.*,
           row_number() over (
             partition by m.security_id, m.source_code, m.statement, m.period_type,
                          m.fiscal_year, m.fiscal_period
             order by m.distance, m.period_ending desc) as nearest
      from matched m),
  wanted as (
    select r.security_id, r.source_code, r.statement, r.period_ending, r.period_type,
           case when r.distance <= 10 or r.nearest = 1 then r.fiscal_year end as fiscal_year,
           case when r.distance <= 10 or r.nearest = 1 then r.fiscal_period end as fiscal_period
      from ranked r)
  update market.security_statement st
     set fiscal_year = w.fiscal_year,
         fiscal_period = w.fiscal_period
    from wanted w
   where st.security_id   = w.security_id
     and st.source_code   = w.source_code
     and st.statement     = w.statement
     and st.period_ending = w.period_ending
     and st.period_type   = w.period_type
     and (st.fiscal_year, st.fiscal_period) is distinct from (w.fiscal_year, w.fiscal_period);
  get diagnostics v_labelled = row_count;
  return v_labelled;
end;
$function$;

insert into market.accounts_reader (source_code, version) values
  ('edinet', 1), ('dart', 1), ('nse', 1)
on conflict (source_code) do update set version = excluded.version, as_of = now()
  where market.accounts_reader.version < excluded.version;

insert into market.metric_source_field (metric_code, source_code, statement, field, sign) values
  ('revenue', 'edinet', 'income', 'revenue', 1),
  ('cost_of_revenue', 'edinet', 'income', 'cost_of_revenue', 1),
  ('gross_profit', 'edinet', 'income', 'gross_profit', 1),
  ('sga_expense', 'edinet', 'income', 'sga_expense', 1),
  ('rd_expense', 'edinet', 'income', 'rd_expense', 1),
  ('operating_income', 'edinet', 'income', 'operating_income', 1),
  ('pretax_income', 'edinet', 'income', 'pretax_income', 1),
  ('income_tax', 'edinet', 'income', 'income_tax', 1),
  ('net_income', 'edinet', 'income', 'net_income', 1),
  ('eps_basic', 'edinet', 'income', 'eps_basic', 1),
  ('eps_diluted', 'edinet', 'income', 'eps_diluted', 1),
  ('total_assets', 'edinet', 'balance', 'total_assets', 1),
  ('total_liabilities', 'edinet', 'balance', 'total_liabilities', 1),
  ('total_equity', 'edinet', 'balance', 'total_equity', 1),
  ('noncurrent_assets', 'edinet', 'balance', 'noncurrent_assets', 1),
  ('goodwill', 'edinet', 'balance', 'goodwill', 1),
  ('cash_and_equivalents', 'edinet', 'balance', 'cash_and_equivalents', 1),
  ('short_term_debt', 'edinet', 'balance', 'short_term_debt', 1),
  ('long_term_debt', 'edinet', 'balance', 'long_term_debt', 1),
  ('operating_cash_flow', 'edinet', 'cash', 'operating_cash_flow', 1),
  ('capital_expenditure', 'edinet', 'cash', 'capital_expenditure', 1),
  ('depreciation', 'edinet', 'cash', 'depreciation', 1),
  ('dividends_paid', 'edinet', 'cash', 'dividends_paid', 1),
  ('buyback', 'edinet', 'cash', 'buyback', 1),
  ('stock_based_comp', 'edinet', 'cash', 'stock_based_comp', 1),
  ('revenue', 'dart', 'income', 'revenue', 1),
  ('cost_of_revenue', 'dart', 'income', 'cost_of_revenue', 1),
  ('gross_profit', 'dart', 'income', 'gross_profit', 1),
  ('sga_expense', 'dart', 'income', 'sga_expense', 1),
  ('rd_expense', 'dart', 'income', 'rd_expense', 1),
  ('operating_income', 'dart', 'income', 'operating_income', 1),
  ('pretax_income', 'dart', 'income', 'pretax_income', 1),
  ('income_tax', 'dart', 'income', 'income_tax', 1),
  ('net_income', 'dart', 'income', 'net_income', 1),
  ('eps_basic', 'dart', 'income', 'eps_basic', 1),
  ('eps_diluted', 'dart', 'income', 'eps_diluted', 1),
  ('total_assets', 'dart', 'balance', 'total_assets', 1),
  ('total_liabilities', 'dart', 'balance', 'total_liabilities', 1),
  ('total_equity', 'dart', 'balance', 'total_equity', 1),
  ('noncurrent_assets', 'dart', 'balance', 'noncurrent_assets', 1),
  ('goodwill', 'dart', 'balance', 'goodwill', 1),
  ('cash_and_equivalents', 'dart', 'balance', 'cash_and_equivalents', 1),
  ('short_term_debt', 'dart', 'balance', 'short_term_debt', 1),
  ('long_term_debt', 'dart', 'balance', 'long_term_debt', 1),
  ('operating_cash_flow', 'dart', 'cash', 'operating_cash_flow', 1),
  ('capital_expenditure', 'dart', 'cash', 'capital_expenditure', -1),
  ('depreciation', 'dart', 'cash', 'depreciation', 1),
  ('dividends_paid', 'dart', 'cash', 'dividends_paid', -1),
  ('buyback', 'dart', 'cash', 'buyback', -1),
  ('stock_based_comp', 'dart', 'cash', 'stock_based_comp', 1),
  ('revenue', 'nse', 'income', 'revenue', 1),
  ('net_interest_income', 'nse', 'income', 'net_interest_income', 1),
  ('pretax_income', 'nse', 'income', 'pretax_income', 1),
  ('income_tax', 'nse', 'income', 'income_tax', 1),
  ('net_income', 'nse', 'income', 'net_income', 1),
  ('eps_basic', 'nse', 'income', 'eps_basic', 1),
  ('eps_diluted', 'nse', 'income', 'eps_diluted', 1),
  ('total_assets', 'nse', 'balance', 'total_assets', 1),
  ('total_liabilities', 'nse', 'balance', 'total_liabilities', 1),
  ('total_equity', 'nse', 'balance', 'total_equity', 1),
  ('noncurrent_assets', 'nse', 'balance', 'noncurrent_assets', 1),
  ('goodwill', 'nse', 'balance', 'goodwill', 1),
  ('cash_and_equivalents', 'nse', 'balance', 'cash_and_equivalents', 1),
  ('short_term_debt', 'nse', 'balance', 'short_term_debt', 1),
  ('long_term_debt', 'nse', 'balance', 'long_term_debt', 1),
  ('operating_cash_flow', 'nse', 'cash', 'operating_cash_flow', 1),
  ('capital_expenditure', 'nse', 'cash', 'capital_expenditure', -1),
  ('depreciation', 'nse', 'cash', 'depreciation', 1),
  ('dividends_paid', 'nse', 'cash', 'dividends_paid', -1),
  ('buyback', 'nse', 'cash', 'buyback', -1),
  ('stock_based_comp', 'nse', 'cash', 'stock_based_comp', 1)
on conflict (metric_code, source_code) do update
  set statement = excluded.statement, field = excluded.field, sign = excluded.sign;

delete from market.accounts_line where source_code in ('edinet', 'dart', 'nse');
insert into market.accounts_line (source_code, metric_code, priority, needs, adds, less, refuted_by) values
  ('edinet', 'revenue', 100, array['RevenueIFRSSummaryOfBusinessResults'], '{}', '{}', 'far'),
  ('edinet', 'revenue', 99, array['NetSalesIFRSSummaryOfBusinessResults'], '{}', '{}', 'far'),
  ('edinet', 'revenue', 98, array['OperatingRevenuesIFRSSummaryOfBusinessResults'], '{}', '{}', 'far'),
  ('edinet', 'revenue', 97, array['RevenuesUSGAAPSummaryOfBusinessResults'], '{}', '{}', 'far'),
  ('edinet', 'revenue', 96, array['NetSalesSummaryOfBusinessResults'], '{}', '{}', 'far'),
  ('edinet', 'revenue', 95, array['OperatingRevenue1SummaryOfBusinessResults'], '{}', '{}', 'far'),
  ('edinet', 'revenue', 94, array['OperatingRevenue2SummaryOfBusinessResults'], '{}', '{}', 'far'),
  ('edinet', 'revenue', 93, array['NetSalesOfCompletedConstructionContractsSummaryOfBusinessResults'], '{}', '{}', 'far'),
  ('edinet', 'revenue', 92, array['GrossOperatingRevenueSummaryOfBusinessResults'], '{}', '{}', 'far'),
  ('edinet', 'revenue', 91, array['BusinessRevenueSummaryOfBusinessResults'], '{}', '{}', 'far'),
  ('edinet', 'revenue', 90, array['RevenueIFRS'], '{}', '{}', 'far'),
  ('edinet', 'revenue', 89, array['NetSalesIFRS'], '{}', '{}', 'far'),
  ('edinet', 'revenue', 88, array['OperatingRevenuesIFRS'], '{}', '{}', 'far'),
  ('edinet', 'revenue', 87, array['NetSales'], '{}', '{}', 'far'),
  ('edinet', 'revenue', 86, array['OperatingRevenue1'], '{}', '{}', 'far'),
  ('edinet', 'revenue', 85, array['OperatingRevenue2'], '{}', '{}', 'far'),
  ('edinet', 'revenue', 84, array['OperatingRevenueRWY'], '{}', '{}', 'far'),
  ('edinet', 'cost_of_revenue', 100, array['CostOfSalesIFRS'], '{}', '{}', 'far'),
  ('edinet', 'cost_of_revenue', 99, array['CostOfSales'], '{}', '{}', 'far'),
  ('edinet', 'cost_of_revenue', 98, array['OperatingCost'], '{}', '{}', 'far'),
  ('edinet', 'cost_of_revenue', 97, array['OperatingExpensesAndCostOfSalesOfTransportationRWY'], '{}', '{}', 'far'),
  ('edinet', 'gross_profit', 100, array['GrossProfitIFRS'], '{}', '{}', 'far'),
  ('edinet', 'gross_profit', 99, array['GrossProfit'], '{}', '{}', 'far'),
  ('edinet', 'sga_expense', 100, array['SellingGeneralAndAdministrativeExpensesIFRS'], '{}', '{}', 'never'),
  ('edinet', 'sga_expense', 99, array['SellingGeneralAndAdministrativeExpenses'], '{}', '{}', 'never'),
  ('edinet', 'rd_expense', 100, array['ResearchAndDevelopmentExpensesIFRS'], '{}', '{}', 'any'),
  ('edinet', 'rd_expense', 99, array['ResearchAndDevelopmentExpensesResearchAndDevelopmentActivities'], '{}', '{}', 'any'),
  ('edinet', 'rd_expense', 98, array['ResearchAndDevelopmentExpensesSGA'], '{}', '{}', 'any'),
  ('edinet', 'rd_expense', 97, array['ResearchAndDevelopmentExpensesIncludedInGeneralAndAdministrativeExpensesAndManufacturingCostForCurrentPeriod'], '{}', '{}', 'any'),
  ('edinet', 'operating_income', 100, array['OperatingProfitLossIFRS'], '{}', '{}', 'far'),
  ('edinet', 'operating_income', 99, array['OperatingProfitLossIFRSSummaryOfBusinessResults'], '{}', '{}', 'far'),
  ('edinet', 'operating_income', 98, array['OperatingIncome'], '{}', '{}', 'far'),
  ('edinet', 'pretax_income', 100, array['ProfitLossBeforeTaxIFRS'], '{}', '{}', 'far'),
  ('edinet', 'pretax_income', 99, array['ProfitLossBeforeTaxIFRSSummaryOfBusinessResults'], '{}', '{}', 'far'),
  ('edinet', 'pretax_income', 98, array['ProfitLossBeforeTaxUSGAAPSummaryOfBusinessResults'], '{}', '{}', 'far'),
  ('edinet', 'pretax_income', 97, array['IncomeBeforeIncomeTaxes'], '{}', '{}', 'far'),
  ('edinet', 'income_tax', 100, array['IncomeTaxExpenseIFRS'], '{}', '{}', 'far'),
  ('edinet', 'income_tax', 99, array['IncomeTaxes'], '{}', '{}', 'far'),
  ('edinet', 'net_income', 100, array['ProfitLossAttributableToOwnersOfParentIFRS'], '{}', '{}', 'far'),
  ('edinet', 'net_income', 99, array['ProfitLossAttributableToOwnersOfParentIFRSSummaryOfBusinessResults'], '{}', '{}', 'far'),
  ('edinet', 'net_income', 98, array['NetIncomeLossAttributableToOwnersOfParentUSGAAPSummaryOfBusinessResults'], '{}', '{}', 'far'),
  ('edinet', 'net_income', 97, array['ProfitLossAttributableToOwnersOfParent'], '{}', '{}', 'far'),
  ('edinet', 'net_income', 96, array['ProfitLossAttributableToOwnersOfParentSummaryOfBusinessResults'], '{}', '{}', 'far'),
  ('edinet', 'net_income', 95, array['NetIncomeLossSummaryOfBusinessResults'], '{}', '{}', 'far'),
  ('edinet', 'net_income', 94, array['ProfitLoss'], '{}', '{}', 'far'),
  ('edinet', 'eps_basic', 100, array['BasicEarningsLossPerShareIFRS'], '{}', '{}', 'far'),
  ('edinet', 'eps_basic', 99, array['BasicEarningsLossPerShareIFRSSummaryOfBusinessResults'], '{}', '{}', 'far'),
  ('edinet', 'eps_basic', 98, array['BasicEarningsLossPerShareUSGAAPSummaryOfBusinessResults'], '{}', '{}', 'far'),
  ('edinet', 'eps_basic', 97, array['BasicEarningsLossPerShareSummaryOfBusinessResults'], '{}', '{}', 'far'),
  ('edinet', 'eps_diluted', 100, array['DilutedEarningsLossPerShareIFRS'], '{}', '{}', 'far'),
  ('edinet', 'eps_diluted', 99, array['DilutedEarningsLossPerShareIFRSSummaryOfBusinessResults'], '{}', '{}', 'far'),
  ('edinet', 'eps_diluted', 98, array['DilutedEarningsLossPerShareUSGAAPSummaryOfBusinessResults'], '{}', '{}', 'far'),
  ('edinet', 'eps_diluted', 97, array['DilutedEarningsPerShareSummaryOfBusinessResults'], '{}', '{}', 'far'),
  ('edinet', 'total_assets', 100, array['AssetsIFRS'], '{}', '{}', 'far'),
  ('edinet', 'total_assets', 99, array['TotalAssetsIFRSSummaryOfBusinessResults'], '{}', '{}', 'far'),
  ('edinet', 'total_assets', 98, array['TotalAssetsUSGAAPSummaryOfBusinessResults'], '{}', '{}', 'far'),
  ('edinet', 'total_assets', 97, array['Assets'], '{}', '{}', 'far'),
  ('edinet', 'total_assets', 96, array['TotalAssetsSummaryOfBusinessResults'], '{}', '{}', 'far'),
  ('edinet', 'total_liabilities', 100, array['LiabilitiesIFRS'], '{}', '{}', 'far'),
  ('edinet', 'total_liabilities', 99, array['Liabilities'], '{}', '{}', 'far'),
  ('edinet', 'total_equity', 100, array['EquityAttributableToOwnersOfParentIFRS'], '{}', '{}', 'far'),
  ('edinet', 'total_equity', 99, array['EquityAttributableToOwnersOfParentIFRSSummaryOfBusinessResults'], '{}', '{}', 'far'),
  ('edinet', 'total_equity', 98, array['EquityAttributableToOwnersOfParentUSGAAPSummaryOfBusinessResults'], '{}', '{}', 'far'),
  ('edinet', 'total_equity', 97, array['ShareholdersEquity'], array['ValuationAndTranslationAdjustments'], '{}', 'far'),
  ('edinet', 'noncurrent_assets', 100, array['NonCurrentAssetsIFRS'], '{}', '{}', 'far'),
  ('edinet', 'noncurrent_assets', 99, array['NoncurrentAssets'], '{}', '{}', 'far'),
  ('edinet', 'goodwill', 100, array['GoodwillIFRS'], '{}', '{}', 'any'),
  ('edinet', 'goodwill', 99, array['Goodwill'], '{}', '{}', 'any'),
  ('edinet', 'cash_and_equivalents', 100, array['CashAndCashEquivalentsIFRS'], '{}', '{}', 'any'),
  ('edinet', 'cash_and_equivalents', 99, array['CashAndCashEquivalentsIFRSSummaryOfBusinessResults'], '{}', '{}', 'any'),
  ('edinet', 'cash_and_equivalents', 98, array['CashAndDeposits'], '{}', '{}', 'any'),
  ('edinet', 'short_term_debt', 100, array['BondsAndBorrowingsCLIFRS'], '{}', '{}', 'any'),
  ('edinet', 'short_term_debt', 99, array['BorrowingsCLIFRS'], '{}', '{}', 'any'),
  ('edinet', 'short_term_debt', 98, array['ShortTermDebtCLIFRS'], '{}', '{}', 'any'),
  ('edinet', 'short_term_debt', 97, '{}', array['ShortTermLoansPayable', 'CurrentPortionOfLongTermLoansPayable', 'CurrentPortionOfBonds', 'CommercialPapersLiabilities', 'CurrentPortionOfConvertibleBondTypeBondsWithSubscriptionRightsToShares', 'CurrentPortionOfConvertibleBonds', 'CurrentPortionOfBondsWithSubscriptionRightsToShares'], '{}', 'any'),
  ('edinet', 'long_term_debt', 100, array['BondsAndBorrowingsNCLIFRS'], '{}', '{}', 'any'),
  ('edinet', 'long_term_debt', 99, array['BorrowingsNCLIFRS'], '{}', '{}', 'any'),
  ('edinet', 'long_term_debt', 98, array['LongTermDebtNCLIFRS'], '{}', '{}', 'any'),
  ('edinet', 'long_term_debt', 97, '{}', array['LongTermLoansPayable', 'BondsPayable', 'ConvertibleBondTypeBondsWithSubscriptionRightsToShares', 'ConvertibleBonds', 'BondsWithSubscriptionRightsToSharesNCL'], '{}', 'any'),
  ('edinet', 'operating_cash_flow', 100, array['NetCashProvidedByUsedInOperatingActivitiesIFRS'], '{}', '{}', 'far'),
  ('edinet', 'operating_cash_flow', 99, array['CashFlowsFromUsedInOperatingActivitiesIFRSSummaryOfBusinessResults'], '{}', '{}', 'far'),
  ('edinet', 'operating_cash_flow', 98, array['CashFlowsFromUsedInOperatingActivitiesUSGAAPSummaryOfBusinessResults'], '{}', '{}', 'far'),
  ('edinet', 'operating_cash_flow', 97, array['NetCashProvidedByUsedInOperatingActivities'], '{}', '{}', 'far'),
  ('edinet', 'operating_cash_flow', 96, array['NetCashProvidedByUsedInOperatingActivitiesSummaryOfBusinessResults'], '{}', '{}', 'far'),
  ('edinet', 'capital_expenditure', 100, array['PurchaseOfPropertyPlantAndEquipmentAndIntangibleAssetsInvCFIFRS'], '{}', '{}', 'any'),
  ('edinet', 'capital_expenditure', 99, array['PurchaseOfPropertyPlantAndEquipmentIntangibleAssetsAndInvestmentPropertyInvCFIFRS'], '{}', '{}', 'any'),
  ('edinet', 'capital_expenditure', 98, array['PurchaseOfPropertyPlantAndEquipmentInvCFIFRS'], array['PurchaseOfIntangibleAssetsInvCFIFRS'], '{}', 'any'),
  ('edinet', 'capital_expenditure', 97, array['PurchaseOfPropertyPlantAndEquipmentAndIntangibleAssetsInvCF'], '{}', '{}', 'any'),
  ('edinet', 'capital_expenditure', 96, array['PurchaseOfPropertyPlantAndEquipmentInvCF'], array['PurchaseOfIntangibleAssetsInvCF'], '{}', 'any'),
  ('edinet', 'depreciation', 100, array['DepreciationAndAmortizationOpeCFIFRS'], '{}', '{}', 'any'),
  ('edinet', 'depreciation', 99, array['DepreciationAndAmortizationOpeCF'], array['AmortizationOfGoodwillOpeCF'], '{}', 'any'),
  ('edinet', 'dividends_paid', 100, array['DividendsPaidToOwnersOfParentFinCFIFRS'], '{}', '{}', 'any'),
  ('edinet', 'dividends_paid', 99, array['DividendsPaidFinCFIFRS'], '{}', '{}', 'any'),
  ('edinet', 'dividends_paid', 98, array['CashDividendsPaidFinCF'], '{}', '{}', 'any'),
  ('edinet', 'buyback', 100, array['PaymentsForPurchaseOfTreasurySharesFinCFIFRS'], '{}', '{}', 'any'),
  ('edinet', 'buyback', 99, array['PurchaseOfTreasurySharesFinCFIFRS'], '{}', '{}', 'any'),
  ('edinet', 'buyback', 98, array['PurchaseOfTreasuryStockFinCF'], '{}', '{}', 'any'),
  ('edinet', 'stock_based_comp', 100, array['ShareBasedPaymentExpensesOpeCFIFRS'], '{}', '{}', 'any'),
  ('edinet', 'stock_based_comp', 99, array['ShareBasedCompensationExpensesOpeCF'], '{}', '{}', 'any'),
  ('dart', 'revenue', 100, array['Revenue'], '{}', '{}', 'far'),
  ('dart', 'revenue', 99, array['RevenueFromContractsWithCustomers'], '{}', '{}', 'far'),
  ('dart', 'cost_of_revenue', 100, array['CostOfSales'], '{}', '{}', 'far'),
  ('dart', 'gross_profit', 100, array['GrossProfit'], '{}', '{}', 'far'),
  ('dart', 'sga_expense', 100, array['TotalSellingGeneralAdministrativeExpenses'], '{}', '{}', 'never'),
  ('dart', 'sga_expense', 99, array['SellingGeneralAndAdministrativeExpense'], '{}', '{}', 'never'),
  ('dart', 'rd_expense', 100, array['ResearchAndDevelopmentExpense'], '{}', '{}', 'any'),
  ('dart', 'operating_income', 100, array['OperatingIncomeLoss'], '{}', '{}', 'far'),
  ('dart', 'operating_income', 99, array['ProfitLossFromOperatingActivities'], '{}', '{}', 'far'),
  ('dart', 'pretax_income', 100, array['ProfitLossBeforeTax'], '{}', '{}', 'far'),
  ('dart', 'income_tax', 100, array['IncomeTaxExpenseContinuingOperations'], '{}', '{}', 'far'),
  ('dart', 'net_income', 100, array['ProfitLossAttributableToOwnersOfParent'], '{}', '{}', 'far'),
  ('dart', 'net_income', 99, array['ProfitLoss'], '{}', '{}', 'far'),
  ('dart', 'eps_basic', 100, array['BasicEarningsLossPerShare'], '{}', '{}', 'far'),
  ('dart', 'eps_diluted', 100, array['DilutedEarningsLossPerShare'], '{}', '{}', 'far'),
  ('dart', 'total_assets', 100, array['Assets'], '{}', '{}', 'far'),
  ('dart', 'total_liabilities', 100, array['Liabilities'], '{}', '{}', 'far'),
  ('dart', 'total_equity', 100, array['EquityAttributableToOwnersOfParent'], '{}', '{}', 'far'),
  ('dart', 'total_equity', 99, array['Equity'], '{}', '{}', 'far'),
  ('dart', 'noncurrent_assets', 100, array['NoncurrentAssets'], '{}', '{}', 'far'),
  ('dart', 'goodwill', 100, array['Goodwill'], '{}', '{}', 'any'),
  ('dart', 'goodwill', 99, array['GoodwillGross'], '{}', '{}', 'any'),
  ('dart', 'cash_and_equivalents', 100, array['CashAndCashEquivalents'], '{}', '{}', 'any'),
  ('dart', 'short_term_debt', 100, array['CurrentBorrowingsAndCurrentPortionOfNoncurrentBorrowings'], '{}', '{}', 'any'),
  ('dart', 'short_term_debt', 99, '{}', array['ShorttermBorrowings', 'CurrentPortionOfLongtermBorrowings', 'CurrentPortionOfBonds', 'CurrentPortionOfConvertibleBonds', 'CurrentPortionOfBondsWithWarrant'], '{}', 'any'),
  ('dart', 'long_term_debt', 100, '{}', array['LongTermBorrowingsGross', 'BondsIssued', 'ConvertibleBonds', 'BondWithWarrant'], '{}', 'any'),
  ('dart', 'long_term_debt', 99, '{}', array['LongtermBorrowings', 'BondsIssued', 'ConvertibleBonds'], '{}', 'any'),
  ('dart', 'long_term_debt', 98, '{}', array['NoncurrentPortionOfNoncurrentBondsIssued', 'NoncurrentPortionOfOtherNoncurrentBorrowings'], '{}', 'any'),
  ('dart', 'operating_cash_flow', 100, array['CashFlowsFromUsedInOperatingActivities'], '{}', '{}', 'far'),
  ('dart', 'capital_expenditure', 100, array['PurchaseOfPropertyPlantAndEquipmentClassifiedAsInvestingActivities'], array['PurchaseOfIntangibleAssetsClassifiedAsInvestingActivities', 'PurchaseOfIntangibleAssetsOtherThanGoodwill'], '{}', 'any'),
  ('dart', 'depreciation', 100, array['DepreciationAndAmortisationExpense'], '{}', '{}', 'any'),
  ('dart', 'depreciation', 99, array['AdjustmentsForDepreciationAndAmortisationExpense'], '{}', '{}', 'any'),
  ('dart', 'depreciation', 98, array['AdjustmentsForDepreciationExpense'], array['AdjustmentsForAmortisationExpense'], '{}', 'any'),
  ('dart', 'dividends_paid', 100, array['DividendsPaidClassifiedAsFinancingActivities'], '{}', '{}', 'any'),
  ('dart', 'dividends_paid', 99, array['DividendsPaid'], '{}', '{}', 'any'),
  ('dart', 'buyback', 100, array['AcquisitionOfTreasuryShares'], '{}', '{}', 'any'),
  ('dart', 'buyback', 99, array['PaymentsToAcquireOrRedeemEntitysShares'], '{}', '{}', 'any'),
  ('dart', 'stock_based_comp', 100, array['AdjustmentsForSharebasedPayments'], '{}', '{}', 'any'),
  ('dart', 'stock_based_comp', 99, array['AdjustmentsForShareBasedPayment'], '{}', '{}', 'any'),
  ('nse', 'revenue', 100, array['RevenueFromOperations'], '{}', '{}', 'far'),
  ('nse', 'revenue', 99, array['InterestEarned'], array['OtherIncome'], array['InterestExpended'], 'far'),
  ('nse', 'net_interest_income', 100, array['InterestEarned'], '{}', array['InterestExpended'], 'any'),
  ('nse', 'pretax_income', 100, array['ProfitBeforeTax'], '{}', '{}', 'far'),
  ('nse', 'pretax_income', 99, array['ProfitLossFromOrdinaryActivitiesBeforeTax'], '{}', '{}', 'far'),
  ('nse', 'income_tax', 100, array['TaxExpense'], '{}', '{}', 'far'),
  ('nse', 'net_income', 100, array['ProfitOrLossAttributableToOwnersOfParent'], '{}', '{}', 'far'),
  ('nse', 'net_income', 99, array['ProfitLossAfterTaxesMinorityInterestAndShareOfProfitLossOfAssociates'], '{}', '{}', 'far'),
  ('nse', 'net_income', 98, array['ProfitLossForPeriod'], '{}', '{}', 'far'),
  ('nse', 'net_income', 97, array['ProfitLossForThePeriod'], '{}', '{}', 'far'),
  ('nse', 'eps_basic', 100, array['BasicEarningsLossPerShareFromContinuingAndDiscontinuedOperations'], '{}', '{}', 'far'),
  ('nse', 'eps_basic', 99, array['BasicEarningsPerShareAfterExtraordinaryItems'], '{}', '{}', 'far'),
  ('nse', 'eps_basic', 98, array['BasicEarningsLossPerShareFromContinuingOperations'], '{}', '{}', 'far'),
  ('nse', 'eps_diluted', 100, array['DilutedEarningsLossPerShareFromContinuingAndDiscontinuedOperations'], '{}', '{}', 'far'),
  ('nse', 'eps_diluted', 99, array['DilutedEarningsPerShareAfterExtraordinaryItems'], '{}', '{}', 'far'),
  ('nse', 'eps_diluted', 98, array['DilutedEarningsLossPerShareFromContinuingOperations'], '{}', '{}', 'far'),
  ('nse', 'total_assets', 100, array['Assets'], '{}', '{}', 'far'),
  ('nse', 'total_liabilities', 100, array['Liabilities'], '{}', '{}', 'far'),
  ('nse', 'total_equity', 100, array['EquityAttributableToOwnersOfParent'], '{}', '{}', 'far'),
  ('nse', 'total_equity', 99, array['Equity'], '{}', '{}', 'far'),
  ('nse', 'total_equity', 98, array['Capital'], array['ReservesAndSurplus'], '{}', 'far'),
  ('nse', 'noncurrent_assets', 100, array['NoncurrentAssets'], '{}', '{}', 'far'),
  ('nse', 'goodwill', 100, array['Goodwill'], '{}', '{}', 'any'),
  ('nse', 'cash_and_equivalents', 100, array['CashAndCashEquivalents'], '{}', '{}', 'any'),
  ('nse', 'cash_and_equivalents', 99, array['CashAndCashEquivalentsCashFlowStatement'], '{}', '{}', 'any'),
  ('nse', 'short_term_debt', 100, array['BorrowingsCurrent'], '{}', '{}', 'any'),
  ('nse', 'long_term_debt', 100, array['BorrowingsNoncurrent'], '{}', '{}', 'any'),
  ('nse', 'operating_cash_flow', 100, array['CashFlowsFromUsedInOperatingActivities'], '{}', '{}', 'far'),
  ('nse', 'capital_expenditure', 100, array['PurchaseOfPropertyPlantAndEquipmentClassifiedAsInvestingActivities'], array['PurchaseOfIntangibleAssetsClassifiedAsInvestingActivities', 'PurchaseOfIntangibleAssetsUnderDevelopment'], '{}', 'any'),
  ('nse', 'capital_expenditure', 99, array['PurchaseOfTangibleAssetsClassifiedAsInvestingActivities'], '{}', '{}', 'any'),
  ('nse', 'depreciation', 100, array['AdjustmentsForDepreciationAndAmortisationExpense'], '{}', '{}', 'any'),
  ('nse', 'depreciation', 99, array['DepreciationDepletionAndAmortisationExpense'], '{}', '{}', 'any'),
  ('nse', 'dividends_paid', 100, array['DividendsPaidClassifiedAsFinancingActivities'], '{}', '{}', 'any'),
  ('nse', 'buyback', 100, array['PaymentsToAcquireOrRedeemEntitysShares'], '{}', '{}', 'any'),
  ('nse', 'stock_based_comp', 100, array['AdjustmentsForSharebasedPayments'], '{}', '{}', 'any');
