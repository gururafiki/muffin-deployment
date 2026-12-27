-- SEC's company facts are read under more of the names filers use.
--
-- WHY. A line is resolved through a list of tags, and a filer that uses none of them has no figure.
-- Over 874 filers, capital expenditure was missing from 2,347 of 10,261 annual reports, and free
-- cash flow with it. Found from the edge function's frozen rows, which held 30,552 figures no lane
-- reproduces: 112 of 121 capital expenditures among them stand in the filings under
-- `PaymentsToAcquireProductiveAssets` (2026-12-27).
--
-- WHICH. Each figure a tag would add was compared with Yahoo's for the same company and year:
--
--   capital_expenditure  PaymentsToAcquireProductiveAssets                      212 of 238 agree
--                        PurchaseOf…AndOtherNoncurrentAssets (IFRS)              23 of  23
--   dividends_paid       PaymentsOfOrdinaryDividends                             60 of  65
--                        DividendsPaidToEquityHoldersOfParentClassified… (IFRS)  18 of  19
--   long_term_debt       LongTermDebtAndCapitalLeaseObligations                 139 of 152
--                        LongtermBorrowings (IFRS)                               85 of 118
--                        LongTermNotesPayable                                    29 of  36
--   cash                 Cash                                                    75 of  86
--   buyback              PaymentsForRepurchaseOfEquity                           55 of  58
--   revenue              RevenuesNetOfInterestExpense, RealEstateRevenueNet and
--                        RegulatedAndUnregulatedOperatingRevenue: a broker's, a landlord's and a
--                        utility's own word for total revenue
--
-- NOT ADDED, because they state a part and would displace a whole figure from Yahoo: every
-- short-term debt tag (37 of 158 at best), GeneralAndAdministrativeExpense for overheads (487 of
-- 1,159), DepreciationAndAmortization (105 of 177), CostOfGoodsSold beside CostOfServices. Nor
-- AssetsNoncurrent and IFRS's NoncurrentAssets for `long_lived_assets`, although Yahoo agrees: they
-- are ALL non-current assets, and the tag already read there means the long-lived ones
-- (20261028100000).
--
-- EACH RANKS BELOW THE LINE'S OWN TAG (100), so no figure read under it changes. One pair moves on
-- purpose: `PropertyPlantAndEquipmentAdditions` (70) is what was added, paid for or not, and now
-- gives way to what was paid (80), which is what free cash flow subtracts. In `xbrl_fact_concept`,
-- which only the company-facts reader reads: `xbrl_concept` also names what the segment readers look
-- for. The filers are read again from the answers already stored.

insert into market.xbrl_fact_concept (metric_code, taxonomy, concept, priority, unit) values
  ('capital_expenditure',  'us-gaap',   'PaymentsToAcquireProductiveAssets', 80, 'USD'),
  ('capital_expenditure',  'ifrs-full', 'PurchaseOfPropertyPlantAndEquipmentIntangibleAssetsOtherThanGoodwillInvestmentPropertyAndOtherNoncurrentAssets', 80, 'USD'),
  ('dividends_paid',       'us-gaap',   'PaymentsOfOrdinaryDividends', 80, 'USD'),
  ('dividends_paid',       'ifrs-full', 'DividendsPaidToEquityHoldersOfParentClassifiedAsFinancingActivities', 80, 'USD'),
  ('long_term_debt',       'us-gaap',   'LongTermDebtAndCapitalLeaseObligations', 80, 'USD'),
  ('long_term_debt',       'ifrs-full', 'LongtermBorrowings', 80, 'USD'),
  ('long_term_debt',       'us-gaap',   'LongTermNotesPayable', 60, 'USD'),
  ('cash_and_equivalents', 'us-gaap',   'Cash', 60, 'USD'),
  ('buyback',              'us-gaap',   'PaymentsForRepurchaseOfEquity', 80, 'USD'),
  ('revenue',              'us-gaap',   'RevenuesNetOfInterestExpense', 60, 'USD'),
  ('revenue',              'us-gaap',   'RealEstateRevenueNet', 50, 'USD'),
  ('revenue',              'us-gaap',   'RegulatedAndUnregulatedOperatingRevenue', 50, 'USD')
on conflict (metric_code, taxonomy, concept) do update set priority = excluded.priority, unit = excluded.unit;
