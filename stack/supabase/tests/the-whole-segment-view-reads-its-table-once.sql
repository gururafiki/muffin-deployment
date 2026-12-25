-- THE WHOLE SEGMENT VIEW READS ITS TABLE ONCE, NOT ONCE PER ROW.
--
-- WHY. `refresh_segment_spine` reads `security_segment_current` whole, every hour. Until migration
-- 20261225020000 the view ranked `security_segment` twice and then looked up each member's balance-
-- sheet figures with three LATERALs, 217,000 index probes for 72,355 rows: 115 s of the read's
-- 150 s (measured 2026-12-25), growing with the table towards the job's 600 s bound.
--
-- A TIMING PROVES NOTHING HERE, because on a fixture every plan takes milliseconds. The rows the read
-- takes from `security_segment` do not depend on the plan's speed, so they are counted: each row the
-- table holds may be read once.
--
-- THE SAME READ IS CHECKED FOR ITS ANSWER, on the cases the one-pass form could get wrong:
--   * an instant dated AFTER the split's period is not taken (a later balance sheet beside an earlier
--     income statement), and the newest one at or before it is, even where an older one exists;
--   * a member that states ONLY a balance-sheet figure is not a line of the split;
--   * the split's period is the newest ANNUAL one, never an instant's newer date;
--   * a figure of last year's split does not reach this year's row.

\set ON_ERROR_STOP on

begin;

insert into market.security_type (code, name) values ('equity','Equity') on conflict do nothing;
insert into market.currency (code) values ('USD') on conflict do nothing;
insert into market.data_source (code, name) values ('sec','SEC EDGAR') on conflict do nothing;

insert into market.security (security_id, name, security_type_code)
select ('00000000-0000-0000-0000-' || lpad(to_hex(1225000 + g), 12, '0'))::uuid, 'T1225 Co ' || g, 'equity'
  from generate_series(1, 60) g
on conflict (security_id) do nothing;

insert into market.security_filing (security_id, accession_number, report_type, filing_date, source_code)
select ('00000000-0000-0000-0000-' || lpad(to_hex(1225000 + g), 12, '0'))::uuid, 'T1225-' || g, '10-K',
       date '2026-02-01', 'sec'
  from generate_series(1, 60) g
on conflict do nothing;

-- Each company: four lines over two years, with revenue, profit and three balance-sheet figures.
insert into market.security_segment
  (security_id, accession_number, axis, member_code, metric_code, period_type, period_ending, value,
   currency_code, partition_id, source_code)
select ('00000000-0000-0000-0000-' || lpad(to_hex(1225000 + g), 12, '0'))::uuid, 'T1225-' || g,
       'srt:ProductOrServiceAxis', 'x:Line' || m || 'Member', k.metric, k.period, y.d,
       m * 100 + extract(year from y.d) - 2024 + k.plus, 'USD', 1, 'sec'
  from generate_series(1, 60) g, generate_series(1, 4) m,
       (values (date '2024-12-31'), (date '2025-12-31')) y (d),
       (values ('revenue','annual',0), ('operating_income','annual',10), ('total_assets','instant',1000),
               ('long_lived_assets','instant',2000), ('goodwill','instant',3000)) k (metric, period, plus)
on conflict do nothing;

-- The cases, on company 1 alone.
insert into market.security_segment
  (security_id, accession_number, axis, member_code, metric_code, period_type, period_ending, value,
   currency_code, partition_id, source_code) values
  ('00000000-0000-0000-0000-00000012b129','T1225-1','srt:ProductOrServiceAxis','x:Line1Member','total_assets','instant',date '2026-03-31',999999,'USD',1,'sec'),
  ('00000000-0000-0000-0000-00000012b129','T1225-1','srt:ProductOrServiceAxis','x:BalanceOnlyMember','total_assets','instant',date '2025-12-31',555,'USD',1,'sec'),
  ('00000000-0000-0000-0000-00000012b129','T1225-1','srt:ProductOrServiceAxis','x:Line2Member','depreciation','annual',date '2024-12-31',77,'USD',1,'sec')
on conflict do nothing;

analyze market.security, market.security_filing, market.security_segment;
set local max_parallel_workers_per_gather = 0;

do $$
declare p jsonb; held numeric; touched numeric; n integer; r record;
begin
  if (select security_id from market.security where name = 'T1225 Co 1')
     <> '00000000-0000-0000-0000-00000012b129' then
    raise exception 'the fixture''s cases are not on company 1';
  end if;

  -- 1. THE ANSWER.
  select count(*) into n from market.security_segment_current c
    join market.security s using (security_id) where s.name like 'T1225 Co %';
  if n <> 240 then
    raise exception 'expected 240 lines (60 companies of 4), got % — 241 is the member that states only a balance-sheet figure', n;
  end if;
  select * into r from market.security_segment_current
   where security_id = '00000000-0000-0000-0000-00000012b129' and member_code = 'x:Line1Member';
  if r.period_ending is distinct from date '2025-12-31' then
    raise exception 'the split''s period is %, not the newest annual one (2026-03-31 is an instant''s)', r.period_ending;
  end if;
  if r.revenue is distinct from 101 or r.operating_income is distinct from 111 then
    raise exception 'line 1 states revenue % and profit %, not 2025''s 101 and 111', r.revenue, r.operating_income;
  end if;
  if r.total_assets is distinct from 1101 then
    raise exception 'line 1 states assets %, not the 1101 of its own year end (999999 is a later balance sheet, 1100 last year''s)', r.total_assets;
  end if;
  if r.long_lived_assets is distinct from 2101 or r.goodwill is distinct from 3101 then
    raise exception 'line 1 states long-lived assets % and goodwill %, not 2101 and 3101', r.long_lived_assets, r.goodwill;
  end if;
  select * into r from market.security_segment_current
   where security_id = '00000000-0000-0000-0000-00000012b129' and member_code = 'x:Line2Member';
  if r.depreciation is not null then
    raise exception 'line 2 states depreciation %, which only last year''s split did', r.depreciation;
  end if;

  -- 2. THE WORK: rows taken from security_segment, filtered ones included.
  select count(*) into held from market.security_segment;
  execute 'explain (analyze, format json) select * from market.security_segment_current' into p;
  select coalesce(sum(((node->>'Actual Rows')::numeric + coalesce((node->>'Rows Removed by Filter')::numeric, 0))
                      * (node->>'Actual Loops')::numeric), 0)
    into touched
    from jsonb_path_query(p, 'strict $.**') node
   where jsonb_typeof(node) = 'object' and node->>'Relation Name' = 'security_segment';
  -- A FLOOR FIRST: a walk that finds no scan of the table must not pass as "read once".
  if touched < 2400 then
    raise exception 'the read took % rows of security_segment, fewer than this fixture''s own 2,400 — the plan walk no longer finds its scans', touched;
  end if;
  if touched > held * 1.1 then
    raise exception 'the whole read took % rows of a table holding % — it ranks the table more than once, or looks members up one by one', touched, held;
  end if;
  raise notice 'ok  the whole segment view took % rows of a table holding %', touched, held;
end $$;

rollback;

\echo 'ok: the whole segment view reads its table once'
