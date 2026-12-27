-- WHAT SHARE OF COMPANIES HOLDS EACH YEARLY LINE IS SAMPLED, ONCE A DAY.
--
-- Every check compared the figures we hold, and none looked at the ones we don't. Asked for the first time on
-- 2026-12-27, the question found two gaps in one evening: of the companies outside the SEC, all held a net
-- income and 93% a gross profit, but 88% a revenue (migration 20261227235500) and 76% a total debt
-- (20261227235700).
--
-- `lines.sec.<metric>` is the share among companies with SEC statements, `lines.other.<metric>` among the
-- rest. Both count companies with a yearly balance sheet of the last two years, so a company we hold no
-- accounts for is not counted as missing each line: that is a different gap, and `coverage_current`
-- shows it. `security.is_tradeable` is not asked: it marks how a company was added, and is off for
-- Toyota. A line at 0 is written too, since a line that disappears is what this is for.
--
-- About a minute on production, from index lookups. Read by the panel "Which yearly figures companies hold"
-- and the alert `muffin-line-share-fell`. Guarded by tests/a-line-few-companies-hold-is-counted.sql.

create or replace function market.sample_line_shares()
 returns integer
 language plpgsql
 security definer
 set search_path to 'market', 'pg_catalog', 'pg_temp'
as $function$
declare
  taken integer;
begin
  insert into market.universe_sample (sampled_at, metric, value)
  with company as materialized (
    select s.security_id,
           exists (select 1 from market.security_statement t
                    where t.security_id = s.security_id and t.source_code = 'sec-xbrl') as files_with_sec
      from market.security s
     where s.security_type_code = 'equity'
       and exists (select 1 from market.security_metric m
                    where m.security_id = s.security_id and m.metric_code = 'total_assets'
                      and m.period_type = 'annual' and m.as_of > current_date - 730)
  ),
  held as (
    select c.files_with_sec, m.code,
           exists (select 1 from market.security_metric x
                    where x.security_id = c.security_id and x.metric_code = m.code
                      and x.period_type = 'annual' and x.as_of > current_date - 730) as is_held
      from company c
     cross join market.metric m
     where m.category in ('income_statement', 'balance_sheet', 'cash_flow')
  )
  select now(), 'lines.' || case when files_with_sec then 'sec.' else 'other.' end || code,
         round(100.0 * count(*) filter (where is_held) / count(*), 2)
    from held
   group by files_with_sec, code
  on conflict do nothing;
  get diagnostics taken = row_count;
  return taken;
end $function$;

revoke all on function market.sample_line_shares() from public;
grant execute on function market.sample_line_shares() to service_role;
grant select on market.metric to metrics_ro;

do $$
begin
  if to_regclass('cron.job') is null then
    raise notice '  --  no pg_cron here (the migration tests): nothing to schedule';
    return;
  end if;
  -- After the company lane's day (03:30 to about 06:00).
  execute $q$
    select cron.schedule(
      'muffin-line-shares',
      '41 6 * * *',
      $c$set statement_timeout = '300s'; select market.sample_line_shares()$c$)
  $q$;
end $$;

-- The first sample, so the panel and the alert have something to read.
select market.sample_line_shares();
