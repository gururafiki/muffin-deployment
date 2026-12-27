-- A COMPANY IS SHOWN UNDER THE SYMBOL ITS PRICE COMES FROM, AND ITS OTHER NAMES LEAD TO IT.
--
-- Tencent read `TCTZF`, a US over-the-counter line, over the price and chart of `0700.HK`: the display
-- rule preferred the legacy primary listing (migration 20261225110000).
--
-- THE FIXTURE MAKES THE THREE SOURCES DISAGREE. One company has all three, one has a listing and a ticker
-- and no priced symbol, one has only a ticker, so each place in the order is the only thing that can
-- give its answer. An alias is refused when it is another company's own symbol, or leads to two.

\set ON_ERROR_STOP on

begin;
\i stack/supabase/tests/fixtures/listing.sql

insert into market.security_type (code, name) values ('equity','Equity') on conflict do nothing;
insert into market.identifier_kind (code, name) values ('ticker','Ticker') on conflict do nothing;
insert into market.data_source (code, name, priority) values ('test','Test fixture',1) on conflict (code) do nothing;
insert into market.countries (iso2, name, flag, drillable) values ('ZS','Symboland','ZS',false) on conflict (iso2) do nothing;
insert into market.exchange (exch_code, country_iso2, suffix) values ('ZS1','ZS','.ZS'), ('ZS2','ZS','')
on conflict (exch_code) do nothing;

insert into market.security (security_id, name, security_type_code) values
  ('00000000-0000-0000-0000-000000122511','T1225 Priced','equity'),
  ('00000000-0000-0000-0000-000000122512','T1225 Listed only','equity'),
  ('00000000-0000-0000-0000-000000122513','T1225 Ticker only','equity'),
  ('00000000-0000-0000-0000-000000122514','T1225 Twin A','equity'),
  ('00000000-0000-0000-0000-000000122515','T1225 Twin B','equity')
on conflict (security_id) do nothing;
insert into market.security_provider_symbol (security_id, provider_code, symbol) values
  ('00000000-0000-0000-0000-000000122511','yfinance','0700.ZS'),
  ('00000000-0000-0000-0000-000000122514','yfinance','TWA.ZS'),
  ('00000000-0000-0000-0000-000000122515','yfinance','TWB.ZS')
on conflict do nothing;
insert into listing_fixture (security_id, exch_code, symbol, provider_symbol, is_primary, source_code) values
  ('00000000-0000-0000-0000-000000122511','ZS2','ZTCTZF','ZTCTZF',true,'test'),
  ('00000000-0000-0000-0000-000000122511','ZS1','ZONLYT','ZONLYT',false,'test'),
  ('00000000-0000-0000-0000-000000122512','ZS1','LST','LST.ZS',true,'test'),
  ('00000000-0000-0000-0000-000000122512','ZS2','ZLSTB','ZLSTB',false,'test'),
  ('00000000-0000-0000-0000-000000122514','ZS2','ZTWIN','ZTWIN',true,'test'),
  ('00000000-0000-0000-0000-000000122515','ZS2','ZTWIN','ZTWIN',true,'test')
on conflict do nothing;
insert into market.security_identifier (kind_code, value, security_id, source_code) values
  ('ticker','ZTCKR1','00000000-0000-0000-0000-000000122511','test'),
  ('ticker','ZTCKR2','00000000-0000-0000-0000-000000122512','test'),
  ('ticker','ZONLYT','00000000-0000-0000-0000-000000122513','test')
on conflict do nothing;
refresh materialized view market.symbol_security;

do $$
declare got text;
begin
  select string_agg(symbol, ',' order by security_id) into got from market.security_symbol
   where security_id::text like '00000000-0000-0000-0000-00000012251%';
  if got is distinct from '0700.ZS,LST.ZS,ZONLYT,TWA.ZS,TWB.ZS' then
    raise exception 'shown as %, not the priced symbol, else the listing, else the ticker (0700.ZS,LST.ZS,ZONLYT,TWA.ZS,TWB.ZS)', got;
  end if;

  select string_agg(symbol || '>' || current_symbol, ',' order by symbol) into got from market.symbol_alias
   where symbol in ('ZTCTZF','ZTCKR1','ZTCKR2','ZONLYT','ZTWIN','0700.ZS');
  if got is distinct from 'ZTCKR1>0700.ZS,ZTCKR2>LST.ZS,ZTCTZF>0700.ZS' then
    raise exception 'aliases are %, expected ZTCKR1>0700.ZS,ZTCKR2>LST.ZS,ZTCTZF>0700.ZS: ZONLYT is another company''s own symbol and ZTWIN names two', got;
  end if;
  if not has_table_privilege('anon', 'market.symbol_alias', 'select') then
    raise exception 'the app cannot read symbol_alias';
  end if;
  raise notice 'ok  a company is shown under the symbol we price, and its other names lead to it';
end $$;

rollback;

\echo 'ok: the symbol we price is the symbol we show'
