-- AN INSURER'S PREMIUMS BY SEGMENT ARE A SPLIT OF THEIR OWN (the user's decision, 2026-12-25: shown as
-- "Premiums", never mixed with or compared to revenue).
--
-- WHY. Arch, Everest, RenaissanceRe and AXIS state premiums by segment and no revenue, so they had no
-- split at all. Travelers and AIG state their revenue by region, and only premiums by business.
-- Measured over the 1,384 annual reports of 118 insurers held that day: 60 companies state a premiums
-- split that adds up, and reading it changes no other figure (muffin-ingest#301).
--
-- WHAT.
--   * `market.metric` gains `premiums`, category `segment`, as `total_income` was.
--   * SEC's vocabulary: premiums earned, and the same figure as the insurers' schedule states it,
--     for the insurers' industry codes only. Premiums WRITTEN are another figure and are not read.
--   * `security_segment_premiums` serves them, and the two revenue views leave them out. A premium
--     row there would be a line with no revenue, and on a shared axis could outnumber the lines that
--     have some, which is how the page chooses an axis.
--   * The insurers' filings are read again. Their documents are held, so it asks SEC nothing.
--
-- APPLY AFTER muffin-ingest#301 IS ROLLED: the re-read is spent on the reader that is running.

insert into market.metric (code, name, category, unit, is_flow, sort_order, notes) values
  ('premiums', 'Premiums', 'segment', 'currency', true, 16,
   'An insurer''s premiums earned, by segment, as its filing states them. Never revenue (2026-12-25).')
on conflict (code) do nothing;

insert into market.segment_total_concept
  (regulator, metric_code, concept, priority, fallback, sic_from, sic_to) values
  ('sec', 'premiums', 'PremiumsEarnedNet', 100, false, 6300, 6411),
  ('sec', 'premiums', 'SupplementaryInsuranceInformationPremiumRevenue', 50, false, 6300, 6411)
on conflict do nothing;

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
          WHERE g.partition_id = 1 AND g.parent_member IS NULL AND g.metric_code <> 'premiums'::text AND (g.period_type = 'annual'::text OR g.period_type = 'instant'::text AND (g.metric_code = ANY (ARRAY['total_assets'::text, 'long_lived_assets'::text, 'goodwill'::text])))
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

create or replace view market.security_segment_detail as
WITH newest AS (
         SELECT g.security_id,
            g.source_code,
            g.parent_axis,
            g.parent_member,
            g.axis,
            max(g.period_ending) AS period_ending
           FROM market.security_segment_latest g
          WHERE g.partition_id = 1 AND g.period_type = 'annual'::text AND g.parent_member IS NOT NULL AND g.metric_code <> 'premiums'::text AND (EXISTS ( SELECT 1
                   FROM market.security_segment_current c_1
                  WHERE c_1.security_id = g.security_id AND c_1.source_code = g.source_code AND c_1.period_ending = g.period_ending))
          GROUP BY g.security_id, g.source_code, g.parent_axis, g.parent_member, g.axis
        ), latest AS (
         SELECT DISTINCT ON (g.security_id, g.parent_member, g.axis, g.member_code, g.metric_code) g.security_id,
            g.parent_axis,
            g.parent_member,
            g.axis,
            g.member_code,
            g.metric_code,
            g.value,
            g.currency_code,
            g.period_ending
           FROM market.security_segment_latest g
             JOIN newest n ON n.security_id = g.security_id AND n.source_code = g.source_code AND NOT n.parent_axis IS DISTINCT FROM g.parent_axis AND n.parent_member = g.parent_member AND n.axis = g.axis AND n.period_ending = g.period_ending
          WHERE g.partition_id = 1 AND g.period_type = 'annual'::text AND g.parent_member IS NOT NULL AND g.metric_code <> 'premiums'::text
          ORDER BY g.security_id, g.parent_member, g.axis, g.member_code, g.metric_code, g.period_ending DESC
        ), pivoted AS (
         SELECT l.security_id,
            l.parent_axis,
            l.parent_member,
            l.axis,
            l.member_code,
            max(l.currency_code) AS currency_code,
            max(l.period_ending) AS period_ending,
            max(l.value) FILTER (WHERE l.metric_code = 'revenue'::text) AS revenue,
            max(l.value) FILTER (WHERE l.metric_code = 'operating_income'::text) AS operating_income
           FROM latest l
          GROUP BY l.security_id, l.parent_axis, l.parent_member, l.axis, l.member_code
        )
 SELECT p.security_id,
    p.parent_axis,
    p.parent_member,
    p.axis,
    p.member_code,
    c.code AS concept_code,
    c.name AS concept_name,
    p.revenue,
    p.operating_income,
    round(100::numeric * p.revenue / NULLIF(sum(p.revenue) OVER (PARTITION BY p.security_id, p.parent_member, p.axis), 0::numeric), 2) AS share_of_parent_pct,
    p.currency_code,
    p.period_ending
   FROM pivoted p
     LEFT JOIN LATERAL ( SELECT al_1.concept_code
           FROM market.segment_alias al_1
          WHERE al_1.member_code = p.member_code AND (al_1.security_id = p.security_id OR al_1.security_id IS NULL)
          ORDER BY (al_1.security_id IS NOT NULL) DESC
         LIMIT 1) al ON true
     LEFT JOIN market.segment_concept c ON c.code = al.concept_code;

create or replace view market.security_segment_premiums as
with stated as (
  select g.security_id, g.source_code, g.axis, g.member_code, g.value, g.currency_code,
         g.period_ending, g.accession_number, g.reconciled_to,
         max(g.period_ending) over (partition by g.security_id) as newest
    from market.security_segment_latest g
   where g.metric_code = 'premiums' and g.partition_id = 1 and g.period_type = 'annual'
     and g.parent_member is null
)
select p.security_id,
       p.axis,
       coalesce(sm.kind, a.kind) as kind,
       p.member_code,
       c.name as concept_name,
       sm.label as member_label,
       p.value as premiums,
       round(100 * p.value / nullif(sum(p.value) over (partition by p.security_id, p.axis), 0), 2)
         as premiums_share_pct,
       p.reconciled_to,
       p.currency_code,
       p.period_ending,
       p.accession_number,
       p.source_code
  from stated p
  cross join lateral (select ax.kind from market.segment_axis ax where ax.axis = p.axis
                       order by ax.priority desc, ax.taxonomy limit 1) a
  left join market.segment_member sm on sm.member_code = p.member_code
  left join lateral (select al.concept_code from market.segment_alias al
                      where al.member_code = p.member_code
                        and (al.security_id = p.security_id or al.security_id is null)
                      order by (al.security_id is not null) desc limit 1) al on true
  left join market.segment_concept c on c.code = al.concept_code
 where p.period_ending = p.newest;

comment on view market.security_segment_premiums is
  'An insurer''s premiums earned by segment, for its newest year that states them. Not revenue.';
grant select on market.security_segment_premiums to anon, authenticated, service_role;

-- Read again: every SEC filing of an insurer that has been read (6,000 of 120 companies).
update market.security_filing f
   set segments_parser_version = null
  from market.security s
 where s.security_id = f.security_id
   and s.sic ~ '^[0-9]+$' and s.sic::int between 6300 and 6411
   and f.source_code in ('sec-submissions', 'sec-filings')
   and f.is_xbrl and f.segments_parsed_at is not null;
