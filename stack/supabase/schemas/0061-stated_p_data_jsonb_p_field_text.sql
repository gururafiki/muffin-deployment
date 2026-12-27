CREATE OR REPLACE FUNCTION market.stated(p_data jsonb, p_field text)
 RETURNS numeric
 LANGUAGE sql
 IMMUTABLE PARALLEL SAFE
AS $function$
  select case when jsonb_typeof(p_data -> p_field) = 'number' then nullif((p_data ->> p_field)::numeric, 0) end
$function$;
