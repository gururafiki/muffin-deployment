-- A company's long-term debt is read under its non-current names before the one that counts all of it.
--
-- WHY. `LongTermDebt` includes what falls due within the year. It ranked 90, above the two names
-- 20261227140000 added for filers that state no non-current line of their own, at 80 and 60. Where
-- a filer states several and Yahoo covers it, `LongTermDebtAndCapitalLeaseObligations` is Yahoo's
-- long-term debt 698 times and `LongTermDebt` 75; `LongTermNotesPayable` 180 times against 19.
--
-- Over 3,257 filers' stored answers, with both above it: 6,727 yearly figures agree with Yahoo for
-- 6,483 before, and 8,799 quarterly ones for 8,602. The line's own name,
-- `LongTermDebtNoncurrent`, stays first (100): it wins 160 to 46 against the first of the two.
update market.xbrl_fact_concept
set priority = case concept when 'LongTermDebtAndCapitalLeaseObligations' then 95 else 92 end
where metric_code = 'long_term_debt' and taxonomy = 'us-gaap'
  and concept in ('LongTermDebtAndCapitalLeaseObligations', 'LongTermNotesPayable');
