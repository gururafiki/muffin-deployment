-- A COMPANY MOVES TO ITS US LINE ONLY WHEN THAT LINE IS ITS OWN (migration 20261225120000).

\set ON_ERROR_STOP on

begin;

insert into market.security_type (code, name) values ('equity','Equity') on conflict do nothing;
insert into market.identifier_kind (code, name) values ('ticker','Ticker') on conflict do nothing;
insert into market.data_source (code, name, priority) values ('test','Test fixture',1) on conflict (code) do nothing;
insert into market.security (security_id, name, security_type_code) values
  ('00000000-0000-0000-0000-000012250011','T1225 Own ticker','equity'),
  ('00000000-0000-0000-0000-000012250012','T1225 Another ticker','equity'),
  ('00000000-0000-0000-0000-000012250013','T1225 Taken','equity'),
  ('00000000-0000-0000-0000-000012250014','T1225 Holder','equity')
on conflict (security_id) do nothing;
insert into market.security_provider_symbol (security_id, provider_code, symbol) values
  ('00000000-0000-0000-0000-000012250011','yfinance','AEX.SW'),
  ('00000000-0000-0000-0000-000012250012','yfinance','GRMN.SW'),
  ('00000000-0000-0000-0000-000012250013','yfinance','Q23.SW'),
  ('00000000-0000-0000-0000-000012250014','yfinance','BG')
on conflict do nothing;
insert into market.security_identifier (kind_code, value, security_id, source_code) values
  ('ticker','CB','00000000-0000-0000-0000-000012250011','test'),
  ('ticker','ZZGRMN','00000000-0000-0000-0000-000012250012','test'),
  ('ticker','BG','00000000-0000-0000-0000-000012250013','test')
on conflict do nothing;

\i stack/supabase/migrations/20261225120000_ten_companies_are_priced_where_they_trade.sql

do $$
declare got text;
begin
  select string_agg(symbol, ',' order by security_id) into got from market.security_provider_symbol
   where security_id::text like '00000000-0000-0000-0000-00001225001%';
  if got is distinct from 'CB,GRMN.SW,Q23.SW,BG' then
    raise exception 'priced as %, expected CB,GRMN.SW,Q23.SW,BG: only a company''s own free ticker', got;
  end if;
  select symbol into got from market.symbol_security where security_id = '00000000-0000-0000-0000-000012250011';
  if got is distinct from 'CB' then
    raise exception 'shown as %, not the symbol it is priced under', got;
  end if;
  raise notice 'ok  a company moves to its own US line';
end $$;

rollback;

\echo 'ok: priced where they trade'
