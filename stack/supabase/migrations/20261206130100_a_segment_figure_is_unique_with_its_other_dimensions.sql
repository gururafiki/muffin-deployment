-- A SEGMENT FIGURE IS UNIQUE WITH ITS OTHER DIMENSIONS: the key the next file swaps in, built beside
-- the current one, and the check from the previous file validated.
--
-- ITS OWN FILE, so its own transaction: the build takes a SHARE lock (writes wait, reads do not)
-- for 15.4 s measured on production (2.77 M rows, rolled back, 2026-12-06), and validating the check
-- another 4.0 s under SHARE UPDATE EXCLUSIVE. Built after the column exists, so it includes it.
-- Every row satisfying the current key satisfies this one, so the build cannot fail on production's
-- data. The swap is then `add primary key using index`, a catalogue change.

create unique index if not exists security_segment_qualified_key on market.security_segment
  (security_id, axis, member_code, parent_key, metric_code, period_type, period_ending, qualifiers);

alter table market.security_segment validate constraint security_segment_qualified_is_never_placed;

-- STATISTICS FOR THE NEW COLUMN, before any view filters on it. A column added with a default has
-- none, so the planner would estimate `qualifiers = ''` at the default 0.5% of rows rather than
-- the 100% it is, and a plan built for 14,000 rows would read 2.77 M: the shape that broke the
-- chart when `price_series` gained a `grain` filter (2026-08). The next file's views read it.
analyze market.security_segment (qualifiers);
