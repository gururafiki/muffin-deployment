-- A FOURTH QUARTER IS ITS QUARTERS' OWN SOURCE'S YEAR LESS THE OTHER THREE, whoever's year is served.
--
-- Z1: a Korean filing's year is served (revenue 1,000), and the quarters are Yahoo's (200, 250, 300),
-- whose own year says 1,010. Right: a fourth quarter of 260 and a trailing year of 1,010.
--   Its earnings per share: Yahoo stated 100 for the year before a ten-for-one split, so 10 on today's
--   shares, and the quarters are 2, 2.5 and 3. Right: 2.5.
--   Its capital spending: the year stated as a payment of 1,000 by a source whose sign is -1, the
--   quarters stored negative. Right: -250.
-- Z2: the same, but Yahoo stated no year. Right: no fourth quarter.
--
-- The candidate rules disagree:
--   - only the served year (the old rule): none of the three;
--   - the served year with any source's quarters: revenue 250, and Z2 gains one;
--   - the year as stated, before the split: 92.5 a share; without the sign: 1,750 of spending.

\set ON_ERROR_STOP on

begin;

insert into market.security_type (code, name) values ('equity','Equity') on conflict do nothing;
insert into market.data_source (code, name, priority) values
  ('yfinance','yfinance',100), ('dart','DART',250) on conflict (code) do nothing;
insert into market.currency (code, name) values ('KRW','Won') on conflict (code) do nothing;
insert into market.countries (iso2, name, flag, drillable) values ('ZV','Ttmland','ZV',false)
  on conflict (iso2) do nothing;
insert into market.security (security_id, name, security_type_code, country_iso2) values
  ('00000000-0000-0000-0000-000000039001', 'Z1 A filed year beside Yahoo''s quarters', 'equity', 'ZV'),
  ('00000000-0000-0000-0000-000000039002', 'Z2 No year of Yahoo''s', 'equity', 'ZV');

insert into market.security_corporate_action (security_id, ex_date, kind, value, source_code, observed_symbol)
values ('00000000-0000-0000-0000-000000039001', date '2026-05-01', 'split', 10, 'yfinance', 'Z1');

insert into market.security_statement
  (security_id, statement, period_ending, period_type, currency, data, source_code, as_of) values
  ('00000000-0000-0000-0000-000000039001','income',date '2025-12-31','annual','KRW',
   '{"total_revenue": 1010, "diluted_earnings_per_share": 100}','yfinance', timestamptz '2026-03-01'),
  ('00000000-0000-0000-0000-000000039001','cash',date '2025-12-31','annual','KRW',
   '{"capital_expenditure": 1000}','sec-xbrl', timestamptz '2026-03-01');

insert into market.security_metric
  (security_id, metric_code, period_type, as_of, value, currency_code, source_code)
select s.id, m.code, m.pt, m.d, m.v, 'KRW', m.src
  from (values ('00000000-0000-0000-0000-000000039001'::uuid), ('00000000-0000-0000-0000-000000039002')) s(id),
       (values ('revenue','annual',date '2025-12-31',1000,'dart'),
               ('revenue','quarter',date '2025-03-31',200,'yfinance'),
               ('revenue','quarter',date '2025-06-30',250,'yfinance'),
               ('revenue','quarter',date '2025-09-30',300,'yfinance'),
               ('eps_diluted','annual',date '2025-12-31',9,'dart'),
               ('eps_diluted','quarter',date '2025-03-31',2,'yfinance'),
               ('eps_diluted','quarter',date '2025-06-30',2.5,'yfinance'),
               ('eps_diluted','quarter',date '2025-09-30',3,'yfinance'),
               ('capital_expenditure','annual',date '2025-12-31',-990,'dart'),
               ('capital_expenditure','quarter',date '2025-03-31',-200,'sec-xbrl'),
               ('capital_expenditure','quarter',date '2025-06-30',-250,'sec-xbrl'),
               ('capital_expenditure','quarter',date '2025-09-30',-300,'sec-xbrl')) m(code, pt, d, v, src);

do $$
declare v text;
begin
  perform market.derive_ttm('00000000-0000-0000-0000-000000039001');
  perform market.derive_ttm('00000000-0000-0000-0000-000000039002');

  select string_agg(coalesce(metric_code, '?') || ' ' || period_type || ' ' || trim_scale(value), ', '
                    order by metric_code, period_type) into v
    from market.security_metric
   where security_id = '00000000-0000-0000-0000-000000039001' and as_of = date '2025-12-31'
     and period_type in ('quarter', 'ttm');
  if v is distinct from 'capital_expenditure quarter -250, capital_expenditure ttm -1000, '
                     || 'eps_diluted quarter 2.5, eps_diluted ttm 10, revenue quarter 260, revenue ttm 1010' then
    raise exception 'Z1 at the year end holds [%]: a fourth quarter must be its own source''s year less its quarters', v;
  end if;

  if exists (select 1 from market.security_metric
              where security_id = '00000000-0000-0000-0000-000000039002'
                and (source_code = 'derived-q4' or period_type = 'ttm')) then
    raise exception 'Z2 gained a fourth quarter from a filed year and Yahoo''s quarters';
  end if;

  if (select value from market.security_metric
       where security_id = '00000000-0000-0000-0000-000000039001' and metric_code = 'revenue'
         and period_type = 'annual') <> 1000 then
    raise exception 'the year served changed';
  end if;
end $$;

\echo 'ok: a fourth quarter is its quarters own source s year less the other three'

rollback;
