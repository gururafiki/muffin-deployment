-- A SEGMENT'S REVENUE INCLUDING ITS SALES TO THE OTHER SEGMENTS IS A METRIC (the user, 2026-12-13).
-- Segment notes often print two revenue lines per segment: revenue from external customers, and
-- the same with the segments' sales to one another added (Toyota's 計 under 外部顧客への営業収益
-- and セグメント間の内部営業収益又は振替高; Mondi's revenue before its intersegment elimination; Aena's
-- total segment revenue). `security_segment` holds one value per (member, metric, period), so the
-- note readers served the external line and dropped the other, stored only as printed text. The
-- user's rule is that every relevant figure is kept: the second line is stored under its own
-- metric, at partition 0, and shown in "More from the filing". Splits, derivations and serving
-- views read `revenue` and are unchanged.
--
-- Seeded before muffin-ingest's reader writes it: `security_segment.metric_code` is a foreign key.
insert into market.metric (code, name, category, unit, is_flow, sort_order, notes) values
  ('revenue_including_intersegment', 'Revenue including intersegment sales', 'segment', 'currency',
   true, 11,
   'A segment''s revenue with its sales to the other segments added, beside its external revenue (2026-12-13).')
on conflict (code) do nothing;
