-- A `ticker` is a US ticker, so a company is given its own SEC number and never a namesake's. Migration
-- 20261225160000.
--
--   API   a London company added from the directory, holding the SEC number its local ticker matched
--   ADR   added from its US line: no ISIN either, and its ticker IS a US ticker
--   SAP   a German company with an ISIN: OpenFIGI answered for its US line, so the ticker stays
--   OLD   added from the directory, no SEC number: loses the ticker and nothing else

\set ON_ERROR_STOP on

begin;

insert into market.countries (iso2, name, flag, drillable) values ('ZQ', 'Tickerland', 'ZQ', false), ('US', 'United States', 'US', true)
on conflict (iso2) do nothing;
insert into market.security_type (code, name) values ('equity','Equity') on conflict do nothing;
insert into market.identifier_kind (code, name) values ('ticker','Ticker'),('isin','ISIN'),('figi','FIGI') on conflict do nothing;
insert into market.data_source (code, name, priority) values ('openfigi','OpenFIGI',50),('yfinance','yfinance',100) on conflict (code) do nothing;
insert into market.exchange (exch_code, country_iso2, suffix, preference, enabled) values ('US','US','',1,true), ('T9Q','ZQ','.ZQ',1,true)
on conflict (exch_code) do nothing;
insert into market.security (security_id, name, security_type_code, cik) values
  ('00000000-0000-0000-0000-000012250031','T1225 Property Income Trust','equity', 91225031),
  ('00000000-0000-0000-0000-000012250032','T1225 An ADR','equity', 91225032),
  ('00000000-0000-0000-0000-000012250033','T1225 German','equity', 91225033),
  ('00000000-0000-0000-0000-000012250034','T1225 Old','equity', null)
on conflict (security_id) do nothing;
insert into market.security_provider_symbol (security_id, provider_code, symbol) values
  ('00000000-0000-0000-0000-000012250031','yfinance','T9API.ZQ'), ('00000000-0000-0000-0000-000012250032','yfinance','T9ADR'),
  ('00000000-0000-0000-0000-000012250033','yfinance','T9SAP.ZQ'), ('00000000-0000-0000-0000-000012250034','yfinance','T9OLD.ZQ')
on conflict do nothing;
insert into market.security_identifier (kind_code, value, security_id, source_code) values
  ('ticker','T9API','00000000-0000-0000-0000-000012250031','openfigi'), ('ticker','T9ADR','00000000-0000-0000-0000-000012250032','openfigi'),
  ('ticker','T9SAP','00000000-0000-0000-0000-000012250033','openfigi'), ('isin','ZQ0009122503','00000000-0000-0000-0000-000012250033','openfigi'),
  ('ticker','T9OLD','00000000-0000-0000-0000-000012250034','openfigi')
on conflict do nothing;

do $$
begin
  if (select count(*) from market.security_filer where filer_id in ('91225031','91225032','91225033')) <> 3 then
    raise exception 'the fixture has no SEC registrations to withdraw';
  end if;
end $$;

\i stack/supabase/migrations/20261225160000_a_ticker_is_a_us_ticker.sql

do $$
declare got text;
begin
  select string_agg(value, ',' order by value) into got from market.security_identifier
   where kind_code = 'ticker' and value like 'T9%';
  if got is distinct from 'T9ADR,T9SAP' then
    raise exception 'tickers left: %, expected T9ADR,T9SAP', got;
  end if;
  select string_agg(filer_id, ',' order by filer_id) into got from market.security_filer
   where source_code = 'sec' and filer_id like '9122503_';
  if got is distinct from '91225032,91225033' then
    raise exception 'SEC registrations left: %, expected 91225032,91225033', got;
  end if;
  if (select count(*) from market.symbol_security where symbol in ('T9API.ZQ','T9OLD.ZQ')) <> 2 then
    raise exception 'a company lost its symbol with its ticker';
  end if;
end $$;

-- SEC's map run again does not bring the namesake back, and still finds the ADR's own number.
do $$
begin
  update market.security set cik = null where security_id = '00000000-0000-0000-0000-000012250032';
  perform market.apply_cik_map('{"T9API": 91225031, "T9ADR": 91225032}'::jsonb);
  if (select cik from market.security where security_id = '00000000-0000-0000-0000-000012250031') is not null then
    raise exception 'the namesake''s SEC number came back';
  end if;
  if (select cik from market.security where security_id = '00000000-0000-0000-0000-000012250032') is distinct from 91225032 then
    raise exception 'a US ticker no longer finds its SEC number';
  end if;
end $$;

-- A company tracked by hand from here on stores the ticker of a US line only.
insert into market.venue_listing (figi, composite_figi, exch_code, ticker, name, country_iso2, provider_symbol) values
  ('BBGT9Q000001','BBGT9Q000001','T9Q','T9LOC','T1225 Local','ZQ','T9LOC.ZQ'), ('BBGT9Q000002','BBGT9Q000002','US','T9USA','T1225 American','US','T9USA');
do $$
declare got text;
begin
  perform set_config('request.jwt.claims', '{"role":"service_role","app_metadata":{"role":"admin"}}', true);
  perform market.promote_listing('BBGT9Q000001'), market.promote_listing('BBGT9Q000002');
  select string_agg(value, ',' order by value) into got from market.security_identifier
   where value in ('T9LOC','T9USA','BBGT9Q000001','BBGT9Q000002');
  if got is distinct from 'BBGT9Q000001,BBGT9Q000002,T9USA' then
    raise exception 'tracking by hand stored %, expected both FIGIs and the US ticker alone', got;
  end if;
  raise notice 'ok  a ticker is a US ticker';
end $$;

rollback;
