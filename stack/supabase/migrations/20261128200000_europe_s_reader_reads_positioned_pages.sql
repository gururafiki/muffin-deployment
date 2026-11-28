-- Europe's segment-note reader reads notes tagged as positioned pages (Phase 6c step 7).
--
-- About one European note in eleven has no `<table>` at all: 221 of the 2,366 reports held on
-- 2026-11-28 since FY2022, most of Denmark's and Norway's (Novo Nordisk's among them), tag the
-- segment note as a page converted from PDF, absolutely positioned spans. Version 2 read none of
-- them. Version 3 (muffin-ingest, `facets/positioned.py`) rebuilds such a page as tables, from each
-- span's position and the right edges of its figures, and reads them as it reads any table.
--
-- Read over every report production held (3,681), with no provider request: FY2022+ reports
-- placing a split 1,111 -> 1,249 of 2,983; 288 splits gained, none lost or changed. Every change is
-- in a block version 2 saw no table in. By country: DK 16 -> 53 of 124, SE 168 -> 196, NO 52 -> 71,
-- IT 31 -> 44, BE 27 -> 37.
--
-- The version goes to 3 so every European report is read again. Stage 1 holds them all, so the
-- re-read asks filings.xbrl.org nothing.

update market.segment_parser set version = 3 where regulator = 'esef' and version < 3;
