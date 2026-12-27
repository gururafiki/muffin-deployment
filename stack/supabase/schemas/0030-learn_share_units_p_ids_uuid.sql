CREATE OR REPLACE FUNCTION market.learn_share_units(p_ids uuid[])
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'market', 'pg_catalog'
AS $function$
declare
  v_changed uuid[];
begin
  with stated as materialized (
    select st.security_id, st.source_code, st.period_type, st.period_ending, st.currency,
           coalesce(market.stated(st.data, f.shares_diluted), market.stated(st.data, f.shares_basic)) as shares,
           market.stated(st.data, f.net_income) as net_income,
           coalesce(market.stated(st.data, f.eps_diluted), market.stated(st.data, f.eps_basic)) as eps
      from market.security_statement st
      join market.share_fields() f on f.source_code = st.source_code
     where st.security_id = any (p_ids) and st.statement = 'income'
       and (st.source_code = 'yfinance' or (st.source_code = 'sec-xbrl'
            -- Every year, for the jump of 4; quarters only where Yahoo has any, which is five years back.
            and (st.period_type = 'annual' or st.period_ending > current_date - 2000)))
  ), figures as materialized (
    select t.*, coalesce(t.counted_shares, abs(t.net_income / t.eps)) as counted
      from (select s.*, market.counted_shares(s.shares, s.net_income, s.eps) as counted_shares from stated s) t
  ), last_split as (
    select a.security_id, max(a.ex_date) as ex_date
      from market.security_corporate_action a
     where a.security_id = any (p_ids) and a.kind = 'split' and a.ex_date <= current_date
       and (a.value >= 1.5 or a.value <= 0.67)
     group by 1
  ), pairs as materialized (
    select s.security_id, s.period_ending, s.counted as filed, y.counted as yahoo,
           case when s.currency = y.currency and s.eps * y.eps > 0 and least(abs(s.eps), abs(y.eps)) >= 0.05
                then y.eps / s.eps end as by_earnings,
           case when s.counted_shares > 0 and y.counted_shares > 0 then s.counted_shares / y.counted_shares
                when s.currency = y.currency and s.eps * y.eps > 0 and least(abs(s.eps), abs(y.eps)) >= 0.05
                then y.eps / s.eps end as ratio
      from figures s
      join figures y on y.security_id = s.security_id and y.period_type = s.period_type
                    and y.source_code = 'yfinance' and abs(y.period_ending - s.period_ending) <= 10
      left join last_split l on l.security_id = s.security_id
     where s.source_code = 'sec-xbrl' and s.period_ending > coalesce(l.ex_date, '-infinity')
  ), middle as (
    select security_id, percentile_disc(0.5) within group (order by ratio) as ratio, count(ratio) as periods,
           percentile_disc(0.5) within group (order by by_earnings) as by_earnings
      from pairs group by 1
  ), steady as (
    -- EARNINGS THAT AGREE ONE FOR ONE OUTWEIGH THE COUNTS: Bradesco's filing counts one class of its shares.
    select m.security_id, case when m.by_earnings between 0.85 and 1.15 then 1 else m.ratio end as ratio, c.agreed
      from middle m
      cross join lateral (select count(*)::integer as agreed from pairs p
                           where p.security_id = m.security_id and abs(p.ratio / m.ratio - 1) <= 0.03) c
     where c.agreed >= 3 and c.agreed >= 0.75 * m.periods
  ), judged as (
    -- `receipt`: the filing's count is the one that is not of the line we price, by Yahoo's count of it.
    select s.security_id, s.agreed, u.unit,
           abs(ln(n.yahoo / q.units)) <= 0.5 and abs(ln(n.yahoo / q.units)) < abs(ln(n.filed / q.units)) as receipt
      from steady s
      left join lateral (
        select v.q as unit from (values (round(s.ratio)), (1 / nullif(round(1 / s.ratio), 0)), (1.5), (2 / 3.0)) v (q)
         where (v.q >= 1.5 or (v.q > 0 and v.q <= 0.67)) and abs(v.q / s.ratio - 1) <= 0.03
           -- That is how a count is stated, not what a share is (Vale, in thousands).
           and v.q not in (1000, 1000000, 0.001, 0.000001)
         order by abs(v.q / s.ratio - 1) limit 1) u on true
      left join lateral (
        select p.filed, p.yahoo from pairs p
         where p.security_id = s.security_id and p.filed > 0 and p.yahoo > 0
           -- A period that shows the ratio: Yahoo had put Digital Realty's last quarter right.
           and abs(p.ratio / s.ratio - 1) <= 0.03
         order by p.period_ending desc limit 1) n on true
      left join lateral (
        select coalesce(nullif(k.v ->> 'impliedSharesOutstanding', ''), nullif(k.v ->> 'sharesOutstanding', ''))::numeric as units
          from (select f.raw -> 'defaultKeyStatistics' as v from market.security_fundamentals f
                 where f.security_id = s.security_id and f.source_code = 'yfinance') k
         where coalesce(nullif(k.v ->> 'impliedSharesOutstanding', ''), nullif(k.v ->> 'sharesOutstanding', ''))::numeric > 0) q on true
  ), own_split as (
    -- The company split its shares by the unit and the receipt stayed: the yearly count jumps by it.
    select j.security_id, max(c.period_ending) as since
      from judged j
      join (select f.security_id, f.period_ending, f.counted,
                   lag(f.counted) over (partition by f.security_id order by f.period_ending) as before
              from figures f where f.source_code = 'sec-xbrl' and f.period_type = 'annual' and f.counted > 0) c
        on c.security_id = j.security_id and c.counted / c.before between j.unit * 0.8 and j.unit * 1.25
     where j.receipt and (j.unit >= 3 or j.unit <= 0.34)
     group by 1
  ), units as (
    select j.security_id, d.code as source_code, round(j.unit, 10) as shares_per_unit, o.since as applies_from, j.agreed
      from judged j
      join market.data_source d on d.code in ('sec', 'sec-xbrl', 'sec-xbrl-ytd')
      left join own_split o on o.security_id = j.security_id
     where j.receipt and j.unit is not null
  ), gone as (
    -- Only where the figures say so: a company whose periods cannot be compared keeps what it had.
    delete from market.security_share_unit u using judged j
     where u.security_id = j.security_id
       and (j.unit is null or j.receipt is not null)
       and not exists (select 1 from units n where n.security_id = u.security_id and n.source_code = u.source_code)
    returning u.security_id
  ), kept as (
    insert into market.security_share_unit as u (security_id, source_code, shares_per_unit, applies_from, periods)
    select security_id, source_code, shares_per_unit, applies_from, agreed from units
    on conflict (security_id, source_code) do update
      set shares_per_unit = excluded.shares_per_unit, applies_from = excluded.applies_from,
          periods = excluded.periods, measured_at = now()
      where (u.shares_per_unit, u.applies_from) is distinct from (excluded.shares_per_unit, excluded.applies_from)
    returning u.security_id
  )
  select array(select security_id from gone union select security_id from kept) into v_changed;

  update market.security_statement st set derived_at = null
   where st.security_id = any (v_changed) and st.statement = 'income' and st.derived_at is not null;
  return cardinality(v_changed);
end;
$function$;
