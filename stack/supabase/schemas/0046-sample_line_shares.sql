CREATE OR REPLACE FUNCTION market.sample_line_shares()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'market', 'pg_catalog', 'pg_temp'
AS $function$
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
