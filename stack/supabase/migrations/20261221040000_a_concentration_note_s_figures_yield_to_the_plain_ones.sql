-- SEC: A CONCENTRATION NOTE'S FIGURES YIELD TO THE PLAIN ONES, AND ARE READ WHERE NOTHING ELSE IS
-- STATED (Phase 6c's reader gaps; decided by the user 2026-12-20: fix the reader gaps now).
-- The umbrella's docs/deferred/2026-12-20-the-reader-gaps-left-after-the-drains.md, step 1.
--
-- WHY. A filer tags revenue it discloses only in its concentration-of-risk note on
-- `us-gaap:ConcentrationRiskByBenchmarkAxis` (revenue from contracts with customers) or
-- `us-gaap:ConcentrationRiskByTypeAxis = GeographicConcentrationRiskMember` (revenue by country).
-- No `segment_axis` row knew either, so every such figure was unknown and disqualified: MSC's
-- revenue by country, IBM's, and many of the 132 large SEC filers whose revenue rows placed nothing.
--
-- THE AXES ARE QUALIFIERS AT PRIORITY -1, WHICH YIELD (muffin-ingest#269, `segments.segment_facts`,
-- rolled before this deploys; the old reader would read them as ordinary qualifiers):
--   - a plain figure replaces a yielding one stated first: Markel's Q2-2018 10-Q states Markel
--     Ventures' revenue plainly (578,756k) and under the benchmark (555,042k), the qualified first;
--   - a figure under a qualifier that does not yield stays plain: Trimble's regions under
--     `ConsolidationItemsAxis` keep their split beside one concentration country;
--   - on an axis and period with plain figures a yielding one takes no part, and a cross-tab's
--     marginal is built before it is set aside: Markel FY2024's `OtherMember`, 107m, stated only
--     under the benchmark, had taken Insurance and Reinsurance out of its split;
--   - a cross-tab cell sums back to its parent only with cells of its own kind: PTC's plain Emflaza
--     revenue inside `country:US` beside a concentration cell;
--   - a split of yielding figures places only its own bucket: Rayonier AM's concentration countries
--     had left its long-lived assets with the US alone;
--   - where an axis and period carry only yielding figures, they are the split (MSC's countries).
--
-- MEASURED in the gate over every held SEC instance carrying either axis (42,896), the branch reader
-- against the running one: see the re-queue below.
--
-- NO PARSER VERSION BUMP: it would make every SEC filing due (~148,000, most no longer in raw).
-- The filings whose stored rows the new reader changes are re-queued by name instead.

insert into market.segment_axis (taxonomy, axis, kind, priority, required_member) values
  ('us-gaap', 'us-gaap:ConcentrationRiskByBenchmarkAxis', 'qualifier', -1, null),
  ('us-gaap', 'us-gaap:ConcentrationRiskByTypeAxis', 'qualifier', -1,
   'us-gaap:GeographicConcentrationRiskMember')
on conflict do nothing;
