CREATE OR REPLACE FUNCTION market.rebuild_segment_spine()
 RETURNS TABLE(rows_changed integer, missed uuid[])
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'market', 'pg_catalog'
AS $function$
declare
  waiting uuid[];
begin
  select coalesce(array_agg(d.security_id), '{}') into waiting from market.segment_spine_due d;
  return query
  select w.rows_changed,
         array(select c from unnest(w.companies) c where c <> all (waiting)
                 and not exists (select 1 from market.segment_spine_due d where d.security_id = c)
                order by c)
    from market.write_segment_spine(null) w;
end;
$function$;
