do $$
declare k char;
begin
  select c.relkind into k from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'market' and c.relname = 'security_segment_quarter';
  if k = 'm' then execute 'drop materialized view if exists market.security_segment_quarter cascade';
  elsif k = 'v' then execute 'drop view if exists market.security_segment_quarter cascade';
  end if;
end $$;
create view market.security_segment_quarter as
WITH stated AS (
         SELECT g.security_id,
            g.source_code,
            g.axis,
            g.member_code,
            g.metric_code,
            g.value,
            g.currency_code,
            g.period_ending,
            g.accession_number,
            g.reconciled_to,
            dense_rank() OVER (PARTITION BY g.security_id ORDER BY g.period_ending DESC, ds.priority DESC NULLS LAST, g.source_code) AS nth
           FROM market.security_segment_latest g
             LEFT JOIN market.data_source ds ON ds.code = g.source_code
          WHERE g.partition_id = 1 AND g.parent_member IS NULL AND g.period_type = 'quarter'::text AND (g.metric_code = ANY (ARRAY['revenue'::text, 'operating_income'::text])) AND NOT (EXISTS ( SELECT 1
                   FROM market.security_segment y
                  WHERE y.security_id = g.security_id AND y.partition_id = 1 AND y.parent_member IS NULL AND y.period_type = 'annual'::text AND y.metric_code <> 'premiums'::text))
        ), pivoted AS (
         SELECT s.security_id,
            s.source_code,
            s.axis,
            s.member_code,
            s.period_ending,
            max(s.currency_code) AS currency_code,
            max(s.accession_number) AS accession_number,
            max(s.reconciled_to) FILTER (WHERE s.metric_code = 'revenue'::text) AS reconciled_to,
            max(s.value) FILTER (WHERE s.metric_code = 'revenue'::text) AS revenue,
            max(s.value) FILTER (WHERE s.metric_code = 'operating_income'::text) AS operating_income
           FROM stated s
          WHERE s.nth = 1
          GROUP BY s.security_id, s.source_code, s.axis, s.member_code, s.period_ending
        ), split AS (
         SELECT v.security_id,
            v.source_code,
            v.axis,
            v.member_code,
            v.period_ending,
            v.currency_code,
            v.accession_number,
            v.reconciled_to,
            v.revenue,
            v.operating_income,
            count(v.revenue) OVER (PARTITION BY v.security_id, v.axis) AS lines
           FROM pivoted v
        )
 SELECT p.security_id,
    p.axis,
    COALESCE(sm.kind, a.kind) AS kind,
    p.member_code,
    c.name AS concept_name,
    sm.label AS member_label,
    p.revenue,
    p.operating_income,
        CASE
            WHEN p.revenue <> 0::numeric THEN round(100::numeric * p.operating_income / p.revenue, 2)
            ELSE NULL::numeric
        END AS operating_margin_pct,
    p.reconciled_to,
    p.currency_code,
    p.period_ending,
    p.accession_number,
    p.source_code
   FROM split p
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
  WHERE p.revenue IS NOT NULL AND p.lines > 1;
