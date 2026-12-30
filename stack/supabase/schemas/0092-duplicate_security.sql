do $$
declare k char;
begin
  select c.relkind into k from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'market' and c.relname = 'duplicate_security';
  if k = 'm' then execute 'drop materialized view if exists market.duplicate_security cascade';
  elsif k = 'v' then execute 'drop view if exists market.duplicate_security cascade';
  end if;
end $$;
create view market.duplicate_security as
WITH pair AS MATERIALIZED (
         SELECT DISTINCT LEAST(q.security_id, i.security_id) AS a,
            GREATEST(q.security_id, i.security_id) AS b,
            i.value AS share_class_figi
           FROM market.identifier_probe q
             JOIN market.security_identifier i ON i.kind_code = 'share_class_figi'::text AND i.value = q.value AND i.security_id <> q.security_id
             JOIN market.security s ON s.security_id = q.security_id AND s.security_type_code = 'equity'::text
             JOIN market.security h ON h.security_id = i.security_id AND h.security_type_code = 'equity'::text
          WHERE q.scheme = 'share_class_figi'::text AND q.outcome = 'hit'::text AND NOT (EXISTS ( SELECT 1
                   FROM market.security_identifier o
                  WHERE o.security_id = q.security_id AND o.kind_code = 'share_class_figi'::text))
        ), side AS MATERIALIZED (
         SELECT p.a,
            p.b,
            p.share_class_figi,
            x.security_id,
            s.name,
            s.first_seen_at,
            ( SELECT y.symbol
                   FROM market.security_symbol y
                  WHERE y.security_id = x.security_id) AS symbol
           FROM pair p
             CROSS JOIN LATERAL ( VALUES (p.a), (p.b)) x(security_id)
             JOIN market.security s ON s.security_id = x.security_id
        ), judged AS (
         SELECT d_1.a,
            d_1.b,
            d_1.share_class_figi,
            d_1.security_id,
            d_1.name,
            d_1.first_seen_at,
            d_1.symbol,
            (EXISTS ( SELECT 1
                   FROM market.promotion_probe pp
                  WHERE pp.outcome = 'priced'::text AND upper(pp.symbol) = upper(d_1.symbol))) AS priced,
            (EXISTS ( SELECT 1
                   FROM market.identifier_probe h
                  WHERE (h.security_id = ANY (ARRAY[d_1.a, d_1.b])) AND h.scheme = 'symbol'::text AND h.provider = 'openfigi'::text AND h.outcome = 'hit'::text AND upper(h.value) = upper(d_1.symbol))) AS home,
                CASE
                    WHEN count(d_1.symbol) OVER w = 2 AND min(d_1.symbol) OVER w = max(d_1.symbol) OVER w THEN 0::bigint
                    ELSE ( SELECT count(*) AS count
                       FROM market.price_bar b
                      WHERE b.security_id = d_1.security_id)
                END AS bars,
            ( SELECT count(*) AS count
                   FROM market.security_statement st
                  WHERE st.security_id = d_1.security_id) AS statements
           FROM side d_1
          WINDOW w AS (PARTITION BY d_1.a, d_1.b)
        ), ranked AS (
         SELECT j.a,
            j.b,
            j.share_class_figi,
            j.security_id,
            j.name,
            j.first_seen_at,
            j.symbol,
            j.priced,
            j.home,
            j.bars,
            j.statements,
            row_number() OVER (PARTITION BY j.a, j.b ORDER BY j.priced DESC, j.home DESC, j.bars DESC, j.statements DESC, j.first_seen_at, j.security_id) AS place
           FROM judged j
        )
 SELECT k.security_id AS kept_id,
    d.security_id AS dropped_id,
    k.share_class_figi,
    k.symbol AS kept_symbol,
    d.symbol AS dropped_symbol,
    k.name AS kept_name,
    d.name AS dropped_name,
        CASE
            WHEN k.priced THEN 'priced by the promotion probe'::text
            WHEN k.home THEN 'the home line'::text
            WHEN k.bars > d.bars THEN 'the longer price history'::text
            WHEN k.statements > d.statements THEN 'more statements'::text
            ELSE 'the older record'::text
        END AS chosen_by
   FROM ranked k
     JOIN ranked d ON d.a = k.a AND d.b = k.b AND d.place = 2
  WHERE k.place = 1;
