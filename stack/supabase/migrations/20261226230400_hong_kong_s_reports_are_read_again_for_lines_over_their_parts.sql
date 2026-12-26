-- Hong Kong's reports are read again with the reader that keeps a line over its own parts.
--
-- WHARF'S SEGMENTS WERE STORED A YEAR EARLY in about 16 reports, every figure right: its table prints
-- `For the year ended 2010` once, in the header, and only 2009's rows have a year of their own. The
-- page showed 2025's property investment under 2024.
--
-- AND ITS LINES WERE A CHANCE MIX. The table prints each segment over what it is made of (`Logistics`
-- over `Terminals` and `Others`), so read as one list no choice of lines comes to the revenue but by
-- chance. Now the segments are the split and their parts are stored beside it.
--
-- Also: a title over several columns no longer runs into the name under it (`Investments Australia`),
-- a column is not cut through its own name (CITIC's `Hong Kong` had none), and MTR's 2010 statement of
-- changes in equity is no longer a split of its revenue.
--
-- A LIST OF EXPENSES IS NO REVENUE BY NATURE. Swire's `Expenses by Nature` (FY2019), 75,263 m, comes
-- within a quarter of its revenue, 85,652 m, and once the reader looked further for a list of what the
-- revenue is made of, that was it. `by nature` heads such a list, so the rule for expenses has to start
-- at the same word: of two kinds a heading names, the later one counts. Brazil's reports all have a note
-- of `Despesas por natureza` and are read by the same reader, so the same row goes in for them, and the
-- 270 read since 17:07 that day are read again (version 2).
--
-- MEASURED over every stored report, read by both versions: the figures are in the pull request.
--
-- The documents are held, so this asks HKEXnews for nothing. APPLIED AFTER
-- THE ROLL of the reader, as every version is. Idempotent.

insert into market.segment_note_rule (regulator, rule, pattern, role, priority, note) values
  ('hkex', 'heading', '(?i)(?<=expenses\s)by nature|(?<=costs\s)by nature', 'skip', 50, 'what was spent, not what was earned'),
  ('cvm', 'heading', '(?i)(?<=despesas\s)por\s+natureza|(?<=custos\s)por\s+natureza|(?<=gastos\s)por\s+natureza', 'skip', 45, 'what was spent, not what was earned')
on conflict (regulator, rule, pattern) do update
   set role = excluded.role, priority = excluded.priority, note = excluded.note;

update market.segment_parser set version = 5 where regulator = 'hkex' and version < 5;
update market.segment_parser set version = 2 where regulator = 'cvm' and version < 2;
