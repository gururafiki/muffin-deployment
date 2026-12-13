-- EMEA AND アセアン ARE JAPANESE PLACES, AND EDINET'S, ESEF'S AND CNINFO'S NOTES ARE READ AGAIN, by
-- muffin-ingest#254.
--
-- AMONG LINES THAT RECONCILE, a figure the filing states comes before one the reader derived (as
-- before), then a line on a tag naming its metric, then, in Japan and China, the line labelled
-- as the metric. A table disaggregating revenue by product within each segment states some
-- product rows in one segment alone, and a filer tags a product line under an extension whose
-- name holds `Revenue`. Both that row and 外部顧客への売上高 reconcile, and the first line won:
-- - E04329 served アグリ事業 (¥230 m), three segments at zero, above ¥39,614 m;
-- - E02978 served ¥14 m of bitcoin revenue above ¥8,905 m.
-- Europe's label rule also reads totals (`Nettoomsättning`, `Totale ricavi`), often the line
-- before eliminations, so there the label decides nothing.
--
-- EMEA AND アセアン name places. Query A (market-diagnose §8) listed 18 EDINET filings whose regions
-- are served on the geography axis and on 報告セグメント, all of them these two names (アセアン 10,
-- EMEA 8): the place vocabulary lacked them. One place is enough for a Japanese geography table to
-- be one; the rule refuses a table naming none, and never moves one.
--
-- CNINFO: `抵消合计`, the net total with no `后` (600395, 盘江股份, FY2014), is the net total, not
-- a group of its own beside the real split.
--
-- MEASURED in the gate over every held report, against the running reader:
-- - EDINET, 25,991 reports: 22 change their served revenue split.
--   - 21 (axis, period) groups were served from a mostly-zero line;
--   - 12 replace a component line (merchandise sales alone, financial revenue) with external
--     revenue;
--   - 3 are gained, E38477's regions, which name EMEA and APAC.
--   16 more only gain a second revenue line, and no other metric changes. Groups whose second line
--   is 1.5x their served split or more: 70 -> 52. E02643 keeps 外部顧客からの収益 (`RevenueIFRS`,
--   ¥739 bn) over 売上高, its gross trading volume (`TotalTradingTransactionsIFRS`, ¥923 bn).
-- - ESEF, 3,697 reports: one changes. 529900NN7SOJ5QG82X67's 2024 regions were UK and US
--   (10,444 m), a line that matched its current assets; they become six regions adding up to its
--   tagged revenue of 27,030 m. Ranking the label in Europe served gross lines before eliminations
--   in 45 reports, and was not shipped.
-- - CNINFO, 1,852 reports (each filer's newest, and the targets): one changes, 600395 FY2014,
--   whose phantom `抵消` member goes and whose `内部抵消` joins the split.
--
-- APPLIED AFTER THE ROLL, never before it: a bump the running reader saw would re-read every report
-- with the old rules and stamp it at the new version.

insert into market.segment_note_rule (regulator, rule, pattern, role, priority, note) values
  ('edinet', 'member', 'EMEA|APAC|アセアン|ASEAN', 'geography', 10,
   'Regions a Japanese filer names in English or katakana: query A, 2026-12-13')
on conflict (regulator, rule, pattern) do nothing;

update market.segment_parser set version = 11 where regulator = 'edinet' and version < 11;
update market.segment_parser set version = 11 where regulator = 'esef' and version < 11;
update market.segment_parser set version = 25 where regulator = 'cninfo' and version < 25;
