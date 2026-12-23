-- CHINA'S REPORTS ARE READ AGAIN, by muffin-ingest#281 (Phase 6c's reader gaps; the
-- user's rule of 2026-12-20: fix a measured gap now). No control row changes; the reader does.
--
-- The reader now reads a securities firm's business table, figures in whole yuan, a region table
-- with no cost column, a broker's regions pages after its business table, and a region table in the
-- older forms' words. The segment note is read beside main tables that split no business, a
-- numbered caption names no column, wrapped figures are refused, and one year under every column
-- names the table's year: production serves 中集集团's 2024 split (177.66 bn) as FY2025's.
--
-- MEASURED against the running reader: of 1,198 targeted reports (brokers, the large gaps,
-- controls), 159 gain a revenue split and the 19 losing placed rows were each a correction (broker
-- region names fused with branch counts, CITIC's periods); of 971 random reports, 60 gain rows and
-- none loses any.
--
-- APPLIED AFTER THE ROLL, never before it: a bump the running reader saw would re-read every report
-- with the old rules and stamp it at the new version.

update market.segment_parser set version = 27 where regulator = 'cninfo' and version < 27;
