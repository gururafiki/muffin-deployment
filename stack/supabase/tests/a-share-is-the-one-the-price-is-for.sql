-- A SHARE IS THE ONE THE PRICE IS FOR, AND A COUNT IS A NUMBER OF SHARES (migration 20261227230000).
--
-- Nine companies, so that the rules disagree:
--   1  a receipt for five shares: the filing is per share, Yahoo per receipt, and the receipt has
--      changed once (a "split" of 5 in 2020) and paid a 4% stock dividend in 2021
--   2  a steady ratio of a quarter, where Yahoo's statements count four times too many, but for the last
--      year, which it has put right
--   3  a receipt for eight whose company split its shares eight for one in 2017 and the receipt did not
--   4  a count stated in millions
--   5  two periods of three at a ratio of two: not steady, so nothing is learned
--   6  steady at two, and nobody states how many units are priced: nothing is learned
--   7  its shares were split two for one after its last report: Yahoo has restated, the filings have not
--   8  its filings count one of its two share classes, and earnings per share agree one for one
--   9  a count in thousands with no earnings per share beside it

\set ON_ERROR_STOP on

begin;

insert into market.security_type (code, name) values ('equity','Equity') on conflict do nothing;
insert into market.currency (code, name) values ('USD','US Dollar') on conflict do nothing;
create temporary table co (n integer, id uuid, name text, units numeric) on commit drop;
insert into co select n, ('00000000-0000-0000-0000-00000002300' || n)::uuid, 'T230 ' || name, units
  from (values (1, 'Receipt', 1000), (2, 'Yahoo Off', 403), (3, 'Split Beneath', 2500), (4, 'Millions', 700000000),
               (5, 'Unsteady', 100), (6, 'Unpriced', null), (7, 'Split Since', 200),
               (8, 'One Class', 2000), (9, 'Thousands', 4000000)) x (n, name, units);
insert into market.security (security_id, name, security_type_code) select id, name, 'equity' from co;
insert into market.security_fundamentals (security_id, source_code, raw)
  select id, 'yfinance', jsonb_build_object('defaultKeyStatistics', jsonb_build_object('impliedSharesOutstanding', units))
    from co;
insert into market.security_corporate_action (security_id, ex_date, kind, value, source_code, observed_symbol) values
  ('00000000-0000-0000-0000-000000023001', '2020-11-17', 'split', 5, 'yfinance', 'T230'),
  ('00000000-0000-0000-0000-000000023001', '2021-03-01', 'split', 1.04, 'yfinance', 'T230'),
  ('00000000-0000-0000-0000-000000023007', '2023-06-01', 'split', 2, 'yfinance', 'T230');

create function pg_temp.filed(n integer, y integer, eps numeric, shares numeric, stated date default null) returns void language sql as $$
  insert into market.security_statement (security_id, statement, period_ending, period_type, source_code, currency, data, as_of, share_basis)
  select id, 'income', make_date(y, 12, 31), 'annual', 'sec-xbrl', 'USD',
         jsonb_build_object('eps_diluted', eps, 'shares_diluted', shares,
                            'net_income', eps * shares * case when shares < 1000 and co.n = 4 then 1000000 else 1 end),
         now(), coalesce($5, make_date(y + 1, 2, 20)) from co where co.n = $1 $$;
create function pg_temp.yahoo(n integer, y integer, eps numeric, shares numeric) returns void language sql as $$
  insert into market.security_statement (security_id, statement, period_ending, period_type, source_code, currency, data, as_of)
  select id, 'income', make_date(y, 12, 31), 'annual', 'yfinance', 'USD',
         jsonb_build_object('diluted_earnings_per_share', eps, 'weighted_average_diluted_shares_outstanding', shares,
                            'net_income', eps * shares), now() from co where co.n = $1 $$;

-- 1. Filed per share since 2019; Yahoo's three last years and one it alone has.
select pg_temp.filed(1, y, e, 5000) from (values (2019, 1.04), (2021, 2.0), (2022, 3.0), (2023, 4.0)) v (y, e);
select pg_temp.yahoo(1, y, e, 1000) from (values (2021, 10.0), (2022, 15.0), (2023, 20.0), (2024, 25.0)) v (y, e);
-- 2.
select pg_temp.filed(2, y, 2.0, 400) from generate_series(2021, 2023) y;
select pg_temp.yahoo(2, y, 0.5, 1600) from generate_series(2021, 2023) y;
select pg_temp.filed(2, 2024, 2.0, 400), pg_temp.yahoo(2, 2024, 2.0, 404), pg_temp.yahoo(2, 2025, 2.5, 404);
-- 3. The count jumps eightfold between 2016 and 2017.
select pg_temp.filed(3, 2016, 16.0, 2400), pg_temp.filed(3, 2017, 2.5, 19500), pg_temp.filed(3, 2021, 3.0, 20000),
       pg_temp.filed(3, 2022, 3.5, 20000), pg_temp.filed(3, 2023, 4.0, 20000);
select pg_temp.yahoo(3, y, e, 2500) from (values (2021, 24.0), (2022, 28.0), (2023, 32.0)) v (y, e);
-- 4.
select pg_temp.filed(4, y, 11.0, 716.4) from generate_series(2021, 2023) y;
select pg_temp.yahoo(4, y, 11.0, 716400000) from generate_series(2021, 2023) y;
-- 5.
select pg_temp.filed(5, y, 2.0, case when y = 2021 then 100 else 200 end) from generate_series(2021, 2023) y;
select pg_temp.yahoo(5, y, case when y = 2021 then 2.0 else 4.0 end, 100) from generate_series(2021, 2023) y;
-- 6.
select pg_temp.filed(6, y, 2.0, 200) from generate_series(2020, 2023) y;
select pg_temp.yahoo(6, y, 4.0, 100) from generate_series(2020, 2023) y;
-- 7.
select pg_temp.filed(7, y, 4.0, 100) from generate_series(2020, 2022) y;
select pg_temp.yahoo(7, y, 2.0, 200) from generate_series(2020, 2022) y;
-- 8.
select pg_temp.filed(8, y, 2.0, 1000), pg_temp.yahoo(8, y, 1.9, 2000) from generate_series(2021, 2023) y;
-- 9.
select pg_temp.filed(9, y, 2.0, 4000), pg_temp.yahoo(9, y, 2.0, 4000000) from generate_series(2021, 2023) y;
update market.security_statement set data = data - 'eps_diluted'
 where source_code = 'sec-xbrl' and security_id = (select id from co where n = 9);

create function pg_temp.served(n integer) returns text language sql as $$
  select string_agg(to_char(m.as_of, 'YYYY') || ' ' || trim_scale(m.value) , ', ' order by m.metric_code, m.as_of)
    from market.security_metric m join co on co.id = m.security_id
   where co.n = $1 and m.metric_code in ('eps_diluted', 'shares_diluted') and m.period_type = 'annual' $$;

do $$
declare got text;
begin
  perform market.derive_security_metrics();

  select string_agg(co.n || ' ' || u.source_code || ' ' || trim_scale(u.shares_per_unit) || coalesce(' from ' || u.applies_from, ''), ', '
                    order by co.n, u.source_code) into got
    from market.security_share_unit u join co on co.id = u.security_id where u.source_code in ('sec-xbrl', 'yfinance');
  if got is distinct from '1 sec-xbrl 5, 3 sec-xbrl 8 from 2017-12-31' then
    raise exception 'the units learned: %', got;
  end if;

  -- 2019 is stated before the 4% dividend (1.04 / 1.04 = 1 a share) and the receipt's change is no split of it.
  if pg_temp.served(1) is distinct from '2019 5, 2021 10, 2022 15, 2023 20, 2024 25, 2019 1040, 2021 1000, 2022 1000, 2023 1000, 2024 1000' then
    raise exception 'a receipt''s figures: %', pg_temp.served(1);
  end if;
  if pg_temp.served(2) is distinct from '2021 2, 2022 2, 2023 2, 2024 2, 2025 2.5, 2021 400, 2022 400, 2023 400, 2024 400, 2025 404' then
    raise exception 'the filing counts the shares we price: %', pg_temp.served(2);
  end if;
  if pg_temp.served(3) is distinct from '2016 16, 2017 20, 2021 24, 2022 28, 2023 32, 2016 2400, 2017 2438, 2021 2500, 2022 2500, 2023 2500' then
    raise exception 'before its shares were split a receipt stood for one: %', pg_temp.served(3);
  end if;
  if pg_temp.served(4) is distinct from '2021 11, 2022 11, 2023 11, 2021 716400000, 2022 716400000, 2023 716400000' then
    raise exception 'a count stated in millions: %', pg_temp.served(4);
  end if;
  if pg_temp.served(5) is distinct from '2021 2, 2022 2, 2023 2, 2021 100, 2022 200, 2023 200' then
    raise exception 'no steady ratio, no unit: %', pg_temp.served(5);
  end if;
  if pg_temp.served(6) not like '2020 2,%' then
    raise exception 'nothing says which side is off: %', pg_temp.served(6);
  end if;

  if pg_temp.served(7) is distinct from '2020 2, 2021 2, 2022 2, 2020 200, 2021 200, 2022 200' then
    raise exception 'a split counted once, as a split: %', pg_temp.served(7);
  end if;

  if pg_temp.served(8) is distinct from '2021 2, 2022 2, 2023 2, 2021 1000, 2022 1000, 2023 1000' then
    raise exception 'one share class of two is no receipt: %', pg_temp.served(8);
  end if;

  -- A UNIT LEARNED LATER RE-DERIVES WHAT WAS HELD: the count of priced units arrives.
  update market.security_fundamentals set raw = '{"defaultKeyStatistics": {"sharesOutstanding": 100}}'
   where security_id = (select id from co where n = 6);
  update market.security_statement set share_basis = share_basis + 1
   where security_id = (select id from co where n = 6) and source_code = 'sec-xbrl' and period_ending = '2023-12-31';
  perform market.derive_security_metrics();
  if exists (select 1 from market.security_statement st join co on co.id = st.security_id where co.n <> 6 and st.derived_at is null) then
    raise exception 'another company was re-queued';
  end if;
  perform market.derive_security_metrics();
  if pg_temp.served(6) is distinct from '2020 4, 2021 4, 2022 4, 2023 4, 2020 100, 2021 100, 2022 100, 2023 100' then
    raise exception 'every year follows the unit once learned: %', pg_temp.served(6);
  end if;
  if exists (select 1 from market.security_statement st join co on co.id = st.security_id where st.derived_at is null) then
    raise exception 'the queue does not empty';
  end if;

  -- AND IT GOES when both sides agree at one for one.
  update market.security_statement st set data = data || '{"diluted_earnings_per_share": 2.0, "weighted_average_diluted_shares_outstanding": 200}'
   where security_id = (select id from co where n = 6) and source_code = 'yfinance';
  perform market.derive_security_metrics();
  perform market.derive_security_metrics();
  if exists (select 1 from market.security_share_unit u join co on co.id = u.security_id where co.n = 6)
     or pg_temp.served(6) is distinct from '2020 2, 2021 2, 2022 2, 2023 2, 2020 200, 2021 200, 2022 200, 2023 200' then
    raise exception 'a unit the figures no longer show: %', pg_temp.served(6);
  end if;
  raise notice 'ok  a share is the one the price is for';
end $$;

rollback;
