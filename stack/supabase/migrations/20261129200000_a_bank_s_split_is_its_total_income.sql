-- A bank's segment split is its total income (Phase 6c step 2b; the user's decisions of 2026-11-27).
--
-- WHY. Five Japanese banks state their business lines as gross operating profit (業務粗利益,
-- 連結粗利益, 実質業務粗利益): SMFG, Sumitomo Mitsui Trust, Resona, SBI Shinsei and Aozora. Each tags
-- that total on the segment-total context (measured 2026-11-29: SMFG `ConsolidatedGrossProfit`
-- ¥4,844,693 m, Resona `GrossOperatingProfit` ¥816,627 m), and EDINET version 5 (muffin-ingest#225)
-- anchors a split on it. Storing gross profit as revenue would mislabel it, so it is its own metric,
-- `total_income`, reconciled against the filing's own figure; the stock page labels it and takes
-- shares of it; classification reads it like revenue.
--
-- WHAT.
--   - `market.metric` gains `total_income`, category `segment`: it is stated only inside a
--     segment split, never in a statement, so the statement guards (an XBRL concept and a field
--     mapping per provider for every reported metric) exempt that category. The EDINET label
--     rule names the three bank lines, above the rule that skips any other 粗利益.
--   - `security_segment_current` appends `total_income` and `total_income_share_pct` (a share of
--     the split's own total, as `revenue_share_pct` is). Appended, so `create or replace` keeps the
--     grants; the spine lists its columns and does not read the new ones.
--   - `derive_segment_classification` reads total income as `segment-revenue`, only for a company
--     with no revenue split.
--   - EDINET's parser version goes to 6, so every report is read again under the new rule (no
--     provider request).
--
-- Guarded by tests/a-bank-s-split-is-its-total-income.sql.

insert into market.metric (code, name, category, unit, is_flow, sort_order, notes) values
  ('total_income', 'Total income', 'segment', 'currency', true, 15,
   'A bank''s business lines as its filing states them: gross operating profit, never revenue (2026-11-27).')
on conflict (code) do nothing;

insert into market.segment_note_rule (regulator, rule, pattern, role, priority, note) values
  ('edinet', 'label', '^(業務粗利益|連結粗利益|実質業務粗利益)$', 'total_income', 96,
   'A bank''s gross operating profit is its total income, never revenue (2026-11-29)')
on conflict (regulator, rule, pattern) do nothing;

update market.segment_parser set version = 6 where regulator = 'edinet' and version < 6;

create or replace view market.security_segment_current as
WITH newest AS (
         SELECT g.security_id,
            g.source_code,
            g.axis,
            max(g.period_ending) AS period_ending
           FROM market.security_segment_latest g
          WHERE g.partition_id = 1 AND g.period_type = 'annual'::text AND g.parent_member IS NULL
          GROUP BY g.security_id, g.source_code, g.axis
        ), latest AS (
         SELECT DISTINCT ON (g.security_id, g.source_code, g.axis, g.member_code, g.metric_code) g.security_id,
            g.source_code,
            g.axis,
            g.member_code,
            g.metric_code,
            g.value,
            g.currency_code,
            g.period_ending,
            g.accession_number,
            g.reconciled_to
           FROM market.security_segment_latest g
             JOIN newest n ON n.security_id = g.security_id AND n.source_code = g.source_code AND n.axis = g.axis AND n.period_ending = g.period_ending
          WHERE g.partition_id = 1 AND g.period_type = 'annual'::text AND g.parent_member IS NULL
          ORDER BY g.security_id, g.source_code, g.axis, g.member_code, g.metric_code, g.period_ending DESC
        ), pivoted AS (
         SELECT l.security_id,
            l.source_code,
            l.axis,
            l.member_code,
            max(l.currency_code) AS currency_code,
            max(l.period_ending) AS period_ending,
            max(l.accession_number) AS accession_number,
            max(l.reconciled_to) AS reconciled_to,
            max(l.value) FILTER (WHERE l.metric_code = 'revenue'::text) AS revenue,
            max(l.value) FILTER (WHERE l.metric_code = 'operating_income'::text) AS operating_income,
            max(l.value) FILTER (WHERE l.metric_code = 'capital_expenditure'::text) AS capital_expenditure,
            max(l.value) FILTER (WHERE l.metric_code = 'depreciation'::text) AS depreciation,
            max(l.value) FILTER (WHERE l.metric_code = 'cost_of_revenue'::text) AS cost_of_revenue,
            max(l.value) FILTER (WHERE l.metric_code = 'total_income'::text) AS total_income
           FROM latest l
          GROUP BY l.security_id, l.source_code, l.axis, l.member_code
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
    ast.value AS total_assets,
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
            WHEN ast.value IS NOT NULL AND ast.value <> 0::numeric THEN round(100::numeric * p.operating_income / ast.value, 2)
            ELSE NULL::numeric
        END AS return_on_segment_assets_pct,
    round(100::numeric * p.revenue / NULLIF(sum(p.revenue) OVER (PARTITION BY p.security_id, p.axis), 0::numeric), 2) AS revenue_share_pct,
    p.currency_code,
    p.period_ending,
    p.accession_number,
    p.reconciled_to,
    sm.country_iso2,
    sm.label AS member_label,
    lla.value AS long_lived_assets,
    gw.value AS goodwill,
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
     LEFT JOIN LATERAL ( SELECT g.value
           FROM market.security_segment_latest g
          WHERE g.security_id = p.security_id AND g.source_code = p.source_code AND g.axis = p.axis AND g.member_code = p.member_code AND g.metric_code = 'total_assets'::text AND g.period_type = 'instant'::text AND g.partition_id = 1 AND g.parent_member IS NULL AND g.period_ending <= p.period_ending
          ORDER BY g.period_ending DESC
         LIMIT 1) ast ON true
     LEFT JOIN LATERAL ( SELECT g.value
           FROM market.security_segment_latest g
          WHERE g.security_id = p.security_id AND g.source_code = p.source_code AND g.axis = p.axis AND g.member_code = p.member_code AND g.metric_code = 'long_lived_assets'::text AND g.period_type = 'instant'::text AND g.partition_id = 1 AND g.parent_member IS NULL AND g.period_ending <= p.period_ending
          ORDER BY g.period_ending DESC
         LIMIT 1) lla ON true
     LEFT JOIN LATERAL ( SELECT g.value
           FROM market.security_segment_latest g
          WHERE g.security_id = p.security_id AND g.source_code = p.source_code AND g.axis = p.axis AND g.member_code = p.member_code AND g.metric_code = 'goodwill'::text AND g.period_type = 'instant'::text AND g.partition_id = 1 AND g.parent_member IS NULL AND g.period_ending <= p.period_ending
          ORDER BY g.period_ending DESC
         LIMIT 1) gw ON true
     LEFT JOIN LATERAL ( SELECT al_1.concept_code
           FROM market.segment_alias al_1
          WHERE al_1.member_code = p.member_code AND (al_1.security_id = p.security_id OR al_1.security_id IS NULL)
          ORDER BY (al_1.security_id IS NOT NULL) DESC
         LIMIT 1) al ON true
     LEFT JOIN market.segment_concept c ON c.code = al.concept_code
  WHERE p.source_rank = 1 AND p.period_ending = p.source_newest;

CREATE OR REPLACE FUNCTION market.derive_segment_classification()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'market', 'pg_catalog', 'pg_temp'
AS $function$
declare written integer := 0;
begin
  -- ONE AXIS PER (SECURITY, METRIC), AND THE DENOMINATOR IS THE WHOLE SPLIT.
  --
  -- 1. UNIONING THE AXES IS THE DOUBLE COUNT THIS SCHEMA IS BUILT TO PREVENT. AWS is disclosed
  --    twice — `amzn:AmazonWebServicesMember` on the product axis and
  --    `amzn:AmazonWebServicesSegmentMember` on the business axis, same 128,725,000,000 — so
  --    taking both put 257,450,000,000 of cloud into a denominator that also counted it twice, and
  --    reported information technology at 0.3066 where the truth is 0.1796. The shares still
  --    summed to 1.0, which is exactly why it survived a first reading.
  --
  -- 2. A DENOMINATOR OF ONLY THE MAPPED MEMBERS INVENTS CERTAINTY. Amazon's profit is disclosed by
  --    business segment, two of those three segments are GEOGRAPHIC and deliberately have no
  --    concept, so dividing by the mapped total alone reported information technology at 1.0000 —
  --    "Amazon is 100% a technology company by profit". Dividing by the whole split gives 47/79 =
  --    0.5949, both the honest number and the well-known one.
  --
  -- The axis is chosen per METRIC because a filer may disclose revenue on one and profit on
  -- another. Most mapped members wins, then the axis's declared priority, then the name so the
  -- choice is deterministic.
  with latest as (
    -- ONE AGGREGATE, NOT A CORRELATED SUBQUERY PER ROW. Same answer, 191,098 fewer scans.
    select security_id, axis, metric_code, max(period_ending) as pe
    from market.security_segment
    where partition_id = 1 and period_type = 'annual'
    group by 1, 2, 3
  ),
  candidate as (
    select
      c.security_id, c.axis, g.metric_code,
      count(*) filter (where sc.node_id is not null) as mapped_members,
      max(a.priority) as axis_priority
    from market.security_segment g
    -- THE SPINE, NOT THE VIEW. Whole-table access is what migration 158 materialised it for.
    join market.security_segment_spine c
      on c.security_id = g.security_id and c.axis = g.axis and c.member_code = g.member_code
    join market.segment_axis a on a.axis = g.axis
    left join market.segment_concept sc on sc.code = c.concept_code
    where g.partition_id = 1 and g.period_type = 'annual'
      and c.kind in ('product', 'business')
    group by c.security_id, c.axis, g.metric_code
  ),
  chosen as (
    select distinct on (security_id, metric_code) security_id, metric_code, axis
    from candidate
    where mapped_members > 0
    order by security_id, metric_code, mapped_members desc, axis_priority desc, axis
  ),
  -- The split's FULL total, including members nobody has mapped. This is the denominator.
  split_total as (
    select g.security_id, g.metric_code, sum(greatest(g.value, 0)) as total
    from market.security_segment g
    join chosen ch
      on ch.security_id = g.security_id and ch.metric_code = g.metric_code and ch.axis = g.axis
    join latest l
      on l.security_id = g.security_id and l.axis = g.axis and l.metric_code = g.metric_code
    where g.partition_id = 1 and g.period_type = 'annual' and g.period_ending = l.pe
    group by g.security_id, g.metric_code
  ),
  -- Several members can map to one node (a filer disclosing "AWS" and "Cloud services"
  -- separately), so collapse before dividing — and before the insert, or the statement carries the
  -- same conflict key twice and Postgres rejects the whole thing with SQLSTATE 21000.
  by_node as (
    -- CLAMPED AT THE NODE, NOT THE MEMBER. A business line that nets a loss contributes nothing,
    -- and summing only its profitable members would report a division as earning money the company
    -- did not make. The DENOMINATOR clamps per member instead, because members nobody has mapped
    -- have no node to net into — the asymmetry is deliberate and keeps every weight in [0, 1].
    select g.security_id, g.metric_code, sc.node_id, greatest(sum(g.value), 0) as value
    from market.security_segment g
    join chosen ch
      on ch.security_id = g.security_id and ch.metric_code = g.metric_code and ch.axis = g.axis
    join market.security_segment_spine c
      on c.security_id = g.security_id and c.axis = g.axis and c.member_code = g.member_code
    join market.segment_concept sc on sc.code = c.concept_code
    join latest l
      on l.security_id = g.security_id and l.axis = g.axis and l.metric_code = g.metric_code
    where g.partition_id = 1 and g.period_type = 'annual' and sc.node_id is not null
      and g.period_ending = l.pe
    group by g.security_id, g.metric_code, sc.node_id
  ),
  emitted as (
    insert into market.security_taxonomy (security_id, node_id, source_code, weight, as_of)
    select
      n.security_id, n.node_id,
      -- A BANK'S TOTAL INCOME IS READ LIKE REVENUE (the user's decision of 2026-11-27): its
      -- business lines are stated as gross operating profit and it has no revenue split.
      case when n.metric_code in ('revenue', 'total_income') then 'segment-revenue'
           else 'segment-profit' end,
      -- CLAMPED AT ZERO IN BOTH THE NUMERATOR AND THE DENOMINATOR (`greatest` above). A segment
      -- can lose money, and a negative in the denominator makes a share EXCEED 1 — with cloud +48
      -- and retail -8 an unclamped share is 48/40 = 1.2. A negative weight would also sort a
      -- loss-making division above a profitable one under `order by weight desc`.
      round(n.value / nullif(t.total, 0), 4),
      now()
    from by_node n
    join split_total t
      on t.security_id = n.security_id and t.metric_code = n.metric_code
    where n.metric_code in ('revenue', 'operating_income', 'total_income')
      and t.total > 0
      -- ONLY WHERE THE COMPANY HAS NO REVENUE SPLIT. Both would emit `segment-revenue` for one
      -- node, and one statement carrying a conflict key twice fails whole (SQLSTATE 21000).
      and not (n.metric_code = 'total_income' and exists (
        select 1 from by_node r where r.security_id = n.security_id and r.metric_code = 'revenue'))
    -- `do update`, not `do nothing`: these rows are DERIVED, so a recomputation must replace them.
    -- The memberships that upsert `do nothing` are editorial choices a redeploy must not revert; a
    -- share of revenue is arithmetic and has no curation to protect.
    on conflict (security_id, node_id, source_code)
      do update set weight = excluded.weight, as_of = excluded.as_of
    returning 1
  )
  select count(*) into written from emitted;

  -- AN UPSERT CANNOT RETRACT. A security whose segments stopped mapping to a node keeps the weight
  -- written last time, for ever, looking freshly derived — the same defect the performance cache
  -- had, where a period the refresh stopped producing outlived the fix that stopped producing it.
  --
  -- THE SPINE HERE TOO. This `not exists` is correlated over `security_taxonomy`, so reading the
  -- view made it the third whole-table evaluation in one statement.
  delete from market.security_taxonomy st
   where st.source_code in ('segment-revenue', 'segment-profit')
     and not exists (
       select 1 from market.security_segment_spine c
       join market.segment_concept sc on sc.code = c.concept_code
       where c.security_id = st.security_id and sc.node_id = st.node_id
         and c.kind in ('product', 'business')
     );

  return written;
end $function$;
