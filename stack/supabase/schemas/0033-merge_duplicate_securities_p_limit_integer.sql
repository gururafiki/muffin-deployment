CREATE OR REPLACE FUNCTION market.merge_duplicate_securities(p_limit integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'market', 'pg_catalog'
AS $function$
declare
  v_pair   record;
  v_used   uuid[] := '{}';
  v_merged jsonb := '[]';
  v_found  integer;
begin
  select count(*) into v_found from market.duplicate_security;
  for v_pair in select * from market.duplicate_security order by kept_symbol, dropped_id loop
    exit when jsonb_array_length(v_merged) >= greatest(0, coalesce(p_limit, 0));
    -- Three records of one class are two pairs sharing a member: the second waits for the next call.
    continue when v_pair.kept_id = any (v_used) or v_pair.dropped_id = any (v_used);
    v_merged := v_merged || (market.merge_security(v_pair.kept_id, v_pair.dropped_id, 'share_class')
                             || jsonb_build_object('chosen_by', v_pair.chosen_by));
    v_used := v_used || v_pair.kept_id || v_pair.dropped_id;
  end loop;
  if jsonb_array_length(v_merged) > 0 then perform market.refresh_symbol_map(); end if;
  return jsonb_build_object('found', v_found, 'merged', v_merged);
end;
$function$;
