CREATE OR REPLACE FUNCTION market.share_fields()
 RETURNS TABLE(source_code text, shares_diluted text, shares_basic text, net_income text, eps_diluted text, eps_basic text)
 LANGUAGE sql
 STABLE PARALLEL SAFE
AS $function$
  select f.source_code,
         max(f.field) filter (where f.metric_code = 'shares_diluted'), max(f.field) filter (where f.metric_code = 'shares_basic'),
         max(f.field) filter (where f.metric_code = 'net_income'),
         max(f.field) filter (where f.metric_code = 'eps_diluted'), max(f.field) filter (where f.metric_code = 'eps_basic')
    from market.metric_source_field f where f.statement = 'income' group by 1
$function$;
