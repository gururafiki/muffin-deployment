-- A SEGMENT'S SECOND REVENUE LINE IS KEPT BESIDE THE SPLIT (migration 20261213113000).
--
-- The reader stores the line with intersegment sales added under `revenue_including_intersegment`,
-- at partition 0. The metric must exist (the foreign key refuses the write otherwise), the figures
-- must reach "More from the filing", and the served split must not change: revenue 60/40, shares of
-- revenue, never of the larger line.

\set ON_ERROR_STOP on

begin;

-- THE TEST RUNS THE MIGRATION ITSELF from the state before it, with \i.
delete from market.metric where code = 'revenue_including_intersegment';

\i stack/supabase/migrations/20261213113000_a_segment_s_revenue_including_intersegment_sales_is_a_metric.sql

insert into market.security_type (code, name) values ('equity','Equity') on conflict do nothing;
insert into market.countries (iso2, name, flag, drillable) values ('ZS','Segmentland','ZS',false)
  on conflict (iso2) do nothing;
insert into market.currency (code) values ('JPY') on conflict do nothing;
insert into market.security (security_id, name, security_type_code, country_iso2) values
  ('00000000-0000-0000-0000-000020121301','T1213 Two Line Co','equity','ZS')
on conflict do nothing;

insert into market.security_segment
  (security_id, axis, member_code, metric_code, period_type, period_ending, value,
   currency_code, partition_id, source_code, accession_number, reconciled_to) values
  ('00000000-0000-0000-0000-000020121301','edinet:報告セグメント','edinet:T1213自動車','revenue','annual',date '2026-03-31',60,'JPY',1,'edinet','T-2026',100),
  ('00000000-0000-0000-0000-000020121301','edinet:報告セグメント','edinet:T1213金融','revenue','annual',date '2026-03-31',40,'JPY',1,'edinet','T-2026',100),
  ('00000000-0000-0000-0000-000020121301','edinet:報告セグメント','edinet:T1213自動車','revenue_including_intersegment','annual',date '2026-03-31',62,'JPY',0,'edinet','T-2026',null),
  ('00000000-0000-0000-0000-000020121301','edinet:報告セグメント','edinet:T1213金融','revenue_including_intersegment','annual',date '2026-03-31',45,'JPY',0,'edinet','T-2026',null),
  ('00000000-0000-0000-0000-000020121301','edinet:報告セグメント','edinet:T1213消去又は全社','revenue_including_intersegment','annual',date '2026-03-31',-7,'JPY',0,'edinet','T-2026',null)
on conflict do nothing;

refresh materialized view market.security_segment_spine;

do $$
declare
  got text;
begin
  select string_agg(member_code || '=' || revenue || '/' || revenue_share_pct, ',' order by member_code)
    into got from market.security_segment_current
   where security_id = '00000000-0000-0000-0000-000020121301';
  if got is distinct from 'edinet:T1213自動車=60/60.00,edinet:T1213金融=40/40.00' then
    raise exception 'the served split must stay revenue 60/40 with shares of revenue, got %', got;
  end if;

  select string_agg(member_code || '=' || value, ',' order by member_code)
    into got from market.security_segment_other
   where security_id = '00000000-0000-0000-0000-000020121301'
     and metric_code = 'revenue_including_intersegment';
  if got is distinct from 'edinet:T1213消去又は全社=-7,edinet:T1213自動車=62,edinet:T1213金融=45' then
    raise exception 'the second revenue line must be shown in More from the filing, got %', got;
  end if;
end $$;

rollback;
