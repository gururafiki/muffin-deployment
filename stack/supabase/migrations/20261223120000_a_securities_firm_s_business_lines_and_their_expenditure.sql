-- A SECURITIES FIRM'S BUSINESS LINES AND THEIR EXPENDITURE (Phase 6c's reader gaps).
--
-- Chinese securities firms print their split in a form of their own: the table is headed
-- `主营业务分业务情况` ("main business by business line"), its rows are businesses (`业务类别`), its
-- revenue is `营业总收入` and its other column `营业支出` or `营业总支出`, operating expenditure.
-- Measured 2026-12-23: 广发证券 FY2024 sums five lines to its 合计 of 27,198,789,118.97, and 国信证券
-- states the same form in 万元. The CNINFO reader never opened that heading, so of China's 50 large
-- equities without a split, the securities firms (中金公司, 广发证券, 国信证券, 申万宏源, 方正证券…)
-- were all among them. muffin-ingest's reader reads the form from this change on.
--
-- Two rows it writes need to exist first, since `security_segment` has foreign keys to both:
-- - the axis `cninfo:分业务`, a business axis like `cninfo:分行业`;
-- - the metric `operating_expenses`. A broker's 营业支出 is no cost of revenue, and storing it as
--   one would mislabel it. Kept and shown in "More from the filing", like the other segment metrics.
insert into market.metric (code, name, category, unit, is_flow, sort_order, notes) values
  ('operating_expenses', 'Operating expenses', 'segment', 'currency', true, 12,
   'A segment''s operating expenditure, as a Chinese securities firm states it per business line (营业支出, 2026-12-23).')
on conflict (code) do nothing;

insert into market.segment_axis (taxonomy, axis, kind, priority, required_member)
values ('cninfo', 'cninfo:分业务', 'business', 85, null)
on conflict do nothing;
