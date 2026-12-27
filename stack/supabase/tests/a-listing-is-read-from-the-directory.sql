-- `market.listing` shows every venue's line of a company we hold, as the directory states it now.
--
-- WHY THIS EXISTS. It was a table an edge function last wrote in September 2026. A company added
-- since had no row in it, so its regulator was asked about nothing and its foreign symbols led
-- nowhere, and no count could show either. As a view it cannot fall behind.

\set ON_ERROR_STOP on
begin;

insert into market.security_type (code, name) values ('equity', 'Equity') on conflict do nothing;
insert into market.data_source (code, name) values ('yfinance', 'yfinance'), ('openfigi', 'OpenFIGI') on conflict do nothing;
insert into market.identifier_kind (code, name, is_global_unique) values
  ('share_class_figi', 'share class', true), ('former_ticker', 'former ticker', true) on conflict do nothing;
insert into market.countries (iso2, name, flag, drillable) values ('ZL', 'Listland', 'ZL', false) on conflict do nothing;
insert into market.exchange (exch_code, country_iso2, suffix, preference) values
  ('ZL1', 'ZL', '.ZL', 1), ('ZL2', 'ZL', '.ZF', 2) on conflict do nothing;
insert into market.security (security_id, name, security_type_code, country_iso2) values
  ('00000000-0000-0000-0000-000122715001', 'T2715 Company', 'equity', 'ZL'),
  ('00000000-0000-0000-0000-000122715002', 'T2715 Unlisted', 'equity', 'ZL');
insert into market.security_identifier (kind_code, value, security_id, source_code) values
  ('share_class_figi', 'T2715CLS', '00000000-0000-0000-0000-000122715001', 'openfigi'),
  ('former_ticker', 'ZOLD.ZL', '00000000-0000-0000-0000-000122715001', 'openfigi');
insert into market.venue_listing (figi, exch_code, ticker, provider_symbol, share_class_figi) values
  ('T2715HOME', 'ZL1', 'ZHOME', 'ZHOME.ZL', 'T2715CLS'),
  ('T2715AWAY', 'ZL2', 'ZAWAY', 'ZAWAY.ZF', 'T2715CLS');

set local role ingest_rw;
select market.derive_security_listing() \g /dev/null
reset role;
refresh materialized view market.symbol_security;

do $$
declare got text;
begin
  set local role anon;
  select string_agg(symbol || case when is_primary then '*' else '' end, ' ' order by symbol) into got
    from market.listing where security_id = '00000000-0000-0000-0000-000122715001';
  if got is distinct from 'ZAWAY ZHOME*' then
    raise exception 'the company''s lines read as %, expected ZAWAY ZHOME* (the home line primary)', got;
  end if;
  select string_agg(symbol || '>' || current_symbol, ' ' order by symbol) into got
    from market.symbol_alias where symbol in ('ZAWAY.ZF', 'ZOLD.ZL', 'ZHOME.ZL');
  if got is distinct from 'ZAWAY.ZF>ZHOME.ZL ZOLD.ZL>ZHOME.ZL' then
    raise exception 'a foreign line''s symbol and a former one should lead to ZHOME.ZL, got: %', got;
  end if;
  reset role;
end $$;

-- A line the directory stops returning is no longer a listing.
update market.venue_listing set absent_since = now() where figi = 'T2715AWAY';
select market.derive_security_listing() \g /dev/null
do $$
begin
  if exists (select 1 from market.listing where symbol = 'ZAWAY') then
    raise exception 'a line the directory no longer returns is still listed';
  end if;
  -- THE BACKUP STEERS NOTHING: a row in it changes neither the symbol nor the redirects.
  insert into market.listing_legacy (security_id, exch_code, symbol, provider_symbol, is_primary)
  values ('00000000-0000-0000-0000-000122715002', 'ZL1', 'ZLEG', 'ZLEG.ZL', true);
  if exists (select 1 from market.security_symbol where security_id = '00000000-0000-0000-0000-000122715002') then
    raise exception 'a company is shown under a symbol only the old table holds';
  end if;
  if has_table_privilege('anon', 'market.listing_legacy', 'select') then
    raise exception 'anon can still read the old table';
  end if;
  raise notice 'ok  listings are the directory''s, and the old table steers nothing';
end $$;
rollback;
