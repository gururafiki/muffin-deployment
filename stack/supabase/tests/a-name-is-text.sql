-- Stored names lose their XML escapes, one level only, and nothing else changes. Migration 20261225190000.

\set ON_ERROR_STOP on

begin;

insert into market.security_type (code, name) values ('equity','Equity') on conflict do nothing;
insert into market.data_source (code, name, priority) values ('sec-form345','Form 345',210) on conflict (code) do nothing;
insert into market.issuer (issuer_id, name) values ('00000000-0000-0000-0000-000012259101','T9 Floor &amp; Decor');
insert into market.security (security_id, name, security_type_code) values
  ('00000000-0000-0000-0000-000012259001','T9 Floor &amp; Decor','equity'),
  ('00000000-0000-0000-0000-000012259002','T9 R&D; Plain','equity'),
  ('00000000-0000-0000-0000-000012259003','T9 Twice &amp;lt; Escaped','equity');
insert into market.insider_trade (trade_key, security_id, owner_name, owner_title, security_type, source_code) values
  ('t9-1','00000000-0000-0000-0000-000012259001','A. Owner','President &amp; CEO', null,'sec-form345'),
  ('t9-2','00000000-0000-0000-0000-000012259001','B. Owner', null, null,'sec-form345'),
  ('t9-3','00000000-0000-0000-0000-000012259001', null, 'EVP &amp; CFO', 'Common','sec-form345');

\i stack/supabase/migrations/20261225190000_a_name_is_text.sql

do $$
declare got text;
begin
  select string_agg(name, ' | ' order by security_id) into got from market.security where security_id::text like '%1225900_';
  if got is distinct from 'T9 Floor & Decor | T9 R&D; Plain | T9 Twice &lt; Escaped' then raise exception 'names: %', got; end if;
  if (select name from market.issuer where issuer_id = '00000000-0000-0000-0000-000012259101') <> 'T9 Floor & Decor' then
    raise exception 'the issuer keeps its escape';
  end if;
  select string_agg(coalesce(owner_name, '-') || ':' || coalesce(owner_title, '-'), ' | ' order by trade_key) into got from market.insider_trade where trade_key like 't9-%';
  if got is distinct from 'A. Owner:President & CEO | B. Owner:- | -:EVP & CFO' then raise exception 'titles: %', got; end if;
  raise notice 'ok  a name is text';
end $$;

rollback;
