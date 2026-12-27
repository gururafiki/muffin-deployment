CREATE OR REPLACE FUNCTION market.derive_security_metrics(p_limit integer DEFAULT NULL::integer)
 RETURNS integer
 LANGUAGE plpgsql
AS $function$
declare
  v_written integer := 0;
  v_error   text;
  company   record;
begin
  -- The page, chosen by an INDEXED predicate. `derived_at is null` is served by
  -- `security_statement_underived_idx`; the NOT EXISTS this replaces had to be evaluated per row.
  create temporary table _src on commit drop as
  select st.security_id, st.statement, st.period_ending,
         -- AN UNKNOWN CURRENCY IS WITHHELD, NOT A REASON TO STOP. `security_metric.currency_code`
         -- references `market.currency`, so one statement labelled with a code that table lacks
         -- failed the whole page, and every page after it, for every security.
         (select c.code from market.currency c where c.code = st.currency) as currency,
         st.source_code,
         coalesce(st.period_type, 'annual') as period_type,
         case when lower(coalesce(st.period_type, 'annual')) in ('fy', 'annual') then 'annual'
              when lower(st.period_type) like 'q%' then 'quarter'
              else lower(st.period_type) end as metric_period_type,
         st.fiscal_year,
         st.fiscal_period,
         st.as_of,
         coalesce(st.share_basis, st.as_of::date) as share_basis,
         1::numeric as share_factor,
         -- What the share count should come to: a count stated in thousands is a thousand times off it.
         market.stated(st.data, n.net_income) as net_income,
         coalesce(market.stated(st.data, n.eps_diluted), market.stated(st.data, n.eps_basic)) as eps,
         market.lines_to_read(st.source_code, st.statement, st.data) as data
    from market.security_statement st
    left join market.share_fields() n on n.source_code = st.source_code and st.statement = 'income'
   where st.derived_at is null
   order by st.as_of
   limit p_limit;

  begin
    v_written := market.derive_metrics_page();
    delete from market.derivation_failure f using _src s where f.security_id = s.security_id;
  exception when others then
    -- ONE COMPANY CANNOT STOP THE REST. A page is one statement, so a row nobody foresaw failed it, and
    -- every page after it, for every company: a currency the table did not know (2026-10-24), two rows
    -- for one key (2026-10-25), a share factor of zero (2026-12-27). The page is worked out again one
    -- company at a time. The one that fails is set aside with its error, and `data_defect` counts it,
    -- which raises an alert. A statement of it that changes is tried again; after a fix, set its
    -- `derived_at` to null. (A timeout is not caught here: it says nothing about a company.)
    raise warning 'a page of statements failed (%), so it is worked out one company at a time', sqlerrm;
    v_written := 0;
    create temporary table _page on commit drop as select * from _src;
    for company in select distinct security_id from _page order by 1 loop
      delete from _src;
      insert into _src select * from _page p where p.security_id = company.security_id;
      begin
        v_written := v_written + market.derive_metrics_page();
        delete from market.derivation_failure f where f.security_id = company.security_id;
      exception when others then
        get stacked diagnostics v_error = message_text;
        insert into market.derivation_failure (security_id, failed_at, error, statements)
        select company.security_id, now(), v_error, count(*) from _src
        on conflict (security_id) do update
          set failed_at = excluded.failed_at, error = excluded.error, statements = excluded.statements;
        update market.security_statement st
           set derived_at = now()
          from _src s
         where st.security_id = s.security_id and st.source_code = s.source_code and st.statement = s.statement
           and st.period_ending = s.period_ending and st.period_type = s.period_type;
      end;
    end loop;
    drop table _page;
  end;

  drop table _src;
  return v_written;
end;
$function$;
