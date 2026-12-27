CREATE OR REPLACE FUNCTION market.statement_figure(p_source text, p_data jsonb, p_metrics text[])
 RETURNS numeric
 LANGUAGE sql
 STABLE PARALLEL SAFE
AS $function$
  select (p_data ->> f.field)::numeric
    from unnest(p_metrics) with ordinality m (code, o)
    join market.metric_source_field f
      on f.metric_code = m.code and f.source_code = p_source and f.statement = 'income'
   where jsonb_typeof(p_data -> f.field) = 'number' and (p_data ->> f.field)::numeric <> 0
   order by m.o limit 1
$function$;
