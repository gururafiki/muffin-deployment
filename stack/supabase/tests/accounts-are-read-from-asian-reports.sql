-- JAPAN'S, KOREA'S AND INDIA'S ACCOUNTS: the control rows hold together, a filed year is served over
-- Yahoo's line by line and in the metric's own sign, and a year closing on the 20th is one year.
--
-- A1 (Korea): the filing states revenue 1,000 and spending of 300 on plant for 2024 and 2020; Yahoo
--   states 1,010, spending of -310 and buybacks of -5 for 2024. Right: revenue 1,000 and spending -300
--   from the filing in both years, Yahoo's buybacks beside them, and a free cash flow of 200 (500 - 300).
--   - the payment's sign lost: +300 of spending;
--   - Yahoo kept where it speaks: 1,010.
-- A2 (Japan): the report closes the year on 20 March 2025 and Yahoo dates it 31 March, as the calendar
--   does. Right: both are fiscal 2025, and the app reads one year, the report's.
--   A quarter eleven days off its period's end is still not that quarter.

\set ON_ERROR_STOP on

begin;

do $$
declare bad text;
begin
  select string_agg(source_code || ' ' || metric_code, ', ') into bad from (
    select source_code, metric_code from market.accounts_line
    except select source_code, metric_code from market.metric_source_field) x;
  if bad is not null then raise exception 'lines read and never served: %', bad; end if;
  select string_agg(f.source_code || ' ' || f.metric_code, ', ') into bad
    from market.metric_source_field f join market.accounts_reader r using (source_code)
   where not exists (select 1 from market.accounts_line l
                      where l.source_code = f.source_code and l.metric_code = f.metric_code);
  if bad is not null then raise exception 'lines served and never read: %', bad; end if;
  if (select count(*) from market.accounts_reader) <> 3 then
    raise exception 'three regulators'' accounts are read'; end if;
  select string_agg(a.source_code || ' ' || a.metric_code, ', ') into bad
    from market.accounts_line a cross join unnest(a.needs || a.adds) n
    join market.accounts_line b
      on b.source_code = a.source_code and b.metric_code = a.metric_code and b.priority <> a.priority
     and b.needs || b.adds || b.less = a.needs || a.adds || a.less;
  if bad is not null then raise exception 'a way is written twice: %', bad; end if;
  if has_table_privilege('ingest_rw', 'market.accounts_line', 'insert')
     or has_table_privilege('ingest_rw', 'market.accounts_reader', 'update')
     or not has_table_privilege('ingest_rw', 'market.accounts_line', 'select')
     or not has_table_privilege('ingest_rw', 'market.accounts_reader', 'select') then
    raise exception 'the worker must read its vocabulary and version and write neither';
  end if;
end $$;

insert into market.security_type (code, name) values ('equity','Equity') on conflict do nothing;
insert into market.currency (code, name) values ('KRW','Won'), ('JPY','Yen') on conflict (code) do nothing;
insert into market.countries (iso2, name, flag, drillable) values ('ZX','Accountsland','ZX',false)
  on conflict (iso2) do nothing;
insert into market.security (security_id, name, security_type_code, country_iso2) values
  ('00000000-0000-0000-0000-000000041001', 'A1 A Korean filer', 'equity', 'ZX'),
  ('00000000-0000-0000-0000-000000041002', 'A2 Closes on the 20th', 'equity', 'ZX');
insert into market.security_statement
  (security_id, statement, period_ending, period_type, currency, data, source_code) values
  ('00000000-0000-0000-0000-000000041001','income',date '2024-12-31','annual','KRW','{"revenue": 1000}','dart'),
  ('00000000-0000-0000-0000-000000041001','cash',date '2024-12-31','annual','KRW',
   '{"operating_cash_flow": 500, "capital_expenditure": 300}','dart'),
  ('00000000-0000-0000-0000-000000041001','income',date '2020-12-31','annual','KRW','{"revenue": 700}','dart'),
  ('00000000-0000-0000-0000-000000041001','income',date '2024-12-31','annual','KRW','{"total_revenue": 1010}','yfinance'),
  ('00000000-0000-0000-0000-000000041001','cash',date '2024-12-31','annual','KRW',
   '{"capital_expenditure": -310, "repurchase_of_capital_stock": -5}','yfinance'),
  ('00000000-0000-0000-0000-000000041002','income',date '2025-03-20','annual','JPY','{"revenue": 90}','edinet'),
  ('00000000-0000-0000-0000-000000041002','income',date '2025-03-31','annual','JPY','{"total_revenue": 91}','yfinance'),
  ('00000000-0000-0000-0000-000000041002','income',date '2025-03-20','quarter','JPY','{"revenue": 20}','edinet');
insert into market.fiscal_calendar (security_id, regime, source_code, year_end_month, year_end_day,
                                    is_52_53_week, first_year_end, change_kind)
values ('00000000-0000-0000-0000-000000041002', 1, 'yfinance', 3, 31, false, date '2025-03-31', 'observed');
insert into market.fiscal_period (security_id, regime, source_code, fiscal_year, fiscal_period, period_start,
                                  period_end, is_canonical, is_observed)
values ('00000000-0000-0000-0000-000000041002', 1, 'yfinance', 2025, 'FY', date '2024-04-01', date '2025-03-31', true, true),
       ('00000000-0000-0000-0000-000000041002', 1, 'yfinance', 2025, 'Q4', date '2025-01-01', date '2025-03-31', true, true);

do $$
declare v text;
begin
  perform market.label_fiscal_periods(array['00000000-0000-0000-0000-000000041002'::uuid]);
  select string_agg(source_code || ' ' || period_type || ' ' || coalesce(fiscal_year || fiscal_period, '-'), ', '
                    order by source_code, period_type) into v
    from market.security_statement where security_id = '00000000-0000-0000-0000-000000041002';
  if v is distinct from 'edinet annual 2025FY, edinet quarter -, yfinance annual 2025FY' then
    raise exception 'A2 is labelled [%]: the year closing on the 20th is the year Yahoo dates by the 31st', v;
  end if;

  perform market.derive_security_metrics(1000);
  select string_agg(extract(year from as_of) || ' ' || metric_code || ' ' || trim_scale(value) || ' ' || source_code,
                    ', ' order by as_of, metric_code) into v
    from market.security_metric where security_id = '00000000-0000-0000-0000-000000041001';
  if v is distinct from '2020 revenue 700 dart, 2024 buyback -5 yfinance, 2024 capital_expenditure -300 dart, '
                     || '2024 free_cash_flow 200 derived, 2024 operating_cash_flow 500 dart, 2024 revenue 1000 dart' then
    raise exception 'A1 is served [%]', v;
  end if;
end $$;

\echo 'ok: accounts are read from Asian reports'

rollback;
