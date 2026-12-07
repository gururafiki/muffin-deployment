-- EDINET'S AND ESEF'S NOTES ARE READ AGAIN, by muffin-ingest#242: two table shapes the readers
-- dropped are read, and every table of a note is kept as printed (`segment_note_table`,
-- 20261207160000). Raw holds every report whole, so the re-read fetches nothing.
--
-- MEASURED in the gate over every held ESEF report and an eighth of EDINET's filers (6,612
-- reports), against the running reader: EDINET 76 reports gained a split and 19 changed, ESEF 14
-- gained and 13 changed, and no changed report lost a fact. The two shapes:
--   * a unit stated in the header (`(百万円)` in each column's name, or a row of `百万円` under the
--     segments), which dropped 201 tables in 71 EDINET filers (Japan Tobacco, Sumitomo, ANA);
--   * a group total beside a subtotal (Orkla), found by the tag of the line's own metric.
--
-- APPLIED AFTER THE ROLL, never before it: a bump the running reader saw would re-read every report
-- with the old rules and stamp it at the new version, and the new reader would never see it.
update market.segment_parser set version = 7 where regulator = 'edinet' and version < 7;
update market.segment_parser set version = 6 where regulator = 'esef' and version < 6;
