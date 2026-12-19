-- Taiwan's reader reads a year set in two pieces, two metrics over one years line and a dotted
-- balance date, so its reports are read again (Phase 6c step 8b).
--
-- WHY. muffin-ingest#263, from a gate over the 247 reports the drain held (41 filers):
--   - Asia Cement, Taiwan Cement and Far Eastern New Century print 部門收入 and 部門損益 over one
--     years line. Both newest columns were named revenue, so the profit was filed under the revenue
--     key beside it, and the writer keeps the last: 21 reports would have served profit as revenue.
--   - Asia Cement's FY2022 sets 111年 and 度 apart, so its table read nothing; every FY2022 miss had
--     it.
--   - Allis Electric's non-current assets, headed 114.12.31, ran on as a second revenue split.
-- The gate: 15 splits gained, 20 corrected, one wrong split removed, none lost.
--
-- Re-reading costs no request: raw keeps every report. On 2026-12-19 stage 2 has read only the 39
-- reports of 1301, 2308 and 2317. Deployed after the reader's roll (16:03 UTC).

update market.segment_parser set version = 3 where regulator = 'mops' and version < 3;
