do $$
declare k char;
begin
  select c.relkind into k from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'market' and c.relname = 'security_segment_note_table';
  if k = 'm' then execute 'drop materialized view if exists market.security_segment_note_table cascade';
  elsif k = 'v' then execute 'drop view if exists market.security_segment_note_table cascade';
  end if;
end $$;
create view market.security_segment_note_table as
WITH newest AS (
         SELECT DISTINCT ON (f.security_id) f.security_id,
            f.accession_number,
            f.filing_date
           FROM market.security_filing f
          WHERE (EXISTS ( SELECT 1
                   FROM market.segment_note_table t_1
                  WHERE t_1.accession_number = f.accession_number))
          ORDER BY f.security_id, f.filing_date DESC NULLS LAST, f.accession_number DESC
        )
 SELECT n.security_id,
    t.source_code,
    t.accession_number,
    n.filing_date,
    t."position",
    t.block,
    t.heading,
    t.rows,
    t.kind,
    t.outcome,
    t.scale
   FROM newest n
     JOIN market.segment_note_table t ON t.accession_number = n.accession_number
  WHERE t.outcome <> 'read'::text;
