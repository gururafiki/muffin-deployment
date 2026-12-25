-- A Swiss second trading line is not a company: it is never promoted, never offered for tracking, and the
-- thirteen taken for companies are gone while the companies stay. Migration 20261225160100.
--
--   ZABN / ZABNE    a company and its second line, named like a company (`-NEW`)
--   ZNOV / ZNOVEE   a second line of a second line's name
--   ZCAT / ZCATE    two companies whose names share four letters: not a second line
--   ZUBE            ends in E and no `ZUB` trades: a company

\set ON_ERROR_STOP on

begin;

insert into market.countries (iso2, name, flag, drillable) values ('CH', 'Switzerland', 'CH', true) on conflict (iso2) do nothing;
insert into market.exchange (exch_code, country_iso2, suffix, preference, enabled, promotion_tier, promotion_enabled)
values ('SW', 'CH', '.SW', 1, true, 1, true) on conflict (exch_code) do update set promotion_enabled = true, promotion_tier = 1;
insert into market.security_type (code, name) values ('equity','Equity') on conflict do nothing;
insert into market.identifier_kind (code, name) values ('share_class_figi','Share class'),('figi','FIGI') on conflict do nothing;
insert into market.data_source (code, name, priority) values ('openfigi','OpenFIGI',50),('yfinance','yfinance',100) on conflict (code) do nothing;
insert into market.venue_listing (figi, composite_figi, share_class_figi, exch_code, ticker, name, security_type, country_iso2, provider_symbol) values
  ('BBGT2L01','BBGT2L01','T2LCLS01','SW','ZABN','ZABB LTD-REG','Common Stock','CH','ZABN.SW'),
  ('BBGT2L02','BBGT2L02','T2LCLS02','SW','ZABNE','ZABB LTD-NEW','Common Stock','CH','ZABNE.SW'),
  ('BBGT2L03','BBGT2L03','T2LCLS03','SW','ZNOV','ZNOVARTIS AG','Common Stock','CH','ZNOV.SW'),
  ('BBGT2L04','BBGT2L04','T2LCLS04','SW','ZNOVEE','ZNOVARTIS AG-2ND LINE','Common Stock','CH','ZNOVEE.SW'),
  ('BBGT2L05','BBGT2L05','T2LCLS05','SW','ZCAT','CATERPILLAR INC','Common Stock','CH','ZCAT.SW'),
  ('BBGT2L06','BBGT2L06','T2LCLS06','SW','ZCATE','CATENA AB','Common Stock','CH','ZCATE.SW'),
  ('BBGT2L07','BBGT2L07','T2LCLS07','SW','ZUBE','ZUBER AG','Common Stock','CH','ZUBE.SW'),
  -- The real pair the migration deletes one of, and one whose company we do not hold.
  ('BBGT2L08','BBGT2L08','T2LCLS08','SW','ABBN','T2 ABB LTD-REG','Common Stock','CH','ABBN.SW'),
  ('BBGT2L09','BBGT2L09','T2LCLS09','SW','ABBNE','T2 ABB LTD-BUY BACK','Common Stock','CH','ABBNE.SW'),
  ('BBGT2L10','BBGT2L10','T2LCLS10','SW','UBSG','T2 UBS GROUP AG-REG','Common Stock','CH','UBSG.SW'),
  ('BBGT2L11','BBGT2L11','T2LCLS11','SW','UBSGE','T2 UBS GROUP N 2 LINIE','Common Stock','CH','UBSGE.SW');

do $$
declare got text;
begin
  select string_agg(ticker, ',' order by ticker) into got from market.second_line where figi like 'BBGT2L0_' and ticker like 'Z%';
  if got is distinct from 'ZABNE,ZNOVEE' then raise exception 'second lines: %, expected ZABNE,ZNOVEE', got; end if;
  select string_agg(ticker, ',' order by ticker) into got from market.promotion_candidate where figi like 'BBGT2L0_' and ticker like 'Z%';
  if got is distinct from 'ZABN,ZCAT,ZCATE,ZNOV,ZUBE' then raise exception 'promoted next: %, expected ZABN,ZCAT,ZCATE,ZNOV,ZUBE', got; end if;
  select string_agg(ticker, ',' order by ticker) into got from market.untracked_listing where figi like 'BBGT2L0_' and ticker like 'Z%';
  if got is distinct from 'ZABN,ZCAT,ZCATE,ZNOV,ZUBE' then raise exception 'offered for tracking: %, expected ZABN,ZCAT,ZCATE,ZNOV,ZUBE', got; end if;
end $$;

insert into market.security (security_id, name, security_type_code) values
  ('00000000-0000-0000-0000-000012250041','T2 ABB','equity'), ('00000000-0000-0000-0000-000012250042','T2 ABB buyback','equity'),
  ('00000000-0000-0000-0000-000012250043','T2 UBS buyback, company not held','equity')
on conflict (security_id) do nothing;
insert into market.security_identifier (kind_code, value, security_id, source_code) values
  ('share_class_figi','T2LCLS08','00000000-0000-0000-0000-000012250041','openfigi'), ('share_class_figi','T2LCLS09','00000000-0000-0000-0000-000012250042','openfigi'),
  ('share_class_figi','T2LCLS11','00000000-0000-0000-0000-000012250043','openfigi');
insert into market.security_provider_symbol (security_id, provider_code, symbol) values
  ('00000000-0000-0000-0000-000012250041','yfinance','ABBN.SW'), ('00000000-0000-0000-0000-000012250042','yfinance','ABBNE.SW'),
  ('00000000-0000-0000-0000-000012250043','yfinance','UBSGE.SW');
insert into market.earnings_calendar (symbol, security_id, report_date, source_code) values
  ('ABBN.SW','00000000-0000-0000-0000-000012250041','2027-01-28','yfinance'), ('ABBNE.SW','00000000-0000-0000-0000-000012250042','2027-01-28','yfinance');

\i stack/supabase/migrations/20261225160100_a_buyback_line_is_not_a_company.sql

do $$
declare got text;
begin
  select string_agg(right(security_id::text, 2), ',' order by security_id) into got from market.security
   where security_id::text like '00000000-0000-0000-0000-00001225004_';
  if got is distinct from '41,43' then
    raise exception 'left: %, expected 41,43: the company stays, its line goes, and a line whose company is not held is kept', got;
  end if;
  select string_agg(symbol, ',' order by symbol) into got from market.earnings_calendar where symbol in ('ABBN.SW', 'ABBNE.SW');
  if got is distinct from 'ABBN.SW' then
    raise exception 'the company lost its own earnings date, or the line kept one';
  end if;
  raise notice 'ok  a buyback line is not a company';
end $$;

rollback;
