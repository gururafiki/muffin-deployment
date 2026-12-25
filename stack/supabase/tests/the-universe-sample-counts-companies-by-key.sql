-- THE HOURLY UNIVERSE SAMPLE COUNTS COMPANIES BY KEY, NOT BY READING EVERY SEGMENT ROW.
--
-- WHY. The sample is one statement under one bound. `count(distinct security_id)` over
-- `security_segment` took 486 ms when it was written and 93 s two months later (2026-12-25), because
-- the table grew. A cancelled sample records nothing, and an alert on the scheduler reads it.
--
-- A TIMING PROVES NOTHING ON A FIXTURE, so the rows the function reads are counted
-- (`pg_stat_xact_user_tables`), and each count is held against what a whole read would take.
-- Sequential scans are off: on tables this small one is often the cheapest plan, and it reads every
-- row whatever the query asks.

\set ON_ERROR_STOP on

begin;

insert into market.security_type (code, name) values ('equity','Equity') on conflict do nothing;
insert into market.currency (code) values ('USD') on conflict do nothing;
insert into market.data_source (code, name) values ('sec','SEC EDGAR') on conflict do nothing;

insert into market.security (security_id, name, security_type_code)
select ('00000000-0000-0000-0000-' || lpad((1225100 + g)::text, 12, '0'))::uuid, 'T1225b Co ' || g, 'equity'
  from generate_series(1, 50) g
on conflict (security_id) do nothing;

-- 49 companies with a split of 40 rows each, and one whose only figure is a customer's: not a split.
insert into market.security_segment
  (security_id, accession_number, axis, member_code, metric_code, period_type, period_ending, value,
   currency_code, partition_id, source_code)
select ('00000000-0000-0000-0000-' || lpad((1225100 + g)::text, 12, '0'))::uuid, 'T1225b-' || g,
       'srt:ProductOrServiceAxis', 'x:L' || m || 'Member', 'revenue', 'annual',
       make_date(2016 + y, 12, 31), m, 'USD', 1, 'sec'
  from generate_series(1, 49) g, generate_series(1, 4) m, generate_series(0, 9) y
on conflict do nothing;
insert into market.security_segment
  (security_id, accession_number, axis, member_code, metric_code, period_type, period_ending, value,
   currency_code, partition_id, source_code, qualifiers) values
  ('00000000-0000-0000-0000-000001225150','T1225b-50','srt:ProductOrServiceAxis','x:L1Member','revenue',
   'annual',date '2025-12-31',9,'USD',0,'sec','srt:MajorCustomersAxis=x:BigMember')
on conflict do nothing;

analyze market.security, market.security_segment;
set local enable_seqscan = off;
set local max_parallel_workers_per_gather = 0;

create function pg_temp.segment_rows_read() returns bigint language sql as $f$
  select coalesce(seq_tup_read, 0) + coalesce(idx_tup_fetch, 0)
    from pg_stat_xact_user_tables where relid = 'market.security_segment'::regclass
$f$;

do $$
declare
  seg0 bigint; seg bigint; held_seg bigint; companies numeric; n bigint;
begin
  select count(*) into held_seg from market.security_segment;
  seg0 := pg_temp.segment_rows_read();

  perform market.sample_universe();

  seg := pg_temp.segment_rows_read() - seg0;

  -- 1. THE ANSWERS. 49 companies hold a split, plus whatever another fixture committed.
  select value into companies from market.universe_sample
   where metric = 'segments.companies' and sampled_at = now();
  select count(distinct security_id) into n from market.security_segment where qualifiers = '';
  if companies is distinct from n::numeric or n < 49 then
    raise exception 'segments.companies sampled %, and % companies hold an unqualified figure', companies, n;
  end if;

  -- 2. THE WORK. The segment table's own freshness still reads it once; the company count may add one
  --    row per company, never the table again.
  if seg < held_seg then
    raise exception 'the sample read % segment rows of %, fewer than its freshness alone needs — the counter is not counting', seg, held_seg;
  end if;
  if seg > held_seg * 1.5 then
    raise exception 'the sample read % rows of a segment table holding %: the company count reads the whole table again', seg, held_seg;
  end if;
  raise notice 'ok  the sample read % segment rows of a table holding %', seg, held_seg;
end $$;

rollback;

\echo 'ok: the universe sample counts companies by key'
