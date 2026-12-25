-- Europe's annual reports are read again with the reader that adds a table up itself
-- (muffin-ingest#298).
--
-- A split was placed only where its lines add up to a figure the filing tags. Banks, insurers and
-- several exporters split a figure they never tag (BBVA's `Margen bruto`, UCB's net sales, 5,613 of
-- the 6,152 m it tags as revenue), and many converted pages state their layout in ways the reader
-- could not follow, a table set across two facing pages among them (Orange).
--
-- Measured on 2026-12-25 over all 3,697 held reports of 864 companies: companies with a split
-- 541 -> 620, 677 revenue splits gained and 8 lost. The 8 named no part of a company: Hikma's `Core
-- results`, one division's column, was served as 100% of its revenue. Their figures
-- stay, unplaced, once each report is read again.
--
-- The vocabulary is unchanged. APPLIED AFTER THE ROLL of the reader, as every version is. Raw holds
-- every report, so the re-read is stage 2 alone and asks filings.xbrl.org for nothing. Idempotent.

update market.segment_parser set version = 13 where regulator = 'esef' and version < 13;
