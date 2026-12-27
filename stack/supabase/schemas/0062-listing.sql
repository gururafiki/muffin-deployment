do $$
declare k char;
begin
  select c.relkind into k from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'market' and c.relname = 'listing';
  if k = 'm' then execute 'drop materialized view if exists market.listing cascade';
  elsif k = 'v' then execute 'drop view if exists market.listing cascade';
  end if;
end $$;
create view market.listing as
SELECT sl.security_id,
    v.exch_code,
    v.ticker AS symbol,
    v.provider_symbol,
    sl.figi,
    sl.is_primary,
    sl.currency_code,
    sl.first_seen_at,
    sl.last_seen_at
   FROM market.security_listing sl
     JOIN market.venue_listing v ON v.figi = sl.figi;
