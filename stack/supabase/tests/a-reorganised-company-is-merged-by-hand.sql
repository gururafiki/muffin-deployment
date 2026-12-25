-- Six reorganised companies become one record each, three buyback lines go, and Calida is tracked under
-- its own line. Migration 20261225180000, over the ids production holds.

\set ON_ERROR_STOP on

begin;

insert into market.countries (iso2, name, flag, drillable) values ('CH', 'Switzerland', 'CH', true), ('US', 'United States', 'US', true)
on conflict (iso2) do nothing;
insert into market.security_type (code, name) values ('equity','Equity') on conflict do nothing;
insert into market.identifier_kind (code, name) values ('ticker','Ticker'),('isin','ISIN'),('figi','FIGI'),('share_class_figi','Share class') on conflict do nothing;
insert into market.data_source (code, name, priority) values ('openfigi','OpenFIGI',50),('yfinance','yfinance',100) on conflict (code) do nothing;
insert into market.exchange (exch_code, country_iso2, suffix, preference, enabled) values ('SW','CH','.SW',1,true) on conflict (exch_code) do nothing;

insert into market.security (security_id, name, security_type_code, country_iso2) values
  ('19cdbd1e-3ee7-4fb8-90ba-d95fae2264cd','ExxonMobil Holdings Corp.','equity','US'),
  ('6b666f03-93a9-4bee-9e2b-3a896ab788ab','Exxon Mobil Corp.','equity','US'),
  -- One record of a pair alone, on either side: nothing to merge, so it stays.
  ('ec8c643b-6466-44fd-aeae-6747fd8f2fe9','ONEOK Inc','equity','US'),
  ('27c1b0f3-bbcc-41c0-bd73-c813880a1573','Rhinebeck Bancorp','equity','US'),
  ('00000000-0000-0000-0000-000012258001','HOLCIM AG NEW','equity','CH'),
  ('00000000-0000-0000-0000-000012258002','Holcim AG','equity','CH'),
  ('00000000-0000-0000-0000-000012258003','CALIDA HOLDING AG','equity','CH');
insert into market.security_provider_symbol (security_id, provider_code, symbol) values
  ('19cdbd1e-3ee7-4fb8-90ba-d95fae2264cd','yfinance','XOM'),
  ('00000000-0000-0000-0000-000012258001','yfinance','HOLNE.SW'), ('00000000-0000-0000-0000-000012258002','yfinance','HOLN.SW'),
  ('00000000-0000-0000-0000-000012258003','yfinance','CALNE.SW');
insert into market.security_identifier (kind_code, value, security_id, source_code) values
  ('ticker','XOM','6b666f03-93a9-4bee-9e2b-3a896ab788ab','openfigi'),
  ('share_class_figi','BBGT8HOLNE01','00000000-0000-0000-0000-000012258001','openfigi'),
  ('share_class_figi','BBGT8HOLN001','00000000-0000-0000-0000-000012258002','openfigi'),
  ('share_class_figi','BBG02117MRS4','00000000-0000-0000-0000-000012258003','openfigi');
insert into market.security_statement (security_id, statement, period_ending, period_type, data, source_code)
values ('6b666f03-93a9-4bee-9e2b-3a896ab788ab','income','2024-12-31','annual','{"total_revenue": 1}','yfinance');
insert into market.venue_listing (figi, composite_figi, share_class_figi, exch_code, ticker, name, country_iso2, provider_symbol, security_type) values
  ('BBGT8LINE001','BBGT8LINE001','BBGT8HOLNE01','SW','HOLNE','HOLCIM AG NEW','CH','HOLNE.SW','Common Stock'),
  ('BBGT8LINE002','BBGT8LINE002','BBGT8HOLN001','SW','HOLN','HOLCIM AG-REG','CH','HOLN.SW','Common Stock'),
  ('BBG02117MRD0','BBG02117MRD0','BBG02117MRS4','SW','CALNE','CALIDA HOLDING AG','CH','CALNE.SW','Common Stock'),
  ('BBG000BN2MD1','BBG000BN2MD1','BBG001S6L8J2','SW','CALN','CALIDA HOLDING-REG','CH','CALN.SW','Common Stock');

\i stack/supabase/migrations/20261225180000_six_reorganised_companies_are_one_record_each.sql

do $$
declare got text;
begin
  select string_agg(coalesce(p.symbol, s.name), ', ' order by coalesce(p.symbol, s.name)) into got
    from market.security s left join market.security_provider_symbol p using (security_id)
   where s.security_id in ('19cdbd1e-3ee7-4fb8-90ba-d95fae2264cd','6b666f03-93a9-4bee-9e2b-3a896ab788ab','ec8c643b-6466-44fd-aeae-6747fd8f2fe9','27c1b0f3-bbcc-41c0-bd73-c813880a1573')
      or s.security_id::text like '%1225800_' or p.symbol = 'CALN.SW';
  if got is distinct from 'CALN.SW, HOLN.SW, ONEOK Inc, Rhinebeck Bancorp, XOM' then raise exception 'held after the migration: %', got; end if;
  if (select count(*) from market.security_statement where security_id = '19cdbd1e-3ee7-4fb8-90ba-d95fae2264cd') <> 1 then
    raise exception 'the merged record''s statement was lost';
  end if;
  if (select reason from market.security_merge where dropped_id = '6b666f03-93a9-4bee-9e2b-3a896ab788ab') is distinct from 'same_symbol' then
    raise exception 'the merge is not on record';
  end if;
  if not exists (select 1 from market.security_identifier i join market.security_provider_symbol p using (security_id)
                  where i.kind_code = 'share_class_figi' and i.value = 'BBG001S6L8J2' and p.symbol = 'CALN.SW') then
    raise exception 'Calida is not held under its own share class';
  end if;
  raise notice 'ok  a reorganised company is merged by hand';
end $$;

rollback;
