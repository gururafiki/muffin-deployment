-- EVERY TABLE OF A SEGMENT NOTE IS KEPT AS THE FILING PRINTED IT.
--
-- WHY (the user, 2026-12-07). The note readers (EDINET, ESEF) keep the lines they read and cannot
-- place, but drop whole tables: summed once per run at the current parsers, EDINET read 150,834
-- tables in 23,937 reports' segment notes and turned 64,791 into facts; ESEF 2,539 of 19,742. The
-- rest are goodwill and impairment by segment, major customers, reconciliations, assets by region,
-- text tables naming what each segment sells, and splits the reader could not interpret. Decided:
-- every table is kept, text included, and the stock page shows as printed the tables whose figures
-- are not already on it.
--
-- ONE ROW PER TABLE OF A FILING, written by the note lane's stage 2 and replaced whenever the filing
-- is read again, as its segment rows are. Per ACCESSION, not per security: a filing serves every
-- listing of its filer, and `security_filing` says which. `rows` holds the cells the reader saw,
-- before any number convention was applied, so a `1.234,5` stays as printed. `outcome` is what the
-- reader did with the table: `read` (its figures are in `security_segment`) or why it read none.

create table if not exists market.segment_note_table (
    source_code      text not null references market.data_source (code),
    accession_number text not null,
    -- The table's place in the note, from 0.
    position         integer not null check (position >= 0),
    -- The text block the note came from (a concept name).
    block            text,
    -- The text before the table, as the reader saw it: a heading, a unit line, a sentence.
    heading          text not null default '',
    rows             jsonb not null check (jsonb_typeof(rows) = 'array'),
    -- business | product | geography, as the reader judged it, or `skip`, or null when unknown.
    kind             text,
    outcome          text not null check (outcome in (
                         'read', 'no_kind', 'skipped_kind', 'no_unit', 'no_anchor', 'duplicate'
                     )),
    -- The unit the reader found (1e6 for 百万円), or null.
    scale            numeric,
    parser_version   integer not null,
    as_of            timestamptz not null,
    primary key (source_code, accession_number, position)
);

create index if not exists segment_note_table_accession on market.segment_note_table (accession_number);

comment on table market.segment_note_table is
  'Every table of a filing''s segment note, as printed: the heading, the cells, and what the note '
  'reader did with it. Replaced when the filing is read again. Served by '
  '`security_segment_note_table`, which shows the newest report''s tables not read into facts.';

-- Reachability, the convention every `market` table follows.
grant select, insert, update, delete on market.segment_note_table to service_role, ingest_rw;
grant select on market.segment_note_table to anon, authenticated, metrics_ro;

alter table market.segment_note_table enable row level security;
drop policy if exists segment_note_table_public_read on market.segment_note_table;
create policy segment_note_table_public_read on market.segment_note_table for select using (true);

-- THE PAGE SHOWS THE NEWEST REPORT'S TABLES THAT WERE NOT READ (the user, 2026-12-07). A read
-- table's figures are already on the page as a split or in "More from the filing", so showing it
-- again would state them twice. "Newest" is the latest filing of the security that has a note.
drop view if exists market.security_segment_note_table;
create view market.security_segment_note_table as
with newest as (
    select distinct on (f.security_id) f.security_id, f.accession_number, f.filing_date
      from market.security_filing f
     where exists (select 1 from market.segment_note_table t
                    where t.accession_number = f.accession_number)
     order by f.security_id, f.filing_date desc nulls last, f.accession_number desc
)
select n.security_id, t.source_code, t.accession_number, n.filing_date, t.position, t.block,
       t.heading, t.rows, t.kind, t.outcome, t.scale
  from newest n
  join market.segment_note_table t on t.accession_number = n.accession_number
 where t.outcome <> 'read';

grant select on market.security_segment_note_table to anon, authenticated, service_role, metrics_ro;
