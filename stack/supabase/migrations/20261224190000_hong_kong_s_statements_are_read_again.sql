-- Hong Kong's reports are read with the reader that finds the right statement (muffin-ingest#296).
--
-- A split is held to the revenue of the report's own income statement, so a statement misread is a
-- split misread, and one that ADDS UP ALL THE SAME: Dah Sing Financial and Guangzhou R&F were read
-- 1,000 times too small, KE Holdings with its years swapped as well, Far East Horizon against one of
-- three lines of its revenue (7.7 of 36.0 bn). No check inside a report can see that. Two outside it
-- can, and found them on 2026-12-24 over 4,263 stored reports: Yahoo's revenue for the same company
-- and year, and the prior-year figure of the NEXT report.
--
-- The vocabulary is unchanged. APPLIED AFTER THE ROLL of the reader, as every version is. Almost
-- nothing is read twice: stage 2 had read a handful of companies at version 3. Idempotent.

update market.segment_parser set version = 4 where regulator = 'hkex' and version < 4;
