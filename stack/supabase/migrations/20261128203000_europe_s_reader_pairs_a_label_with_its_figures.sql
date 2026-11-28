-- Europe's segment-note reader pairs a label with the figures beside it (Phase 6c step 7).
--
-- After version 3's re-read, GN Store Nord's FY2025 page served its three divisions on the
-- geography axis as well as the segments axis. Its regional table centres each region's name in a
-- taller row than the figures, so `Europe` is a line of its own just under a line of figures with no
-- label; read apart, the division columns were summed down the unlabelled rows and filed as
-- geography. Nine splits over five securities carried that signature: identical members on two axes
-- from one filing.
--
-- Version 4 (muffin-ingest, `positioned._pair_labels`) gives a label-only line to the nearer
-- adjacent row of figures with no label, within one line height. Read over every report production
-- held (3,681), with no provider request: FY2022+ reports placing a split unchanged at 1,249; 3
-- splits gained, 1 lost, 5 changed. GN's geography becomes Europe, North America and Rest of World.
-- The one loss is an Italian 2023 geography that version 3 placed only because its total row had no
-- label.
--
-- The version goes to 4 so every European report is read again. Stage 1 holds them all, so the
-- re-read asks filings.xbrl.org nothing.

update market.segment_parser set version = 4 where regulator = 'esef' and version < 4;
