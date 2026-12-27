-- A FIXTURE'S LISTINGS, WRITTEN WHERE A LISTING LIVES. `market.listing` is a view over the venue
-- directory and `security_listing`, so a test cannot insert into it. Include this file inside the
-- test's transaction and insert into `listing_fixture` instead: each row becomes one directory line
-- and one tracked listing of its security.
--
--   \i stack/supabase/tests/fixtures/listing.sql
create temp table listing_fixture (
  security_id     uuid not null,
  exch_code       text not null,
  symbol          text,
  provider_symbol text,
  is_primary      boolean not null default false,
  source_code     text,
  currency_code   text,
  primary key (security_id, exch_code)
) on commit drop;

create function pg_temp.store_listing_fixture() returns trigger language plpgsql as $f$
declare
  v_figi text := 'FIXTURE-' || md5(new.security_id::text || '|' || new.exch_code);
begin
  insert into market.venue_listing (figi, exch_code, ticker, provider_symbol)
  values (v_figi, new.exch_code, coalesce(new.symbol, new.provider_symbol), new.provider_symbol);
  insert into market.security_listing (figi, security_id, is_primary, currency_code)
  values (v_figi, new.security_id, new.is_primary, new.currency_code);
  return new;
end
$f$;

create trigger store_listing_fixture after insert on listing_fixture
  for each row execute function pg_temp.store_listing_fixture();
