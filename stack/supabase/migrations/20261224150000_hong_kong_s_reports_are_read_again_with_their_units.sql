-- Hong Kong's reports are read again by the reader that knows a unit stated in words.
--
-- Xinyi Glass's reports of 2007 to 2019 say `(All amounts in Hong Kong dollar thousands unless
-- otherwise stated)` once above the income statement and print nothing over its columns. The first
-- reader took the figures as full amounts, and the split still added up, so 13 years were stored
-- 1,000 times too small (FY2018 revenue as 16 m for 16,014 m). muffin-ingest#290 reads the words,
-- and stores no figure where nothing states a unit.
--
-- ONLY THREE COMPANIES HAVE BEEN READ (Tencent, CITIC and Xinyi Glass, 57 reports, 2026-12-24), so
-- the version is raised rather than naming filings. The other 209 reports gated read the same.
--
-- APPLIED AFTER THE ROLL, never before it: a bump the running reader saw would re-read every report
-- with the old rules and stamp it at the new version.

update market.segment_parser set version = 2 where regulator = 'hkex' and version < 2;
