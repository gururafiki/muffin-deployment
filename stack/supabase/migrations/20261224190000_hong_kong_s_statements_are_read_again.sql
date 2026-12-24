-- Hong Kong's reports are read with the reader that finds the right statement (muffin-ingest#296).
--
-- A split is held to the revenue of the report's own income statement, so a statement misread is a
-- split misread, and one that ADDS UP ALL THE SAME: Dah Sing Financial and Guangzhou R&F were read
-- 1,000 times too small, KE Holdings with its years swapped as well, Far East Horizon against one of
-- three lines of its revenue (7.7 of 36.0 bn). No check inside a report can see that. Two outside it
-- can, and found them on 2026-12-24 over 4,263 stored reports: Yahoo's revenue for the same company
-- and year, and the prior-year figure of the NEXT report.
--
-- AND PRADA'S PARENT COMPANY IS NOT THE GROUP. Prada files its parent's own accounts beside the
-- group's annual report (`Separate Financial Statements 2024`). The lane skips such titles, but 15
-- were filed before it did, and one read after the group's report of the same year would take its
-- figures' place. They leave the queue with whatever was read from them; the documents stay in raw.
--
-- The vocabulary is unchanged. APPLIED AFTER THE ROLL of the reader, as every version is. Almost
-- nothing is read twice: stage 2 had read a handful of companies at version 3. Idempotent. Guarded
-- by tests/a-parent-company-s-own-accounts-are-not-the-group-s.sql.

create temporary table separate_accounts (accession_number text primary key) on commit drop;
insert into separate_accounts values
  ('ltn20120419653'), ('ltn20130419017'), ('ltn20140415709'), ('ltn201504221424'),
  ('ltn201604211338'), ('ltn20170426007'), ('ltn201803231453'), ('ltn20190326565'),
  ('2020042201456'), ('2021042601175'), ('2022032401190'), ('2023033101743'),
  ('2024032700690'), ('2025040201364'), ('2026040102462');

delete from market.security_segment t using separate_accounts a
 where t.source_code = 'hkex' and t.accession_number = a.accession_number;
delete from market.segment_note_table t using separate_accounts a
 where t.source_code = 'hkex' and t.accession_number = a.accession_number;
delete from market.security_filing t using separate_accounts a
 where t.source_code = 'hkex' and t.accession_number = a.accession_number;

update market.segment_parser set version = 4 where regulator = 'hkex' and version < 4;

drop table separate_accounts;
