-- THE SEGMENT CLASSIFICATION READS ONLY THE AXES IT CAN CHOOSE (migration 20261218230000).
--
-- WHY. `derive_segment_classification` walked every partition-1 annual segment row (1.2 M on
-- 2026-12-18) to choose among 213 axes, and took 61-73 s of `ingest_rw`'s 120 s timeout, failing
-- once on 2026-12-17. Only an axis holding a member mapped to a node can be chosen, so only those
-- axes need reading.
--
-- WHAT IS COUNTED. On a fixture every plan finishes in milliseconds, so time says nothing. The
-- rows the function READS from `security_segment` do: `pg_stat_xact_user_tables` counts them for
-- this transaction. One company holds a mapped member; 60 hold 1,440 rows with nothing mapped. The
-- function before the fix read every one of them, twice; after it, only the mapped company's.
-- Sequential scans are off, as in the ratio-series guard: on a table this small a sequential scan
-- can be the cheapest plan, and it reads every row whatever the query asks.

\set ON_ERROR_STOP on

begin;

insert into market.security_type (code, name) values ('equity','Equity') on conflict do nothing;
insert into market.countries (iso2, name, flag, drillable) values ('ZY','Axisland','ZY',false)
  on conflict (iso2) do nothing;
-- Populated by the ingest at runtime, never by a migration, so a fresh database has no USD.
insert into market.currency (code) values ('USD') on conflict do nothing;

insert into market.security (security_id, name, security_type_code, country_iso2) values
  ('00000000-0000-0000-0000-000000145000','T145 Mapped','equity','ZY') on conflict do nothing;
insert into market.security (security_id, name, security_type_code, country_iso2)
select ('00000000-0000-0000-0000-' || lpad((145000 + i)::text, 12, '0'))::uuid,
       'T145 Unmapped ' || i, 'equity', 'ZY'
  from generate_series(1, 60) i
on conflict do nothing;

insert into market.taxonomy_node (node_id, taxonomy_id, code, name, level) values
  ('00000000-0000-0000-0000-0000001450a1','muffin','t145-tech','Information technology',1)
on conflict (taxonomy_id, code) do nothing;
insert into market.segment_concept (code, name, node_id) values
  ('t145-cloud','Cloud infrastructure','00000000-0000-0000-0000-0000001450a1')
on conflict (code) do nothing;
insert into market.segment_alias (member_code, concept_code, security_id) values
  ('y145:CloudMember','t145-cloud',null)
on conflict do nothing;

-- The mapped company: cloud 30 of 100 in its newest year, and an older year that must not count.
insert into market.security_segment
  (security_id, axis, member_code, metric_code, period_type, period_ending, value,
   currency_code, partition_id, source_code) values
  ('00000000-0000-0000-0000-000000145000','srt:ProductOrServiceAxis','y145:CloudMember','revenue','annual',date '2025-12-31',30,'USD',1,'sec-segments'),
  ('00000000-0000-0000-0000-000000145000','srt:ProductOrServiceAxis','y145:OtherMember','revenue','annual',date '2025-12-31',70,'USD',1,'sec-segments'),
  ('00000000-0000-0000-0000-000000145000','srt:ProductOrServiceAxis','y145:CloudMember','revenue','annual',date '2024-12-31',10,'USD',1,'sec-segments'),
  ('00000000-0000-0000-0000-000000145000','srt:ProductOrServiceAxis','y145:OtherMember','revenue','annual',date '2024-12-31',90,'USD',1,'sec-segments')
on conflict do nothing;

-- 60 companies, 8 members, 3 years: 1,440 rows on the same axis, none of them mapped.
insert into market.security_segment
  (security_id, axis, member_code, metric_code, period_type, period_ending, value,
   currency_code, partition_id, source_code)
select ('00000000-0000-0000-0000-' || lpad((145000 + i)::text, 12, '0'))::uuid,
       'srt:ProductOrServiceAxis', 'y145:Line' || m || 'Member', 'revenue', 'annual',
       make_date(y, 12, 31), 10, 'USD', 1, 'sec-segments'
  from generate_series(1, 60) i, generate_series(1, 8) m, generate_series(2023, 2025) y
on conflict do nothing;

-- The spine is a materialized view: rows inserted above are invisible to the function until it
-- is rebuilt (the non-concurrent form, which a transaction allows).
refresh materialized view market.security_segment_spine;

-- THE PLAN MUST COME FROM THIS FIXTURE, NOT FROM WHAT AUTOVACUUM LAST SAW. Without statistics of its
-- own the planner chose by whatever earlier tests had left behind: on a fresh database the right
-- function read 1,464 rows on its first run and passed on its second (2026-12-24), and CI failed on
-- 5,780 for a change that touched neither the function nor this test.
analyze market.security_segment;
analyze market.security_segment_spine;
analyze market.segment_alias;
analyze market.segment_concept;

set local enable_seqscan = off;

do $$
declare
  before bigint;
  read_rows bigint;
  w numeric;
begin
  select coalesce(seq_tup_read, 0) + coalesce(idx_tup_fetch, 0) into before
    from pg_stat_xact_user_tables where relid = 'market.security_segment'::regclass;

  perform market.derive_segment_classification();

  select coalesce(seq_tup_read, 0) + coalesce(idx_tup_fetch, 0) - before into read_rows
    from pg_stat_xact_user_tables where relid = 'market.security_segment'::regclass;

  -- THE FLOOR: the mapped company is classified from its newest year, so the function did its
  -- work and the counter counted it. A function that read nothing would also read "few" rows.
  select weight into w from market.security_taxonomy
   where security_id = '00000000-0000-0000-0000-000000145000'
     and node_id = '00000000-0000-0000-0000-0000001450a1' and source_code = 'segment-revenue';
  if w is distinct from 0.3000 then
    raise exception 'the mapped company must be 0.30 cloud by its newest revenue split, got %', w;
  end if;
  if read_rows < 4 then
    raise exception 'the function read % segment rows: it must read the mapped company''s 4, so the counter is not counting', read_rows;
  end if;

  -- THE RULE: the 1,440 unmapped rows are not read. The mapped company's 4 rows are read a few
  -- times over (latest, candidate, the split's total, the nodes); 100 leaves room for that and
  -- none for the unmapped companies.
  if read_rows > 100 then
    raise exception
      'derive_segment_classification read % security_segment rows for one mapped company among 60 unmapped (1,440 rows). It must read only the axes holding a mapped member: reading the rest took 72 of 73 s on production (2026-12-18).',
      read_rows;
  end if;
end $$;

rollback;
