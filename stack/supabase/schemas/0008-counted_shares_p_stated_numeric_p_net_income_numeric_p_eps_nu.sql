CREATE OR REPLACE FUNCTION market.counted_shares(p_stated numeric, p_net_income numeric, p_eps numeric)
 RETURNS numeric
 LANGUAGE sql
 IMMUTABLE PARALLEL SAFE
AS $function$
  select coalesce((select p_stated * k from (values (1000::numeric), (1000000), (0.001), (0.000001)) v (k)
                    where p_stated > 0 and p_net_income <> 0 and p_eps <> 0
                      and p_stated * k * abs(p_eps) between abs(p_net_income) / 3 and abs(p_net_income) * 3),
                  p_stated)
$function$;
