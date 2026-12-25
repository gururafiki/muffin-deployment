do $$
declare k char;
begin
  select c.relkind into k from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'market' and c.relname = 'security_segment_premiums';
  if k = 'm' then execute 'drop materialized view if exists market.security_segment_premiums cascade';
  elsif k = 'v' then execute 'drop view if exists market.security_segment_premiums cascade';
  end if;
end $$;
create view market.security_segment_premiums as
WITH stated AS (
         SELECT g.security_id,
            g.source_code,
            g.axis,
            g.member_code,
            g.value,
            g.currency_code,
            g.period_ending,
            g.accession_number,
            g.reconciled_to,
            max(g.period_ending) OVER (PARTITION BY g.security_id) AS newest
           FROM market.security_segment_latest g
          WHERE g.metric_code = 'premiums'::text AND g.partition_id = 1 AND g.period_type = 'annual'::text AND g.parent_member IS NULL
        )
 SELECT p.security_id,
    p.axis,
    COALESCE(sm.kind, a.kind) AS kind,
    p.member_code,
    c.name AS concept_name,
    sm.label AS member_label,
    p.value AS premiums,
    round(100::numeric * p.value / NULLIF(sum(p.value) OVER (PARTITION BY p.security_id, p.axis), 0::numeric), 2) AS premiums_share_pct,
    p.reconciled_to,
    p.currency_code,
    p.period_ending,
    p.accession_number,
    p.source_code
   FROM stated p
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
  WHERE p.period_ending = p.newest;
