-- Taiwan's reader takes a report's unit from the rest of it when its statements state none, so its
-- reports are read again (Phase 6c step 8b).
--
-- WHY. muffin-ingest#260: Delta's FY2015, FY2017 and FY2018 reports set their statements' unit
-- headings outside the text layer, and the reader took the unit from the first 40 pages only, so
-- every table was refused. Failing those pages, the unit is now the one the rest of the report
-- states most often. Gated over 122 held reports: 51 -> 58 placing a split, none lost.
--
-- Re-reading costs no request: raw keeps every report. On 2026-12-19 that is the 39 reports of
-- 1301, 2308 and 2317, the only ones read so far. Deploy after the reader's roll, or the drain
-- would stamp version 2 on reads made by version 1.

update market.segment_parser set version = 2 where regulator = 'mops' and version < 2;
