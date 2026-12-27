CREATE OR REPLACE FUNCTION market.share_split_factor(p_security_id uuid, p_since date)
 RETURNS numeric
 LANGUAGE sql
 STABLE PARALLEL SAFE
AS $function$
  select coalesce(round(exp(sum(ln(a.value))), 10), 1)
    from market.security_corporate_action a
   where a.security_id = p_security_id and a.kind = 'split'
     and a.ex_date > p_since and a.ex_date <= current_date
     and market.is_share_split(a.value)
$function$;
