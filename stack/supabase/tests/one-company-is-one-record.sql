-- One company is one record: a second record of a share class is merged into the first, and nothing
-- about the company is lost. Migration 20261225170000.
--
--   KQ  a Korean company added from the directory (`.KQ`, which the promotion probe saw priced), and
--       the record a fund filing made of it, asked as `.KS`: MORE bars, a newer holding, the ISIN
--   HON one New York company under two ISINs: the same symbol on both, more statements on the first,
--       a newer filing and a better calendar on the second
--   TO  a Canadian company: one record prices Toronto (named by OpenFIGI as the home line), the other
--       a New York line with a longer history
--   BD  a bond carrying the same share class as an equity: not a company held twice

\set ON_ERROR_STOP on

begin;

insert into market.countries (iso2, name, flag, drillable) values ('ZQ', 'Mergeland', 'ZQ', false), ('US', 'United States', 'US', true)
on conflict (iso2) do nothing;
insert into market.security_type (code, name) values ('equity','Equity'),('bond','Bond'),('fund','Fund') on conflict do nothing;
insert into market.identifier_kind (code, name) values
  ('ticker','Ticker'),('isin','ISIN'),('figi','FIGI'),('share_class_figi','Share class') on conflict do nothing;
insert into market.data_source (code, name, priority) values
  ('openfigi','OpenFIGI',50),('yfinance','yfinance',100),('sec-nport','N-PORT',200),
  ('sec-xbrl','SEC facts',275),('sec-form4','Form 4',210) on conflict (code) do nothing;
insert into market.exchange (exch_code, country_iso2, suffix, preference, enabled) values ('T7Q','ZQ','.ZQ',1,true)
on conflict (exch_code) do nothing;

insert into market.security (security_id, name, security_type_code, country_iso2, first_seen_at) values
  ('00000000-0000-0000-0000-000012257001','T7 VISION CO LTD','equity','ZQ', now() - interval '9 days'),
  ('00000000-0000-0000-0000-000012257002','T7 Vision Co Ltd','equity','ZQ', now()),
  ('00000000-0000-0000-0000-000012257003','T7 Honey Inc.','equity','US', now() - interval '9 days'),
  ('00000000-0000-0000-0000-000012257004','T7 Honey International','equity','US', now()),
  ('00000000-0000-0000-0000-000012257005','T7 Mines','equity','ZQ', now()),
  ('00000000-0000-0000-0000-000012257006','T7 Mines','equity','ZQ', now() - interval '9 days'),
  ('00000000-0000-0000-0000-000012257007','T7 Bond','bond','ZQ', now()),
  ('00000000-0000-0000-0000-000012257008','T7 Equity','equity','ZQ', now()),
  ('00000000-0000-0000-0000-000012257099','T7 Fund','fund','US', now());

insert into market.security_provider_symbol (security_id, provider_code, symbol) values
  ('00000000-0000-0000-0000-000012257001','yfinance','T7V.KQ'), ('00000000-0000-0000-0000-000012257002','yfinance','T7V.KS'),
  ('00000000-0000-0000-0000-000012257003','yfinance','T7HON'),
  ('00000000-0000-0000-0000-000012257005','yfinance','T7M.TO');
insert into market.security_identifier (kind_code, value, security_id, source_code) values
  ('share_class_figi','BBGT7SHARE01','00000000-0000-0000-0000-000012257001','openfigi'),
  ('figi','BBGT7COMP001','00000000-0000-0000-0000-000012257001','openfigi'),
  ('isin','ZQ0001225702','00000000-0000-0000-0000-000012257002','sec-nport'),
  ('share_class_figi','BBGT7SHARE03','00000000-0000-0000-0000-000012257003','openfigi'),
  ('isin','US0001225703','00000000-0000-0000-0000-000012257003','sec-nport'),
  ('isin','US0001225704','00000000-0000-0000-0000-000012257004','sec-nport'),
  ('ticker','T7HON','00000000-0000-0000-0000-000012257004','openfigi'),
  ('share_class_figi','BBGT7SHARE05','00000000-0000-0000-0000-000012257006','openfigi'),
  ('ticker','T7TGB','00000000-0000-0000-0000-000012257006','openfigi'),
  ('isin','ZQ0001225705','00000000-0000-0000-0000-000012257005','sec-nport'),
  ('isin','ZQ0001225706','00000000-0000-0000-0000-000012257006','sec-nport'),
  ('share_class_figi','BBGT7SHARE07','00000000-0000-0000-0000-000012257008','openfigi');
insert into market.identifier_probe (security_id, scheme, provider, value, outcome) values
  ('00000000-0000-0000-0000-000012257002','share_class_figi','openfigi','BBGT7SHARE01','hit'),
  ('00000000-0000-0000-0000-000012257002','symbol','openfigi','T7V.KS','hit'),
  ('00000000-0000-0000-0000-000012257004','share_class_figi','openfigi','BBGT7SHARE03','hit'),
  ('00000000-0000-0000-0000-000012257005','share_class_figi','openfigi','BBGT7SHARE05','hit'),
  ('00000000-0000-0000-0000-000012257006','symbol','openfigi','T7M.TO','hit'),
  ('00000000-0000-0000-0000-000012257007','share_class_figi','openfigi','BBGT7SHARE07','hit');
insert into market.venue_listing (figi, composite_figi, share_class_figi, exch_code, ticker, name, country_iso2, provider_symbol)
values ('BBGT7LINE001','BBGT7COMP001','BBGT7SHARE01','T7Q','T7V','T7 VISION CO LTD','ZQ','T7V.KS');
insert into market.promotion_probe (figi, outcome, symbol, source_code, observed_at)
values ('BBGT7LINE001','priced','T7V.KQ','yfinance', now());

insert into market.price_bar (security_id, trade_date, close, source_code)
select '00000000-0000-0000-0000-000012257001'::uuid, d::date, 10, 'yfinance' from generate_series(date '2026-01-05', date '2026-01-06', '1 day') d
union all select '00000000-0000-0000-0000-000012257002'::uuid, d::date, 99, 'yfinance' from generate_series(date '2026-01-02', date '2026-01-06', '1 day') d
union all select '00000000-0000-0000-0000-000012257003'::uuid, d::date, 10, 'yfinance' from generate_series(date '2026-01-05', date '2026-01-06', '1 day') d
union all select '00000000-0000-0000-0000-000012257004'::uuid, d::date, 99, 'yfinance' from generate_series(date '2026-01-04', date '2026-01-06', '1 day') d
union all select '00000000-0000-0000-0000-000012257005'::uuid, d::date, 10, 'yfinance' from generate_series(date '2026-01-06', date '2026-01-06', '1 day') d
union all select '00000000-0000-0000-0000-000012257006'::uuid, d::date, 99, 'yfinance' from generate_series(date '2026-01-01', date '2026-01-06', '1 day') d;

insert into market.security_statement (security_id, statement, period_ending, period_type, data, source_code, derived_at) values
  ('00000000-0000-0000-0000-000012257001','income','2024-12-31','annual','{"total_revenue": 100}','yfinance', now()),
  ('00000000-0000-0000-0000-000012257002','income','2024-12-31','annual','{"total_revenue": 999}','yfinance', now()),
  ('00000000-0000-0000-0000-000012257002','income','2023-12-31','annual','{"total_revenue": 90}','yfinance', now()),
  ('00000000-0000-0000-0000-000012257003','income','2024-12-31','annual','{"total_revenue": 7}','yfinance', now()),
  ('00000000-0000-0000-0000-000012257003','income','2023-12-31','annual','{"total_revenue": 6}','yfinance', now());

-- The second Honey record holds SEC's calendar, whose year ends in September.
insert into market.fiscal_calendar (security_id, regime, source_code, year_end_month, year_end_day, is_52_53_week, first_year_end, change_kind) values
  ('00000000-0000-0000-0000-000012257003', 1, 'yfinance', 12, 31, false, '2023-12-31', 'initial'),
  ('00000000-0000-0000-0000-000012257004', 1, 'sec-xbrl', 9, 30, false, '2023-09-30', 'initial');
insert into market.fiscal_period (security_id, regime, fiscal_year, fiscal_period, period_start, period_end, is_canonical, is_observed, source_code) values
  ('00000000-0000-0000-0000-000012257003', 1, 2024, 'FY', '2024-01-01', '2024-12-31', true, true, 'yfinance'),
  ('00000000-0000-0000-0000-000012257004', 1, 2024, 'FY', '2023-10-01', '2024-09-30', true, true, 'sec-xbrl');

-- One fund held both Vision records on the first date and only the new one since.
insert into market.fund_holding (fund_id, security_id, as_of, weight, market_value, source_code) values
  ('00000000-0000-0000-0000-000012257099','00000000-0000-0000-0000-000012257001','2026-06-30', 1.0, 10, 'sec-nport'),
  ('00000000-0000-0000-0000-000012257099','00000000-0000-0000-0000-000012257002','2026-06-30', 0.5, 5, 'sec-nport'),
  ('00000000-0000-0000-0000-000012257099','00000000-0000-0000-0000-000012257002','2026-09-30', 2.0, 20, 'sec-nport'),
  ('00000000-0000-0000-0000-000012257099','00000000-0000-0000-0000-000012257003','2026-06-30', 3.0, 30, 'sec-nport'),
  ('00000000-0000-0000-0000-000012257099','00000000-0000-0000-0000-000012257004','2026-09-30', 4.0, 40, 'sec-nport');

insert into market.insider_trade (trade_key, security_id, transaction_date, owner_name, direction, shares, source_code, accession_number, line_key, is_derivative) values
  (encode(sha256('00000000-0000-0000-0000-000012257003|0000000012-26-000001|nd:1'), 'hex'), '00000000-0000-0000-0000-000012257003', '2026-08-01', 'A. Owner', 'Disposition', 5, 'sec-form4', '0000000012-26-000001', 'nd:1', false),
  (encode(sha256('00000000-0000-0000-0000-000012257004|0000000012-26-000001|nd:1'), 'hex'), '00000000-0000-0000-0000-000012257004', '2026-08-01', 'A. Owner', 'Disposition', 5, 'sec-form4', '0000000012-26-000001', 'nd:1', false),
  (encode(sha256('00000000-0000-0000-0000-000012257004|0000000012-26-000002|nd:1'), 'hex'), '00000000-0000-0000-0000-000012257004', '2026-08-02', 'A. Owner', 'Disposition', 6, 'sec-form4', '0000000012-26-000002', 'nd:1', false);

refresh materialized view market.symbol_security;

-- EVERY TABLE THAT NAMES A COMPANY HAS A RULE, so none is left to the delete's cascade by accident,
-- and no rule's keys can leave two rows for one unique key.
do $$
declare got text;
begin
  with named as (
    select c.relname from pg_constraint k join pg_class c on c.oid = k.conrelid
     where k.confrelid = 'market.security'::regclass and k.contype = 'f' and k.conparentid = 0 and not c.relispartition
    union select unnest(array['identifier_probe', 'fiscal_period'])
  ), ruled as (select table_name from market.security_merge_rules())
  select string_agg(coalesce(n.relname, r.table_name), ', ') into got
    from named n full join ruled r on r.table_name = n.relname
   where n.relname is null or r.table_name is null;
  if got is not null then
    raise exception 'tables a merge has no rule for, or a rule for no table: %', got;
  end if;
  select string_agg(r.table_name, ', ') into got
    from market.security_merge_rules() r
    join pg_index x on x.indrelid = ('market.' || r.table_name)::regclass and x.indisunique
   where r.treatment in ('union', 'line') and x.indpred is null
     and exists (select 1 from pg_attribute a where a.attrelid = x.indrelid and a.attnum = any (x.indkey) and a.attname = 'security_id')
     and exists (select 1 from unnest(r.keys) key
                  where not exists (select 1 from pg_attribute a where a.attrelid = x.indrelid
                                      and a.attnum = any (x.indkey) and a.attname = key));
  if got is not null then raise exception 'rules whose keys are not in the unique key: %', got; end if;
end $$;

-- WHO SURVIVES.
do $$
declare got text;
begin
  select string_agg(right(kept_id::text, 2) || '<' || right(dropped_id::text, 2) || ':' || chosen_by, ', ' order by kept_id)
    into got from market.duplicate_security where kept_id::text like '%1225700_';
  if got is distinct from '01<02:priced by the promotion probe, 03<04:more statements, 05<06:the home line' then
    raise exception 'survivors: %', got;
  end if;
end $$;

-- THE WORKER MERGES WHAT THE VIEW NAMES, one at a time when told so, and cannot name a pair itself.
do $$
declare v jsonb;
begin
  if has_function_privilege('ingest_rw', 'market.merge_security(uuid, uuid, text)', 'execute')
     or has_function_privilege('anon', 'market.merge_duplicate_securities(integer)', 'execute')
     or not has_function_privilege('ingest_rw', 'market.merge_duplicate_securities(integer)', 'execute') then
    raise exception 'the merge is granted to the wrong roles';
  end if;
  v := market.merge_duplicate_securities(0);
  if (v ->> 'found')::int <> 3 or jsonb_array_length(v -> 'merged') <> 0 then raise exception 'a limit of none merged %', v; end if;
  v := market.merge_duplicate_securities(1);
  if jsonb_array_length(v -> 'merged') <> 1 then raise exception 'a limit of one merged %', v; end if;
  v := market.merge_duplicate_securities(10);
  if jsonb_array_length(v -> 'merged') <> 2 then raise exception 'the rest: %', v; end if;
  if (select count(*) from market.duplicate_security where kept_id::text like '%1225700_') <> 0 then raise exception 'a pair is left'; end if;
end $$;

do $$
declare got text;
begin
  select string_agg(right(security_id::text, 2) || ' ' || name, ', ' order by security_id) into got
    from market.security where security_id::text like '%1225700_';
  if got is distinct from '01 T7 Vision Co Ltd, 03 T7 Honey International, 05 T7 Mines, 07 T7 Bond, 08 T7 Equity' then
    raise exception 'records left: %', got;
  end if;

  -- The Korean company: its own line's bars, both years' revenue, its own figure where both had one.
  select string_agg(close::int::text, ',') into got from market.price_bar where security_id::text like '%12257001';
  if got is distinct from '10,10' then raise exception 'bars of another line were mixed in: %', got; end if;
  select string_agg(data ->> 'total_revenue', ',' order by period_ending) into got from market.security_statement where security_id::text like '%12257001';
  if got is distinct from '90,100' then raise exception 'statements: %, expected 90,100', got; end if;
  select string_agg(as_of || '=' || weight::numeric(4,1), ',' order by as_of) into got from market.fund_holding where security_id::text like '%12257001';
  if got is distinct from '2026-06-30=1.5,2026-09-30=2.0' then raise exception 'holdings: %', got; end if;
  if (select symbol from market.security_symbol where security_id::text like '%12257001') <> 'T7V.KQ' then raise exception 'the survivor changed its line'; end if;
  select (other_line ->> 'price_bar') || ' ' || (already_held ->> 'security_statement') into got from market.security_merge where dropped_id::text like '%12257002';
  if got is distinct from '5 1' then raise exception 'what was not carried over is not on record: %', got; end if;

  -- Honey: the same line, so the missing day joins; the newest filing's ISIN is current.
  select string_agg(close::int::text, ',' order by trade_date) into got from market.price_bar where security_id::text like '%12257003';
  if got is distinct from '99,10,10' then raise exception 'one line''s bars did not join: %', got; end if;
  select string_agg(kind_code || '=' || value, ',' order by kind_code, value) into got from market.security_identifier
   where security_id::text like '%12257003' and kind_code like '%isin';
  if got is distinct from 'former_isin=US0001225703,isin=US0001225704' then raise exception 'ISINs: %', got; end if;
  if (select count(*) from market.security_current where security_id::text like '%12257003') <> 1 then
    raise exception 'one company is served as several rows';
  end if;
  select string_agg(accession_number || (trade_key = encode(sha256(convert_to(security_id || '|' || accession_number || '|' || line_key, 'UTF8')), 'hex'))::text, ',' order by accession_number)
    into got from market.insider_trade where security_id::text like '%12257003';
  if got is distinct from '0000000012-26-000001true,0000000012-26-000002true' then raise exception 'insider trades: %', got; end if;
  select string_agg(source_code || ':' || year_end_month, ',') into got from market.fiscal_calendar where security_id::text like '%12257003';
  if got is distinct from 'sec-xbrl:9' then raise exception 'calendar: %', got; end if;
  if (select count(*) from market.fiscal_period where security_id::text like '%1225700_') <> 1 then raise exception 'a calendar''s periods were lost or doubled'; end if;
  if exists (select 1 from market.security_statement where security_id::text like '%1225700_' and derived_at is not null) then
    raise exception 'the joined statements were not queued to be derived again';
  end if;

  -- No fund filing says which of the Canadian company's ISINs is newer, so the survivor's stays.
  select string_agg(kind_code || '=' || value, ',' order by kind_code) into got from market.security_identifier
   where security_id::text like '%12257005' and kind_code like '%isin';
  if got is distinct from 'former_isin=ZQ0001225706,isin=ZQ0001225705' then raise exception 'the survivor''s ISIN: %', got; end if;

  -- The Canadian company keeps Toronto's line and gains its US ticker, which still opens its page.
  if (select symbol from market.security_symbol where security_id::text like '%12257005') <> 'T7M.TO' then raise exception 'Toronto lost its line'; end if;
  select string_agg(symbol || '>' || current_symbol, ',' order by symbol) into got from market.symbol_alias where symbol like 'T7%';
  if got is distinct from 'T7TGB>T7M.TO,T7V.KS>T7V.KQ' then raise exception 'old symbols: %', got; end if;
end $$;

-- A line of a class already held is not tracked again, and a class tracked by hand is stored.
insert into market.venue_listing (figi, composite_figi, share_class_figi, exch_code, ticker, name, country_iso2, provider_symbol) values
  ('BBGT7LINE011','BBGT7COMP011','BBGT7SHARE01','T7Q','T7VX','T7 Vision','ZQ','T7VX.ZQ'),
  ('BBGT7LINE012','BBGT7COMP012','BBGT7SHARE12','T7Q','T7NEW','T7 New','ZQ','T7NEW.ZQ');
do $$
declare got text;
begin
  perform set_config('request.jwt.claims', '{"role":"service_role","app_metadata":{"role":"admin"}}', true);
  got := (market.promote_listing('BBGT7LINE011')) ->> 'reason';
  if got is distinct from 'already tracked' then raise exception 'a held company was tracked again: %', got; end if;
  perform market.promote_listing('BBGT7LINE012');
  if not exists (select 1 from market.security_identifier where kind_code = 'share_class_figi' and value = 'BBGT7SHARE12') then
    raise exception 'a company tracked by hand has no share class, so its second record would never be seen';
  end if;
  raise notice 'ok  one company is one record';
end $$;

rollback;
