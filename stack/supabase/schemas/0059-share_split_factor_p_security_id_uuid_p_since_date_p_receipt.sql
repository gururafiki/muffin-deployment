CREATE OR REPLACE FUNCTION market.share_split_factor(p_security_id uuid, p_since date, p_receipt boolean DEFAULT false)
 RETURNS numeric
 LANGUAGE sql
 STABLE PARALLEL SAFE
AS $function$
  -- TEN FIGURES, NOT TEN DECIMALS: five reverse splits can multiply to 0.0000000000012, which ten
  -- decimals make zero.
  select coalesce(round(exp(sum(ln(a.value))), greatest(10, 10 - floor(sum(ln(a.value)) / ln(10.0))::integer)), 1)
    from market.security_corporate_action a
   where a.security_id = p_security_id and a.kind = 'split'
     and a.ex_date > p_since and a.ex_date <= current_date
     and market.is_share_split(a.value)
     -- A RECEIPT'S LARGE "SPLIT" changes how many shares it stands for, not the shares: TAL's 6 in 2017,
     -- Daqo's 5 in 2020. A stock dividend of a few per cent reaches both.
     and (not p_receipt or (a.value > 0.67 and a.value < 1.5))
$function$;
