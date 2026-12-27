-- THE BUSINESS-LINES TABLE FOLLOWS THE COMPANIES THAT CHANGED (migration 20261227120000).
--
-- `security_segment_spine` is written for the companies `segment_spine_due` names, so it is right
-- only while everything that changes a company's lines names it. Each way it can change is done here
-- in turn, and the table must equal `security_segment_current` after one update. A change nothing
-- names must be found by the rebuild and counted.

\set ON_ERROR_STOP on

begin;

insert into market.security_type (code, name) values ('equity','Equity') on conflict do nothing;
insert into market.countries (iso2, name, flag, drillable) values ('ZQ','Spineland','ZQ',false)
  on conflict (iso2) do nothing;
insert into market.currency (code) values ('USD') on conflict do nothing;
insert into market.data_source (code, name, priority) values ('sec-segments','SEC segments',100)
  on conflict (code) do nothing;
insert into market.security (security_id, name, security_type_code, country_iso2)
select ('00000000-0000-0000-0000-0000122712' || lpad(n::text, 2, '0'))::uuid, 'B1227 Company ' || n, 'equity', 'ZQ'
  from generate_series(1, 5) n;
insert into market.segment_concept (code, name) values ('t1227-cloud','Cloud') on conflict do nothing;

-- Company 5 states one year in two filings under different member names; the newer filing's stands.
insert into market.security_filing (security_id, accession_number, report_type, filing_date, source_code) values
  ('00000000-0000-0000-0000-000012271205','T1227-A','10-K',date '2026-02-01','sec-segments'),
  ('00000000-0000-0000-0000-000012271205','T1227-B','10-K',date '2026-03-01','sec-segments');

create temp view mine as
  select * from market.security_segment_spine where security_id::text like '00000000-0000-0000-0000-0000122712%';
create temp view due as
  select right(security_id::text, 1) as n from market.segment_spine_due
   where security_id::text like '00000000-0000-0000-0000-0000122712%';

-- What the view serves and the table holds, compared whole.
create function pg_temp.differs() returns bigint language sql as $$
  with cur as (
    select c.security_id, c.axis, c.kind, c.member_code, c.concept_code, c.concept_name, c.revenue,
           c.operating_income, c.capital_expenditure, c.depreciation, c.cost_of_revenue,
           c.total_assets, c.operating_margin_pct, c.gross_margin_pct, c.capex_to_depreciation,
           c.return_on_segment_assets_pct, c.revenue_share_pct, c.currency_code, c.period_ending,
           c.accession_number, c.reconciled_to, c.country_iso2, c.member_label,
           c.long_lived_assets, c.goodwill
      from market.security_segment_current c
     where c.security_id::text like '00000000-0000-0000-0000-0000122712%')
  select count(*) from ((table cur except all table mine) union all (table mine except all table cur)) d
$$;

create function pg_temp.expect(step text, named text, changed integer) returns void language plpgsql as $$
declare
  got text;
  u record;
begin
  select string_agg(n, '' order by n) into got from due;
  if got is distinct from named then
    raise exception '%: companies % must be named, got %', step, named, got;
  end if;
  if changed > 0 and pg_temp.differs() = 0 then
    raise exception '%: the fixture changed nothing, so it proves nothing', step;
  end if;
  select * into u from market.update_segment_spine(100);
  if u.rows_changed <> changed then
    raise exception '%: % rows must change, got %', step, changed, u.rows_changed;
  end if;
  if exists (select 1 from due) or pg_temp.differs() <> 0 then
    raise exception '%: the table must equal the view and nobody be left waiting: % differ', step, pg_temp.differs();
  end if;
end $$;

-- Anything the seeds of other migrations left waiting is not this test's.
delete from market.segment_spine_due;

insert into market.security_segment
  (security_id, axis, member_code, metric_code, period_type, period_ending, value,
   currency_code, partition_id, source_code, accession_number)
select ('00000000-0000-0000-0000-0000122712' || lpad(n::text, 2, '0'))::uuid,
       'srt:ProductOrServiceAxis', m, 'revenue', 'annual', date '2025-12-31', v, 'USD', 1, 'sec-segments', acc
  from (values (1,'t:CloudMember',60,null), (1,'t:AdsMember',40,null),
               (2,'t:CloudMember',10,null), (2,'t:ShopsMember',90,null),
               (3,'t:ShopsMember',100,null),
               (5,'t:OldNameMember',100,'T1227-A'), (5,'t:NewNameMember',100,'T1227-B')) x (n, m, v, acc);

do $$
declare
  r record;
  before timestamptz := clock_timestamp();
begin
  -- 1. New figures. Company 5's older filing serves nothing, so six rows and not seven.
  perform pg_temp.expect('new figures', '1235', 6);

  -- 2. A restated figure moves its own row and the other line's share; the other companies stay.
  update market.security_segment set value = 80
   where security_id::text like '%122712_1' and member_code = 't:CloudMember';
  perform pg_temp.expect('a restated figure', '1', 2);

  -- 3. The same figure written again names the company and changes nothing.
  update market.security_segment set value = value where security_id::text like '%122712_2';
  perform pg_temp.expect('the same figures again', '2', 0);

  -- 4. A withdrawn line goes, and what is left becomes the whole.
  delete from market.security_segment
   where security_id::text like '%122712_2' and member_code = 't:CloudMember';
  perform pg_temp.expect('a withdrawn line', '2', 2);
  if (select count(*) from mine where security_id::text like '%2_2') <> 1 then
    raise exception 'a withdrawn line must leave the table';
  end if;

  -- 4b. A figure moved to another company changes both.
  update market.security_segment set security_id = '00000000-0000-0000-0000-000012271204'
   where security_id::text like '%122712_1' and member_code = 't:AdsMember';
  perform pg_temp.expect('a moved figure', '14', 3);
  update market.security_segment set security_id = '00000000-0000-0000-0000-000012271201'
   where security_id::text like '%122712_4';
  perform pg_temp.expect('a figure moved back', '14', 3);

  -- 5. A member mapped to a concept names every company that states it.
  insert into market.segment_alias (member_code, concept_code) values ('t:ShopsMember', 't1227-cloud');
  perform pg_temp.expect('a mapped member', '23', 2);
  if (select count(*) from mine where concept_code = 't1227-cloud') <> 2 then
    raise exception 'both companies'' lines must carry the concept';
  end if;
  delete from market.segment_alias where member_code = 't:ShopsMember';
  perform pg_temp.expect('an unmapped member', '23', 2);

  -- 6. So does a member given a name.
  insert into market.segment_member (member_code, kind, label) values ('t:AdsMember', 'business', 'Ads');
  perform pg_temp.expect('a named member', '1', 1);

  -- 7. A CHANGE NOTHING NAMES: a filing's date decides which of company 5's two filings is served.
  -- The update cannot know. The rebuild finds it and says whose it is, and does not count
  -- company 3, which changed too and is waiting its turn.
  update market.security_filing set filing_date = date '2026-04-01' where accession_number = 'T1227-A';
  update market.security_segment set value = 101 where security_id::text like '%122712_3';
  select * into r from market.rebuild_segment_spine();
  if array(select right(m::text, 1) from unnest(r.missed) m
            where m::text like '00000000-0000-0000-0000-0000122712%') <> array['5'] then
    raise exception 'the rebuild must name company 5 alone, got %', r.missed;
  end if;
  if pg_temp.differs() <> 0 then
    raise exception 'after a rebuild the table must equal the view';
  end if;
  perform pg_temp.expect('a company the rebuild left waiting', '3', 0);
  select * into r from market.rebuild_segment_spine();
  if cardinality(r.missed) <> 0 or r.rows_changed <> 0 then
    raise exception 'a second rebuild must find nothing, got % rows for %', r.rows_changed, r.missed;
  end if;

  -- 8. A page of one advances: three companies take three calls, and `remaining` counts down.
  update market.security_segment set value = value + 1
   where security_id::text like any (array['%122712_1', '%122712_2', '%122712_3']);
  for i in 1..3 loop
    select * into r from market.update_segment_spine(1);
    if r.companies <> 1 or r.remaining <> 3 - i then
      raise exception 'page % must take one company and leave %, got % and %', i, 3 - i, r.companies, r.remaining;
    end if;
  end loop;
  if pg_temp.differs() <> 0 then raise exception 'three pages of one must reach three companies'; end if;

  -- 9. A deleted security takes its lines with it, and its name in the queue harms nothing.
  delete from market.security where security_id::text like '%122712_1';
  if exists (select 1 from mine where security_id::text like '%2_1') then
    raise exception 'a deleted security must leave no line';
  end if;
  perform pg_temp.expect('a deleted security', '1', 0);

  -- 10. Every update leaves one sample: the staleness alert has no other evidence that it ran.
  if (select count(distinct sampled_at) from market.universe_sample
       where metric = 'segment_spine.duration_ms' and sampled_at >= before) < 14 then
    raise exception 'each update must record itself';
  end if;
  if exists (select sampled_at from market.universe_sample
              where metric like 'segment_spine.%' and sampled_at >= before
              group by 1 having count(*) <> 3) then
    raise exception 'an update''s three figures must share one time';
  end if;
end $$;

-- THE WORKER UPDATES THE TABLE THROUGH THE FUNCTIONS AND IN NO OTHER WAY.
do $$
declare
  f text;
begin
  foreach f in array array['update_segment_spine(integer)', 'rebuild_segment_spine()', 'refresh_facets()'] loop
    if not has_function_privilege('ingest_rw', 'market.' || f, 'execute') then
      raise exception 'ingest_rw must run market.%', f;
    end if;
    if has_function_privilege('anon', 'market.' || f, 'execute') then
      raise exception 'anon must not run market.%', f;
    end if;
  end loop;
end $$;
set local role ingest_rw;
select companies from market.update_segment_spine(5);
select rows_changed from market.rebuild_segment_spine();
reset role;

do $$ begin raise notice 'ok  the business-lines table follows the companies that changed'; end $$;

rollback;
