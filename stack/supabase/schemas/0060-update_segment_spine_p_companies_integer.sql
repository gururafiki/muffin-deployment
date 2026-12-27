CREATE OR REPLACE FUNCTION market.update_segment_spine(p_companies integer DEFAULT 200)
 RETURNS TABLE(companies integer, rows_changed integer, remaining integer)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'market', 'pg_catalog'
AS $function$
declare
  t0    timestamptz := clock_timestamp();
  t1    timestamptz;
  taken uuid[];
  n     integer := 0;
begin
  -- SKIP LOCKED: a company whose writer has not committed is left for the next call.
  with next as (
    select d.security_id from market.segment_spine_due d
     order by d.changed_at, d.security_id limit p_companies for update skip locked
  ), gone as (
    delete from market.segment_spine_due d using next where d.security_id = next.security_id
    returning d.security_id
  )
  select array_agg(gone.security_id) into taken from gone;

  -- A NEW STATEMENT, SO IT SEES WHAT THE WRITERS OF THESE COMPANIES COMMITTED before their locks
  -- were released to the one above.
  if taken is not null then
    select w.rows_changed into n from market.write_segment_spine(taken) w;
  end if;

  t1 := clock_timestamp();
  insert into market.universe_sample (sampled_at, metric, value)
  values (t1, 'segment_spine.duration_ms', (extract(epoch from t1 - t0) * 1000)::integer),
         (t1, 'segment_spine.rows', (select count(*) from market.security_segment_spine)),
         (t1, 'segment_spine.companies_updated', coalesce(cardinality(taken), 0))
  on conflict do nothing;
  return query select coalesce(cardinality(taken), 0), n,
                      (select count(*)::integer from market.segment_spine_due);
end;
$function$;
