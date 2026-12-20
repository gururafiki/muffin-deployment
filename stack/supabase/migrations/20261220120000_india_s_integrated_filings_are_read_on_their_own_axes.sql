-- INDIA'S INTEGRATED FILINGS ARE READ ON THEIR OWN AXES.
-- The umbrella's docs/deferred/2026-12-20-the-reader-gaps-left-after-the-drains.md, decided by the
-- user 2026-12-20 (fix the reader gaps now).
--
-- WHY. SEBI moved quarterly and annual results to the INTEGRATED FILING from the quarter ended
-- March 2025, and NSE's results list (`api/corporates-financial-results`) stops there: on
-- 2026-12-20 the newest annual result it named, for every Indian company held, was FY2024, so no
-- split of FY2025 or FY2026 had been read for anyone. muffin-ingest asks NSE's integrated filings
-- as well (`api/integrated-filing-results`). Their XBRL uses a new taxonomy, `in-capmkt`, whose
-- segment axes keep the local names of the results list's `in-bse-fin` axes. Unknown, an axis
-- disqualifies every fact on it from a split.
--
-- MEASURED on Reliance's FY2026 consolidated filing (2026-12-20): without these rows nothing is
-- placed; with them its five segments are placed and add up to the filing's own `SegmentRevenue`,
-- 13,140,330,000,000. No filing already read carries an `in-capmkt` axis, so nothing read changes
-- and no parser version moves: the integrated filings are new accessions, due when first listed.
insert into market.segment_axis (taxonomy, axis, kind, priority, required_member)
select 'in-capmkt', replace(a.axis, 'in-bse-fin:', 'in-capmkt:'), a.kind, a.priority,
       a.required_member
  from market.segment_axis a
 where a.taxonomy = 'in-bse-fin'
on conflict (taxonomy, axis) do update
   set kind = excluded.kind, priority = excluded.priority, required_member = excluded.required_member;
