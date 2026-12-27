CREATE OR REPLACE FUNCTION market.is_share_split(p_ratio numeric)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE PARALLEL SAFE
AS $function$
  select p_ratio > 0 and (
    p_ratio >= 1.5 or p_ratio <= 0.67
    or (p_ratio >= 1 and abs(p_ratio * 100 - round(p_ratio * 100)) < 0.001)
    or exists (select 1 from generate_series(1, 10) q
                where abs(p_ratio * q - round(p_ratio * q)) < 0.001 * q
                   or abs(q / p_ratio - round(q / p_ratio)) < 0.001 * q))
$function$;
