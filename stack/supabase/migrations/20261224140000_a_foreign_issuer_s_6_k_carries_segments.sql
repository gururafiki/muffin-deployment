-- A foreign issuer's 6-K carries segments, so the SEC segment lane reads the tagged ones.
--
-- A foreign company files its quarters, and some its full year, on a 6-K. `filing_form` said a 6-K
-- carries none, so 3,394 filings with XBRL of 346 companies were never asked (2006 to today, ~250 a
-- year). The untagged 226,340 are not touched: the queue takes only `is_xbrl` filings.
--
-- MEASURED 2026-12-24: the newest tagged 6-K of 45 of the 159 companies that filed one since June 2025,
-- fetched and parsed read-only with muffin-ingest#288. 16 place a revenue split: the quarters of BP,
-- Toronto-Dominion, Scotiabank, TELUS, Franco-Nevada, JBS and Wheaton, which a 20-F or 40-F never
-- states. Canadian National's holds its whole year (8 commodity groups, 2023 to 2025): its 40-F
-- carries no figures at all, so it had no split. 13 more hold segment figures without one. The rest
-- are half-year reports, whose six-month period the parser does not type, or carry none.
--
-- NOT ANNUAL: a company with nothing but 6-Ks is not one the SEC holds accounts for
-- (`a-filer-id-alone-is-not-held.sql`). A later filing takes a period from an earlier one, as ever.
--
-- The filings were never read, so they are due at once. The sensor asks at most 2,000 at a tick, so
-- they are read by the paced backfill that re-reads the filings of migration 20261224130000.

update market.filing_form
   set carries_segments = true
 where source_code = 'sec'
   and form_code in ('6-K', '6-K/A');
