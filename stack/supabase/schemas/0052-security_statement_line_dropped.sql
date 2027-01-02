CREATE OR REPLACE FUNCTION market.security_statement_line_dropped()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
declare
  v_old    jsonb := market.lines_to_read(old.source_code, old.statement, old.data);
  v_new    jsonb := market.lines_to_read(new.source_code, new.statement, new.data);
  v_period text  := case when lower(coalesce(new.period_type, 'annual')) in ('fy', 'annual') then 'annual'
                         when lower(new.period_type) like 'q%' then 'quarter'
                         else lower(new.period_type) end;
  v_gone   text[];
begin
  with gone as (
    delete from market.security_metric m
     using market.metric_source_field f
     where f.source_code = new.source_code
       and f.statement   = new.statement
       and jsonb_typeof(v_old -> f.field) = 'number'
       and jsonb_typeof(v_new -> f.field) is distinct from 'number'
       and m.security_id = new.security_id
       and m.source_code = new.source_code
       and m.metric_code = f.metric_code
       and m.period_type = v_period
       and m.as_of       = new.period_ending
    returning m.metric_code
  )
  select array_agg(metric_code) into v_gone from gone;
  if v_gone is null then
    return null;
  end if;

  delete from market.security_metric m
   where m.security_id = new.security_id
     and m.source_code = 'derived'
     and m.period_type = v_period
     and m.as_of       = new.period_ending
     and ((m.metric_code = 'free_cash_flow' and v_gone && array['operating_cash_flow', 'capital_expenditure'])
       or (m.metric_code = 'total_debt'     and v_gone && array['long_term_debt', 'short_term_debt']));

  update market.security_statement st
     set derived_at = null
   where st.security_id   = new.security_id
     and st.period_ending = new.period_ending
     and case when lower(coalesce(st.period_type, 'annual')) in ('fy', 'annual') then 'annual'
              when lower(st.period_type) like 'q%' then 'quarter'
              else lower(st.period_type) end = v_period
     and st.derived_at is not null;

  delete from market.ttm_derivation t where t.security_id = new.security_id;
  return null;
end;
$function$;
