-- Magyar Telekom is priced on the line Yahoo quotes today and Richter keeps the one with a history;
-- a company that already holds a symbol keeps it (migration 20261225150100).

\set ON_ERROR_STOP on

begin;

insert into market.security_type (code, name) values ('equity','Equity') on conflict do nothing;
insert into market.identifier_kind (code, name) values ('isin','ISIN') on conflict do nothing;
insert into market.data_source (code, name, priority) values
  ('test','Test fixture',1), ('yfinance','Yahoo Finance',100) on conflict (code) do nothing;
insert into market.security (security_id, name, security_type_code) values
  ('00000000-0000-0000-0000-000012250021','T1225 Magyar Telekom','equity'),
  ('00000000-0000-0000-0000-000012250022','T1225 Richter','equity')
on conflict (security_id) do nothing;
insert into market.security_identifier (kind_code, value, security_id, source_code) values
  ('isin','HU0000073507','00000000-0000-0000-0000-000012250021','test'),
  ('isin','HU0000123096','00000000-0000-0000-0000-000012250022','test')
on conflict do nothing;

\i stack/supabase/migrations/20261225150100_two_budapest_lines_yahoo_renamed_are_named_here.sql

do $$
declare got text;
begin
  select string_agg(symbol, ',' order by security_id) into got from market.symbol_security
   where security_id::text like '00000000-0000-0000-0000-00001225002%';
  if got is distinct from 'MTEL.BD,RGEDF' then
    raise exception 'named %, expected MTEL.BD,RGEDF', got;
  end if;
end $$;

-- A company that holds another symbol by the time this runs keeps it.
update market.security_provider_symbol set symbol = 'HELD.BD'
 where security_id = '00000000-0000-0000-0000-000012250021';

\i stack/supabase/migrations/20261225150100_two_budapest_lines_yahoo_renamed_are_named_here.sql

do $$
declare got text;
begin
  select symbol into got from market.security_provider_symbol
   where security_id = '00000000-0000-0000-0000-000012250021' and provider_code = 'yfinance';
  if got is distinct from 'HELD.BD' then
    raise exception 'a held symbol was replaced: %', got;
  end if;
  raise notice 'ok  two Budapest lines are named by hand, and a held symbol is kept';
end $$;

rollback;
