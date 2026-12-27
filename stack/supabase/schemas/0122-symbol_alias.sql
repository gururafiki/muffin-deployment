do $$
declare k char;
begin
  select c.relkind into k from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'market' and c.relname = 'symbol_alias';
  if k = 'm' then execute 'drop materialized view if exists market.symbol_alias cascade';
  elsif k = 'v' then execute 'drop view if exists market.symbol_alias cascade';
  end if;
end $$;
create view market.symbol_alias as
WITH named AS (
         SELECT l.provider_symbol AS symbol,
            l.security_id
           FROM market.listing l
          WHERE l.provider_symbol IS NOT NULL
        UNION
         SELECT i.value,
            i.security_id
           FROM market.security_identifier i
          WHERE i.kind_code = ANY (ARRAY['ticker'::text, 'former_ticker'::text])
        UNION
         SELECT m.dropped_symbol,
            m.kept_id
           FROM market.security_merge m
          WHERE m.dropped_symbol IS NOT NULL
        )
 SELECT n.symbol,
    min(n.security_id::text)::uuid AS security_id,
    min(c.symbol) AS current_symbol
   FROM named n
     JOIN market.symbol_security c ON c.security_id = n.security_id
  WHERE n.symbol <> c.symbol AND NOT (EXISTS ( SELECT 1
           FROM market.symbol_security x
          WHERE x.symbol = n.symbol))
  GROUP BY n.symbol
 HAVING count(DISTINCT n.security_id) = 1;
