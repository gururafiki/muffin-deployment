-- THE SEGMENT VIEW READS ITS TABLE ONCE.
--
-- `refresh_segment_spine` reads `security_segment_current` whole, every hour, from pg_cron. Its
-- median run went from 82 s (2026-12-05) to 155 s (2026-12-24) and its slowest reached 418-482 s on
-- busy hours, against a 600 s bound and a 400 s alert.
--
-- WHERE THE TIME WENT, measured on production 2026-12-25 (149.7 s, 5.15 M rows held, 72,355 served):
--   * 115 s in three LATERAL lookups per served row, for each member's total assets, long-lived
--     assets and goodwill at or before its split's period;
--   * 27 s ranking `security_segment` by filing TWICE, once to find each axis's newest annual period
--     and once to take its rows.
--
-- WHAT CHANGES. One pass: the annual figures and the three balance-sheet ones are read together, the
-- newest annual period of each axis is a window over them, and the pivot picks each member's newest
-- balance-sheet figure at or before that period. The columns, their order and the rows do not change.
--
-- PROVEN ON PRODUCTION'S ROWS (read-only): 72,355 rows before and after, none gone and none added
-- (`except all` both ways), in 26.7 s against 149.7. One company's read, which is what the app sends,
-- takes 1.5-5.7 ms against 2.7-10.9: every window partitions by `security_id`, so the filter still
-- reaches the primary key.
--
-- `create or replace` keeps the grants and the spine built on it, since no column moves.
-- Guard: tests/the-whole-segment-view-reads-its-table-once.sql.

create or replace view market.security_segment_current as
WITH stated AS (
         SELECT g.security_id,
            g.source_code,
            g.axis,
            g.member_code,
            g.metric_code,
            g.period_type,
            g.period_ending,
            g.value,
            g.currency_code,
            g.accession_number,
            g.reconciled_to,
            max(g.period_ending) FILTER (WHERE g.period_type = 'annual'::text) OVER (PARTITION BY g.security_id, g.source_code, g.axis) AS newest
           FROM market.security_segment_latest g
          WHERE g.partition_id = 1 AND g.parent_member IS NULL
            AND (g.period_type = 'annual'::text OR g.period_type = 'instant'::text AND g.metric_code IN ('total_assets', 'long_lived_assets', 'goodwill'))
        ), pivoted AS (
         SELECT l.security_id,
            l.source_code,
            l.axis,
            l.member_code,
            max(l.currency_code) FILTER (WHERE l.period_type = 'annual'::text) AS currency_code,
            max(l.newest) AS period_ending,
            max(l.accession_number) FILTER (WHERE l.period_type = 'annual'::text) AS accession_number,
            max(l.reconciled_to) FILTER (WHERE l.period_type = 'annual'::text) AS reconciled_to,
            max(l.value) FILTER (WHERE l.period_type = 'annual'::text AND l.metric_code = 'revenue'::text) AS revenue,
            max(l.value) FILTER (WHERE l.period_type = 'annual'::text AND l.metric_code = 'operating_income'::text) AS operating_income,
            max(l.value) FILTER (WHERE l.period_type = 'annual'::text AND l.metric_code = 'capital_expenditure'::text) AS capital_expenditure,
            max(l.value) FILTER (WHERE l.period_type = 'annual'::text AND l.metric_code = 'depreciation'::text) AS depreciation,
            max(l.value) FILTER (WHERE l.period_type = 'annual'::text AND l.metric_code = 'cost_of_revenue'::text) AS cost_of_revenue,
            max(l.value) FILTER (WHERE l.period_type = 'annual'::text AND l.metric_code = 'total_income'::text) AS total_income,
            (array_agg(l.value ORDER BY l.period_ending DESC) FILTER (WHERE l.period_type = 'instant'::text AND l.metric_code = 'total_assets'::text))[1] AS total_assets,
            (array_agg(l.value ORDER BY l.period_ending DESC) FILTER (WHERE l.period_type = 'instant'::text AND l.metric_code = 'long_lived_assets'::text))[1] AS long_lived_assets,
            (array_agg(l.value ORDER BY l.period_ending DESC) FILTER (WHERE l.period_type = 'instant'::text AND l.metric_code = 'goodwill'::text))[1] AS goodwill
           FROM stated l
          WHERE l.period_type = 'annual'::text AND l.period_ending = l.newest OR l.period_type = 'instant'::text AND l.period_ending <= l.newest
          GROUP BY l.security_id, l.source_code, l.axis, l.member_code
         HAVING count(*) FILTER (WHERE l.period_type = 'annual'::text) > 0
        ), ranked AS (
         SELECT q.security_id,
            q.source_code,
            q.axis,
            q.member_code,
            q.currency_code,
            q.period_ending,
            q.accession_number,
            q.reconciled_to,
            q.revenue,
            q.operating_income,
            q.capital_expenditure,
            q.depreciation,
            q.cost_of_revenue,
            q.total_income,
            q.total_assets,
            q.long_lived_assets,
            q.goodwill,
            max(q.period_ending) OVER (PARTITION BY q.security_id, q.source_code) AS source_newest,
            ds.priority AS source_priority
           FROM pivoted q
             LEFT JOIN market.data_source ds ON ds.code = q.source_code
        ), chosen AS (
         SELECT r.security_id,
            r.source_code,
            r.axis,
            r.member_code,
            r.currency_code,
            r.period_ending,
            r.accession_number,
            r.reconciled_to,
            r.revenue,
            r.operating_income,
            r.capital_expenditure,
            r.depreciation,
            r.cost_of_revenue,
            r.total_income,
            r.total_assets,
            r.long_lived_assets,
            r.goodwill,
            r.source_newest,
            r.source_priority,
            dense_rank() OVER (PARTITION BY r.security_id ORDER BY r.source_newest DESC, r.source_priority DESC NULLS LAST, r.source_code) AS source_rank
           FROM ranked r
        )
 SELECT p.security_id,
    p.axis,
    COALESCE(sm.kind, a.kind) AS kind,
    p.member_code,
    c.code AS concept_code,
    c.name AS concept_name,
    p.revenue,
    p.operating_income,
    p.capital_expenditure,
    p.depreciation,
    p.cost_of_revenue,
    p.total_assets,
        CASE
            WHEN p.revenue IS NOT NULL AND p.revenue <> 0::numeric THEN round(100::numeric * p.operating_income / p.revenue, 2)
            ELSE NULL::numeric
        END AS operating_margin_pct,
        CASE
            WHEN p.revenue IS NOT NULL AND p.revenue <> 0::numeric AND p.cost_of_revenue IS NOT NULL THEN round(100::numeric * (p.revenue - p.cost_of_revenue) / p.revenue, 2)
            ELSE NULL::numeric
        END AS gross_margin_pct,
        CASE
            WHEN p.depreciation IS NOT NULL AND p.depreciation <> 0::numeric THEN round(p.capital_expenditure / p.depreciation, 2)
            ELSE NULL::numeric
        END AS capex_to_depreciation,
        CASE
            WHEN p.total_assets IS NOT NULL AND p.total_assets <> 0::numeric THEN round(100::numeric * p.operating_income / p.total_assets, 2)
            ELSE NULL::numeric
        END AS return_on_segment_assets_pct,
    round(100::numeric * p.revenue / NULLIF(sum(p.revenue) OVER (PARTITION BY p.security_id, p.axis), 0::numeric), 2) AS revenue_share_pct,
    p.currency_code,
    p.period_ending,
    p.accession_number,
    p.reconciled_to,
    sm.country_iso2,
    sm.label AS member_label,
    p.long_lived_assets,
    p.goodwill,
    p.source_code,
    p.total_income,
    round(100::numeric * p.total_income / NULLIF(sum(p.total_income) OVER (PARTITION BY p.security_id, p.axis), 0::numeric), 2) AS total_income_share_pct
   FROM chosen p
     CROSS JOIN LATERAL ( SELECT ax.kind
           FROM market.segment_axis ax
          WHERE ax.axis = p.axis
          ORDER BY ax.priority DESC, ax.taxonomy
         LIMIT 1) a
     LEFT JOIN market.segment_member sm ON sm.member_code = p.member_code
     LEFT JOIN LATERAL ( SELECT al_1.concept_code
           FROM market.segment_alias al_1
          WHERE al_1.member_code = p.member_code AND (al_1.security_id = p.security_id OR al_1.security_id IS NULL)
          ORDER BY (al_1.security_id IS NOT NULL) DESC
         LIMIT 1) al ON true
     LEFT JOIN market.segment_concept c ON c.code = al.concept_code
  WHERE p.source_rank = 1 AND p.period_ending = p.source_newest;
