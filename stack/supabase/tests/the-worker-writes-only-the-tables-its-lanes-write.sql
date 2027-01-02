-- THE INGEST WORKER WRITES ONLY THE TABLES ITS LANES WRITE (migration 20261219120000).
--
-- `market.worker_writes()` names them. Everything else in `market` must be read-only to
-- `ingest_rw`, including a table created after the migration ran, and above all the control tables
-- a lane must never rewrite: its own parser version, the segment vocabulary, the regulator rows.

\set ON_ERROR_STOP on

begin;

do $$
declare
  bad text;
  t text;
begin
  -- Every name in the list exists: a stale name would grant nothing and read as a lane covered.
  select string_agg(w, ', ') into bad
    from market.worker_writes() w where to_regclass('market.' || w) is null;
  if bad is not null then
    raise exception 'market.worker_writes() names tables that do not exist: %', bad;
  end if;

  -- The worker can write exactly the listed tables. Partitions are left out: writes go through
  -- their parent, whose grant is the one checked.
  select string_agg(c.relname, ', ' order by c.relname) into bad
    from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'market' and c.relkind in ('r', 'p') and not c.relispartition
     and (has_table_privilege('ingest_rw', c.oid, 'insert')
          or has_table_privilege('ingest_rw', c.oid, 'update')
          or has_table_privilege('ingest_rw', c.oid, 'delete'))
     and c.relname not in (select * from market.worker_writes());
  if bad is not null then
    raise exception 'ingest_rw can write market tables no lane writes: %', bad;
  end if;
  select string_agg(w, ', ') into bad
    from market.worker_writes() w
   where not (has_table_privilege('ingest_rw', 'market.' || w, 'insert')
              and has_table_privilege('ingest_rw', 'market.' || w, 'update')
              and has_table_privilege('ingest_rw', 'market.' || w, 'delete'));
  if bad is not null then
    raise exception 'ingest_rw cannot write tables its lanes write: %', bad;
  end if;

  -- The control tables the note named, by name: a lane that could raise its own parser version
  -- could stamp old reads as current.
  foreach t in array array[
    'segment_parser', 'segment_axis', 'segment_member', 'segment_member_class', 'segment_concept',
    'segment_alias', 'xbrl_concept', 'disclosure_source', 'disclosure_coverage', 'filing_form',
    'segment_total_concept', 'segment_note_rule', 'filer_ticker', 'accounts_line',
    'accounts_reader'] loop
    if has_table_privilege('ingest_rw', 'market.' || t, 'insert')
       or has_table_privilege('ingest_rw', 'market.' || t, 'update')
       or has_table_privilege('ingest_rw', 'market.' || t, 'delete') then
      raise exception 'ingest_rw can write the control table market.%', t;
    end if;
  end loop;
  -- The worker still reads them.
  if not has_table_privilege('ingest_rw', 'market.segment_parser', 'select') then
    raise exception 'ingest_rw must still read market.segment_parser';
  end if;
end $$;

-- A TABLE CREATED LATER is not writable by the worker: the default privilege grants it nothing.
-- Created as `postgres`, the owner of every `market` table, whose default privileges these are.
set local role postgres;
create table market.t_worker_new (id int);
reset role;
do $$
begin
  if has_table_privilege('ingest_rw', 'market.t_worker_new', 'insert')
     or has_table_privilege('ingest_rw', 'market.t_worker_new', 'update')
     or has_table_privilege('ingest_rw', 'market.t_worker_new', 'delete') then
    raise exception 'a new market table is writable by ingest_rw: the default privilege still grants it';
  end if;
  if not has_table_privilege('ingest_rw', 'market.t_worker_new', 'select') then
    raise exception 'a new market table must stay readable by ingest_rw';
  end if;
end $$;

rollback;
