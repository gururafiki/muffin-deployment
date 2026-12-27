CREATE OR REPLACE FUNCTION market.segment_figures_changed()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'market', 'pg_catalog'
AS $function$
begin
  -- DO UPDATE, NOT DO NOTHING. `do nothing` takes no lock on a row already there, so an update
  -- running meanwhile could take the company, read its figures from before this transaction commits,
  -- and leave it named by nobody. The row lock makes that update skip the company until then.
  -- IN ORDER, so two writers naming the same companies wait for each other rather than deadlock.
  if tg_op = 'UPDATE' then
    -- A figure moved to another listing changes both.
    insert into market.segment_spine_due as d (security_id, changed_at)
    select c.security_id, now() from (select security_id from changed union select security_id from replaced) c
     order by 1
    on conflict (security_id) do update set changed_at = excluded.changed_at;
  else
    insert into market.segment_spine_due as d (security_id, changed_at)
    select distinct c.security_id, now() from changed c order by 1
    on conflict (security_id) do update set changed_at = excluded.changed_at;
  end if;
  return null;
end;
$function$;
