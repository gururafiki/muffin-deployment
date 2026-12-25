do $$
declare k char;
begin
  select c.relkind into k from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'market' and c.relname = 'second_line';
  if k = 'm' then execute 'drop materialized view if exists market.second_line cascade';
  elsif k = 'v' then execute 'drop view if exists market.second_line cascade';
  end if;
end $$;
create view market.second_line as
SELECT DISTINCT b.figi,
    b.share_class_figi,
    b.ticker,
    b.name,
    a.ticker AS company_ticker
   FROM market.venue_listing b
     CROSS JOIN ( VALUES (1), (2)) n(k)
     JOIN market.venue_listing a ON a.exch_code = b.exch_code AND a.ticker = "left"(b.ticker, - n.k) AND "left"(a.name, 5) = "left"(b.name, 5)
  WHERE (b.exch_code = ANY (ARRAY['SW'::text, 'SE'::text])) AND "right"(b.ticker, n.k) = repeat('E'::text, n.k);
