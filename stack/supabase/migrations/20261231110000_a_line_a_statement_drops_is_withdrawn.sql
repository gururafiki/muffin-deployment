-- A LINE A STATEMENT DROPS TAKES ITS SERVED FIGURE WITH IT.
--
-- `derive_metrics_page` inserts and updates the lines a statement states. Nothing took back a line that a
-- re-read of the same statement no longer states, so its figure stayed served under that source, and no
-- other source's could replace it, being of a lower rank. Measured 2026-12-31: 1,437 statements serve 2,214
-- figures they do not state. The SEC reader refuses a bank's fees as its revenue since 27 December, and the
-- fees are still served. The accounts read from Japanese, Korean and Indian reports would do this
-- routinely: a name Yahoo's newer years refute for a company is dropped from every year at once.
--
-- `security_statement_retract` already does this for a statement that goes as a whole. This does it for a
-- line, when the statement is written: the figure goes, with the free cash flow and total debt worked out
-- from it, and the other sources' statements of that day are asked again, so one of them takes its place.
--
-- WHAT WAS LEFT BEHIND BEFORE TODAY IS NOT ALL STALE, so the page must not sweep it. Read by name on
-- 2027-01-02, 1,278 of the 2,214 are stated by nobody else, and most of those are right: 897 belong to 52
-- companies that changed their registration, where the new one's few lines had hidden the earlier one's
-- until muffin-ingest#349 put the two together. So nothing is lost by this migration: the repair at the end
-- replaces a figure only where another source's statement states it.
-- Guard: `tests/a-line-a-statement-drops-is-withdrawn.sql`.

create or replace function market.security_statement_line_dropped()
 returns trigger
 language plpgsql
as $function$
declare
  v_old    jsonb := market.lines_to_read(old.source_code, old.statement, old.data);
  v_new    jsonb := market.lines_to_read(new.source_code, new.statement, new.data);
  v_period text  := case when lower(coalesce(new.period_type, 'annual')) in ('fy', 'annual') then 'annual'
                         when lower(new.period_type) like 'q%' then 'quarter'
                         else lower(new.period_type) end;
  v_gone   text[];
begin
  with gone as (
    delete from market.security_metric m
     using market.metric_source_field f
     where f.source_code = new.source_code
       and f.statement   = new.statement
       and jsonb_typeof(v_old -> f.field) = 'number'
       and jsonb_typeof(v_new -> f.field) is distinct from 'number'
       and m.security_id = new.security_id
       and m.source_code = new.source_code
       and m.metric_code = f.metric_code
       and m.period_type = v_period
       and m.as_of       = new.period_ending
    returning m.metric_code
  )
  select array_agg(metric_code) into v_gone from gone;
  if v_gone is null then
    return null;
  end if;

  delete from market.security_metric m
   where m.security_id = new.security_id
     and m.source_code = 'derived'
     and m.period_type = v_period
     and m.as_of       = new.period_ending
     and ((m.metric_code = 'free_cash_flow' and v_gone && array['operating_cash_flow', 'capital_expenditure'])
       or (m.metric_code = 'total_debt'     and v_gone && array['long_term_debt', 'short_term_debt']));

  update market.security_statement st
     set derived_at = null
   where st.security_id   = new.security_id
     and st.period_ending = new.period_ending
     and case when lower(coalesce(st.period_type, 'annual')) in ('fy', 'annual') then 'annual'
              when lower(st.period_type) like 'q%' then 'quarter'
              else lower(st.period_type) end = v_period
     and st.derived_at is not null;

  delete from market.ttm_derivation t where t.security_id = new.security_id;
  return null;
end;
$function$;

drop trigger if exists security_statement_line_dropped on market.security_statement;
create trigger security_statement_line_dropped
  after update on market.security_statement
  for each row when (old.data is distinct from new.data)
  execute function market.security_statement_line_dropped();

-- THE REPAIR: a figure its own statement does not state, where another source's statement of that day
-- does. The figure goes and the day's statements are asked again. A sixty-fourth of the companies at a
-- time, each side read once: asked figure by figure, it took 18 minutes.
-- NOT WHERE ONLY THE RETIRED EDGE FUNCTION'S ROWS (`sec`) STATE IT. They give Booking and Dick's twice their
-- profit, and a right figure would have made room for those.
do $repair$
declare
  v_low   uuid;
  v_high  uuid;
  v_rows  integer;
  v_total integer := 0;
begin
  for i in 0..63 loop
    v_low  := (lpad(to_hex(i * 4), 2, '0') || '000000-0000-0000-0000-000000000000')::uuid;
    v_high := (lpad(to_hex(i * 4 + 3), 2, '0') || 'ffffff-ffff-ffff-ffff-ffffffffffff')::uuid;
    execute format($q$
      with st as materialized (
        select st.security_id, st.source_code, st.statement, st.period_ending,
               market.lines_to_read(st.source_code, st.statement, st.data) as lines,
               case when lower(coalesce(st.period_type, 'annual')) in ('fy', 'annual') then 'annual'
                    when lower(st.period_type) like 'q%%' then 'quarter'
                    else lower(st.period_type) end as metric_period
          from market.security_statement st
         where st.security_id between %1$L and %2$L),
      served as materialized (
        select m.security_id, m.metric_code, m.period_type, m.as_of, m.source_code, f.statement, f.field
          from market.security_metric m
          join market.metric_source_field f using (metric_code, source_code)
         where m.security_id between %1$L and %2$L),
      unstated as materialized (
        select s.*
          from st
          join served s
            on s.security_id = st.security_id and s.source_code = st.source_code
           and s.statement = st.statement and s.as_of = st.period_ending and s.period_type = st.metric_period
         where jsonb_typeof(st.lines -> s.field) is distinct from 'number'),
      elsewhere as materialized (
        select distinct u.security_id, u.metric_code, u.period_type, u.as_of, u.source_code
          from unstated u
          join st o
            on o.security_id = u.security_id and o.period_ending = u.as_of
           and o.metric_period = u.period_type and o.source_code not in (u.source_code, 'sec')
          join market.metric_source_field g
            on g.source_code = o.source_code and g.statement = o.statement and g.metric_code = u.metric_code
         where jsonb_typeof(o.lines -> g.field) = 'number'),
      gone as (
        delete from market.security_metric m
         using elsewhere e
         where m.security_id = e.security_id and m.metric_code = e.metric_code
           and m.period_type = e.period_type and m.as_of = e.as_of and m.source_code = e.source_code
        returning m.security_id, m.period_type, m.as_of),
      asked_again as (
        update market.security_statement t
           set derived_at = null
          from (select distinct security_id, period_type, as_of from gone) g
         where t.security_id = g.security_id and t.period_ending = g.as_of
           and case when lower(coalesce(t.period_type, 'annual')) in ('fy', 'annual') then 'annual'
                    when lower(t.period_type) like 'q%%' then 'quarter'
                    else lower(t.period_type) end = g.period_type
        returning t.security_id),
      again as (
        delete from market.ttm_derivation t where t.security_id in (select security_id from asked_again))
      select count(*) from gone
    $q$, v_low, v_high) into v_rows;
    v_total := v_total + v_rows;
  end loop;
  raise notice 'figures another source states and their own statement does not: % replaced', v_total;
end $repair$;
