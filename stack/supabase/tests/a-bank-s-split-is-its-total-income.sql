-- A BANK'S SEGMENT SPLIT IS ITS TOTAL INCOME (migration 20261129200000).
--
-- THE FIXTURE MAKES THE CANDIDATE RULES DISAGREE:
--   B  a bank whose split is total income only (70 + 30): served as total income with shares of it,
--      no revenue, and classified from it as `segment-revenue` (0.70 / 0.30);
--   R  a company with revenue (60 + 40) AND total income (20 + 80) on the same members: served both,
--      and classified from REVENUE alone (0.60 / 0.40). Emitting both would carry one conflict key
--      twice and fail the whole statement (SQLSTATE 21000).

\set ON_ERROR_STOP on

begin;

-- THE TEST RUNS THE MIGRATION ITSELF from the state before it, with \i.
delete from market.segment_note_rule where regulator = 'edinet' and role = 'total_income';
-- A later migration's total-income row (SEC's bank GrossProfit) references the metric too.
delete from market.segment_total_concept where metric_code = 'total_income';
delete from market.metric where code = 'total_income';
update market.segment_parser set version = 5 where regulator = 'edinet';

\i stack/supabase/migrations/20261129200000_a_bank_s_split_is_its_total_income.sql

insert into market.security_type (code, name) values ('equity','Equity') on conflict do nothing;
insert into market.countries (iso2, name, flag, drillable) values ('ZB','Bankland','ZB',false)
  on conflict (iso2) do nothing;
insert into market.currency (code) values ('JPY') on conflict do nothing;

insert into market.security (security_id, name, security_type_code, country_iso2) values
  ('00000000-0000-0000-0000-000020112911','T2911 Gross Profit Bank','equity','ZB'),
  ('00000000-0000-0000-0000-000020112912','T2911 Revenue And Income Co','equity','ZB')
on conflict do nothing;

insert into market.taxonomy_node (node_id, taxonomy_id, code, name, level) values
  ('00000000-0000-0000-0000-0000201129a1','muffin','t2911-retail-banking','Retail banking',1),
  ('00000000-0000-0000-0000-0000201129a2','muffin','t2911-corporate-banking','Corporate banking',1)
on conflict (taxonomy_id, code) do nothing;
insert into market.segment_concept (code, name, node_id) values
  ('t2911-retail','Retail banking','00000000-0000-0000-0000-0000201129a1'),
  ('t2911-corporate','Corporate banking','00000000-0000-0000-0000-0000201129a2')
on conflict (code) do nothing;
insert into market.segment_alias (member_code, concept_code, security_id) values
  ('edinet:T2911個人部門','t2911-retail',null),
  ('edinet:T2911法人部門','t2911-corporate',null)
on conflict do nothing;

insert into market.security_segment
  (security_id, axis, member_code, metric_code, period_type, period_ending, value,
   currency_code, partition_id, source_code, accession_number, reconciled_to) values
  ('00000000-0000-0000-0000-000020112911','edinet:報告セグメント','edinet:T2911個人部門','total_income','annual',date '2026-03-31',70,'JPY',1,'edinet','B-2026',100),
  ('00000000-0000-0000-0000-000020112911','edinet:報告セグメント','edinet:T2911法人部門','total_income','annual',date '2026-03-31',30,'JPY',1,'edinet','B-2026',100),
  ('00000000-0000-0000-0000-000020112912','edinet:報告セグメント','edinet:T2911個人部門','revenue','annual',date '2026-03-31',60,'JPY',1,'edinet','R-2026',100),
  ('00000000-0000-0000-0000-000020112912','edinet:報告セグメント','edinet:T2911法人部門','revenue','annual',date '2026-03-31',40,'JPY',1,'edinet','R-2026',100),
  ('00000000-0000-0000-0000-000020112912','edinet:報告セグメント','edinet:T2911個人部門','total_income','annual',date '2026-03-31',20,'JPY',1,'edinet','R-2026',100),
  ('00000000-0000-0000-0000-000020112912','edinet:報告セグメント','edinet:T2911法人部門','total_income','annual',date '2026-03-31',80,'JPY',1,'edinet','R-2026',100)
on conflict do nothing;

-- The spine is a materialized view: rebuilt after the fixture, non-concurrently inside the test.
refresh materialized view market.security_segment_spine;

do $$
declare
  got text;
  w   numeric;
begin
  -- 1. The bank is served its total income, with shares of it, and no revenue.
  select string_agg(member_code || '=' || total_income || '/' || total_income_share_pct
                    || '/' || coalesce(revenue::text, 'null'), ',' order by member_code)
    into got from market.security_segment_current
   where security_id = '00000000-0000-0000-0000-000020112911';
  if got is distinct from 'edinet:T2911個人部門=70/70.00/null,edinet:T2911法人部門=30/30.00/null' then
    raise exception 'the bank must be served total income 70/30 with shares of it and no revenue, got %', got;
  end if;

  -- 2. The company with both keeps its revenue and its revenue shares.
  select string_agg(member_code || '=' || revenue || '/' || revenue_share_pct || '/' || total_income,
                    ',' order by member_code)
    into got from market.security_segment_current
   where security_id = '00000000-0000-0000-0000-000020112912';
  if got is distinct from 'edinet:T2911個人部門=60/60.00/20,edinet:T2911法人部門=40/40.00/80' then
    raise exception 'revenue must stay served beside total income, got %', got;
  end if;

  -- 3. Classification reads the bank's total income like revenue, and the other company's revenue.
  perform market.derive_segment_classification();
  select string_agg(n.code || '=' || st.weight, ',' order by n.code) into got
    from market.security_taxonomy st join market.taxonomy_node n on n.node_id = st.node_id
   where st.security_id = '00000000-0000-0000-0000-000020112911' and st.source_code = 'segment-revenue';
  if got is distinct from 't2911-corporate-banking=0.3000,t2911-retail-banking=0.7000' then
    raise exception 'the bank must be classified from its total income as segment-revenue, got %', got;
  end if;
  select string_agg(n.code || '=' || st.weight, ',' order by n.code) into got
    from market.security_taxonomy st join market.taxonomy_node n on n.node_id = st.node_id
   where st.security_id = '00000000-0000-0000-0000-000020112912' and st.source_code = 'segment-revenue';
  if got is distinct from 't2911-corporate-banking=0.4000,t2911-retail-banking=0.6000' then
    raise exception 'a company with revenue must be classified from revenue, not total income, got %', got;
  end if;

  -- 4. The label names the three bank lines and nothing else: any other gross profit stays skipped.
  if (select count(*) from market.segment_note_rule
       where regulator = 'edinet' and rule = 'label' and role = 'total_income'
         and '業務粗利益' ~ pattern and '連結粗利益' ~ pattern and '実質業務粗利益' ~ pattern) <> 1 then
    raise exception 'no single EDINET label rule names the three bank lines as total income';
  end if;
  if exists (select 1 from market.segment_note_rule
              where regulator = 'edinet' and rule = 'label' and role = 'total_income'
                and ('売上総利益' ~ pattern or '粗利益' ~ pattern)) then
    raise exception 'an industrial''s gross profit is read as total income';
  end if;
  if not exists (select 1 from market.metric where code = 'total_income') then
    raise exception 'no total_income metric';
  end if;
  if (select version from market.segment_parser where regulator = 'edinet') < 6 then
    raise exception 'the EDINET parser version was not raised, so version-5 reads stand';
  end if;
end $$;

rollback;
