do $$
declare k char;
begin
  select c.relkind into k from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'market' and c.relname = 'security_segment_other';
  if k = 'm' then execute 'drop materialized view if exists market.security_segment_other cascade';
  elsif k = 'v' then execute 'drop view if exists market.security_segment_other cascade';
  end if;
end $$;
create view market.security_segment_other as
WITH newest AS (
         SELECT security_segment.security_id,
            max(security_segment.period_ending) AS period_ending
           FROM market.security_segment
          WHERE security_segment.period_type = 'annual'::text
          GROUP BY security_segment.security_id
        ), ranked AS (
         SELECT g.security_id,
            g.source_code,
            g.axis,
            g.member_code,
            g.parent_axis,
            g.parent_member,
            g.qualifiers,
            g.metric_code,
            g.period_type,
            g.period_ending,
            g.period_start,
            g.value,
            g.currency_code,
            g.partition_id,
            g.accession_number,
            f.filing_date,
            dense_rank() OVER (PARTITION BY g.security_id, g.axis, g.qualifiers, g.metric_code, g.period_type, g.period_ending ORDER BY f.filing_date DESC NULLS LAST, g.accession_number DESC) AS filing_rank
           FROM market.security_segment g
             JOIN newest n ON n.security_id = g.security_id
             LEFT JOIN market.security_filing f ON f.security_id = g.security_id AND f.accession_number = g.accession_number
          WHERE (g.period_type = 'annual'::text OR g.period_type = 'instant'::text AND (EXISTS ( SELECT 1
                   FROM market.security_segment y
                  WHERE y.security_id = g.security_id AND y.period_type = 'annual'::text AND y.period_ending = g.period_ending))) AND g.period_ending > (n.period_ending - '2 years 11 mons'::interval)
        )
 SELECT r.security_id,
    r.source_code,
    r.axis,
    COALESCE(sm.kind, a.kind) AS kind,
    r.member_code,
    sm.label AS member_label,
    sm.country_iso2,
    r.parent_axis,
    r.parent_member,
    r.qualifiers,
    r.metric_code,
    r.period_type,
    r.period_ending,
    r.period_start,
    r.value,
    r.currency_code,
    r.partition_id,
    r.accession_number,
    r.filing_date
   FROM ranked r
     LEFT JOIN LATERAL ( SELECT ax.kind
           FROM market.segment_axis ax
          WHERE ax.axis = r.axis
          ORDER BY ax.priority DESC, ax.taxonomy
         LIMIT 1) a ON true
     LEFT JOIN market.segment_member sm ON sm.member_code = r.member_code
  WHERE r.filing_rank = 1 AND (r.qualifiers <> ''::text OR r.partition_id <> 1);
