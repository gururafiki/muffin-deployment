do $$
declare k char;
begin
  select c.relkind into k from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'market' and c.relname = 'security_earnings_history';
  if k = 'm' then execute 'drop materialized view if exists market.security_earnings_history cascade';
  elsif k = 'v' then execute 'drop view if exists market.security_earnings_history cascade';
  end if;
end $$;
create view market.security_earnings_history as
WITH ranked AS (
         SELECT h.security_id,
            h.period_ending,
            h.reported_date,
            h.eps_actual,
            h.eps_estimated,
            h.source_code,
            h.as_of,
            COALESCE(p.rank, 2147483647) AS rank,
            first_value(h.reported_date) OVER (PARTITION BY h.security_id, h.period_ending ORDER BY (h.reported_date IS NULL), (COALESCE(p.rank, 2147483647)), h.source_code) AS quarter_reported
           FROM market.security_eps_history h
             LEFT JOIN market.eps_history_precedence p ON p.source_code = h.source_code
        )
 SELECT DISTINCT ON (security_id, period_ending) security_id,
    period_ending,
    COALESCE(reported_date, quarter_reported) AS reported_date,
    eps_actual AS actual,
    eps_estimated AS estimate,
    eps_actual - eps_estimated AS surprise,
        CASE
            WHEN eps_estimated <> 0::numeric THEN round((eps_actual - eps_estimated) / abs(eps_estimated) * 100::numeric, 2)
            ELSE NULL::numeric
        END AS surprise_pct,
    eps_actual >= eps_estimated AS beat,
    source_code,
    as_of
   FROM ranked r
  ORDER BY security_id, period_ending, (eps_actual IS NULL), rank, source_code;
