-- A company with no line at home is priced where it trades: the venues to try, in one order the
-- worker can read and cannot rewrite. Migration 20261225150000.
--
-- WHY. Airbus was priced on a US over-the-counter line because it is Dutch and trades in Paris, and
-- every Chinese bank's Hong Kong share because China's venues are Shanghai and Shenzhen. The rule is
-- muffin-ingest's (`symbology.pick_line_abroad`); this asserts the table it reads.

\set ON_ERROR_STOP on

begin;

-- 1. Every venue of the list is one the model knows, with a suffix Yahoo prices, and the order has
--    no ties: two venues at one place would let the planner choose.
do $$
declare n int; bad text;
begin
  select count(*) into n from market.abroad_venue;
  if exists (select 1 from market.exchange where exch_code = 'HK') and n < 2 then
    raise exception 'only % venues abroad: the list did not load', n;
  end if;
  select string_agg(a.exch_code, ', ') into bad
    from market.abroad_venue a join market.exchange e using (exch_code)
   where e.suffix = '' or e.country_iso2 = 'US';
  if bad is not null then
    raise exception 'a US line is chosen by its exchange, not from this list: %', bad;
  end if;
  begin
    insert into market.abroad_venue (exch_code, preference, reason)
    select e.exch_code, (select min(preference) from market.abroad_venue), 'fixture'
      from market.exchange e
     where e.suffix <> '' and not exists (select 1 from market.abroad_venue a where a.exch_code = e.exch_code)
     limit 1;
    if found then raise exception 'two venues share one place in the order'; end if;
  exception when unique_violation then null;
  end;
end $$;

-- 2. A venue's own copies of foreign lines are refused, and real companies' tickers are not. Each
--    pair is one OpenFIGI names: Swissquote and Plus500 in London, Fresenius and Campari in Milan.
do $$
declare r record;
begin
  for r in
    select * from (values ('LN', '0QLD', true), ('LN', 'PLUS', false), ('LN', 'CCH', false),
                          ('IM', '1FRE', true), ('IM', 'CPR', false)) v(exch, ticker, copy)
     where exists (select 1 from market.abroad_venue a where a.exch_code = v.exch)
  loop
    if coalesce(r.ticker ~ (select foreign_lines from market.abroad_venue where exch_code = r.exch),
                false) is distinct from r.copy then
      raise exception '% on % is %taken for the venue''s copy of a foreign line',
        r.ticker, r.exch, case when r.copy then 'not ' else '' end;
    end if;
  end loop;
end $$;

-- 3. Prague, Budapest, Iceland and Bucharest are swept, wherever their country is known, and what
--    they are priced in is a currency.
do $$
declare bad text;
begin
  select string_agg(v.exch, ', ') into bad
    from (values ('CP', 'CZ', '.PR'), ('HB', 'HU', '.BD'), ('IR', 'IS', '.IC'), ('RO', 'RO', '.RO'))
         v(exch, country, suffix)
    join market.countries c on c.iso2 = v.country
    left join market.exchange e on e.exch_code = v.exch and e.country_iso2 = v.country
                               and e.suffix = v.suffix and e.enabled
   where e.exch_code is null
      or not exists (select 1 from market.directory_query q where q.files_under = v.exch);
  if bad is not null then raise exception 'not a venue the directory sweeps: %', bad; end if;
  if (select count(*) from market.currency where code in ('ISK', 'RON')) <> 2 then
    raise exception 'the krona or the leu is not a currency: its bars would carry no label';
  end if;
end $$;

-- 4. The worker reads the list and cannot rewrite it; the app can read it.
do $$
begin
  if not has_table_privilege('ingest_rw', 'market.abroad_venue', 'SELECT')
     or not has_table_privilege('anon', 'market.abroad_venue', 'SELECT') then
    raise exception 'the worker or the app cannot read market.abroad_venue';
  end if;
  if has_table_privilege('ingest_rw', 'market.abroad_venue', 'INSERT')
     or has_table_privilege('ingest_rw', 'market.abroad_venue', 'UPDATE')
     or has_table_privilege('ingest_rw', 'market.abroad_venue', 'DELETE') then
    raise exception 'ingest_rw can rewrite the venues it is instructed by';
  end if;
  raise notice 'ok  a company with no line at home is priced on a known venue, in one order';
end $$;

rollback;
