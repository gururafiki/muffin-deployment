-- A READ SEGMENT-NOTE TABLE IS SERVED TOO (the user, 2026-12-12).
--
-- The note readers keep only a read table's metric lines as figures (`security_segment`). Its
-- elimination columns (調整額, 消去, `Eliminations`), its intersegment-revenue rows and its
-- impairment rows were stored only in the printed copy (`segment_note_table`, 20261207160000), and
-- this view served printed copies only for tables NOT read, so those figures were on no page.
-- Japan Tobacco's FY2025 business table holds an elimination column and five such rows. The view
-- now serves every table of the newest note; muffin-ui#150 labels a read one as the source of the
-- figures above.
--
-- The columns do not change, so `create or replace` keeps the view's grants.
-- Guarded by tests/a-segment-note-table-not-read-is-served.sql.
create or replace view market.security_segment_note_table as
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
     JOIN market.segment_note_table t ON t.accession_number = n.accession_number;
