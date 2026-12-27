CREATE OR REPLACE FUNCTION market.segment_member_changed()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'market', 'pg_catalog'
AS $function$
begin
  insert into market.segment_spine_due as d (security_id, changed_at)
  select distinct s.security_id, now()
    from changed c join market.security_segment_spine s on s.member_code = c.member_code
   order by 1
  on conflict (security_id) do update set changed_at = excluded.changed_at;
  return null;
end;
$function$;
