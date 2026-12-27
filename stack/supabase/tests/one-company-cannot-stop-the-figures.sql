-- ONE COMPANY CANNOT STOP THE FIGURES (migration 20261227235900).
--
-- T359-1 fails for a reason nobody foresaw (a trigger raises for it), in one page with T359-2 and T359-3. T359-4
-- has Meridian's five reverse splits, 1 for 810 billion together: its figures per share say nothing about
-- today's share, and one stated before is withdrawn. T359-5's is 1 for 100,000, which still does. The
-- worker runs it, so its permissions are tested too.

\set ON_ERROR_STOP on

begin;

insert into market.security_type (code, name) values ('equity','Equity') on conflict do nothing;
insert into market.security (security_id, name, security_type_code)
select ('00000000-0000-0000-0000-00000003590' || i)::uuid, 'T359-' || i, 'equity' from generate_series(1, 5) i;
insert into market.security_corporate_action (security_id, ex_date, kind, value, source_code, observed_symbol)
select '00000000-0000-0000-0000-000000035904'::uuid, d::date, 'split', v, 'yfinance', 'T359-4'
  from (values ('2015-10-15', 0.0005), ('2016-04-07', 0.000666666666666667), ('2017-01-09', 0.00666666666666667),
               ('2020-06-26', 0.00666666666666667), ('2026-03-03', 0.0833333333333333)) x (d, v)
union all
select '00000000-0000-0000-0000-000000035905'::uuid, '2020-06-26'::date, 'split', 0.00001, 'yfinance', 'T359-5';
insert into market.security_statement
  (security_id, statement, period_ending, period_type, source_code, data, as_of, share_basis)
select ('00000000-0000-0000-0000-00000003590' || i)::uuid, 'income', '2011-12-31', 'annual', 'sec-xbrl',
       '{"revenue": 100, "net_income": -20000000, "eps_diluted": -0.02, "shares_diluted": 1000000000}'::jsonb, now(), '2012-03-01'::date
  from generate_series(1, 5) i;
insert into market.security_metric (security_id, metric_code, period_type, as_of, value, source_code) values
  ('00000000-0000-0000-0000-000000035904', 'eps_diluted', 'annual', '2011-12-31', -0.02, 'sec-xbrl'),
  ('00000000-0000-0000-0000-000000035904', 'eps_diluted', 'annual', '2010-12-31', -0.03, 'sec-xbrl');

create function pg_temp.refuse() returns trigger language plpgsql as $f$
begin
  raise exception 'nobody foresaw this';
end $f$;
create trigger t359_refuse before insert on market.security_metric for each row
  when (new.security_id = '00000000-0000-0000-0000-000000035901') execute function pg_temp.refuse();

set local role ingest_rw;
select market.derive_security_metrics(100);
reset role;

do $$
declare
  got text;
begin
  select string_agg(right(security_id::text, 1) || ' ' || extract(year from as_of) || ' ' || metric_code || ' ' || value, ', '
                    order by security_id, as_of, metric_code)
    into got from market.security_metric where security_id::text like '00000000-0000-0000-0000-00000003590%';
  if got is distinct from
         '2 2011 eps_diluted -0.020000, 2 2011 net_income -20000000, 2 2011 revenue 100, 2 2011 shares_diluted 1000000000, '
      || '3 2011 eps_diluted -0.020000, 3 2011 net_income -20000000, 3 2011 revenue 100, 3 2011 shares_diluted 1000000000, '
      || '4 2010 eps_diluted -0.03, 4 2011 net_income -20000000, 4 2011 revenue 100, '
      || '5 2011 eps_diluted -2000.000000, 5 2011 net_income -20000000, 5 2011 revenue 100, 5 2011 shares_diluted 10000' then
    raise exception 'the figures of the others: %', got;
  end if;
  if exists (select 1 from market.security_statement
              where security_id::text like '00000000-0000-0000-0000-00000003590%' and derived_at is null) then
    raise exception 'a statement is still waiting, so the next run would meet it again';
  end if;
  select right(security_id::text, 1) || ' ' || error || ' ' || statements into got from market.derivation_failure;
  if got is distinct from '1 nobody foresaw this 1' then raise exception 'who was set aside, and why: %', got; end if;
  select n::text into got from market.data_defect where defect = 'figures_set_aside';
  if got is distinct from '1' then raise exception 'data_defect counts % set aside', got; end if;
  if market.share_split_factor('00000000-0000-0000-0000-000000035904', '2012-03-01') not between 0.00000000000123 and 0.00000000000124 then
    raise exception 'the factor of five reverse splits: %', market.share_split_factor('00000000-0000-0000-0000-000000035904', '2012-03-01');
  end if;
end $$;

-- T359-1 can be worked out again, in a page where T359-2 now fails: each is recorded as it is.
drop trigger t359_refuse on market.security_metric;
create trigger t359_refuse before insert on market.security_metric for each row
  when (new.security_id = '00000000-0000-0000-0000-000000035902') execute function pg_temp.refuse();
update market.security_statement set derived_at = null
 where security_id in ('00000000-0000-0000-0000-000000035901', '00000000-0000-0000-0000-000000035902');
set local role ingest_rw;
select market.derive_security_metrics(100);
reset role;
do $$
declare
  got text;
begin
  select string_agg(right(security_id::text, 1), ',' order by security_id) into got from market.derivation_failure;
  if (select count(*) from market.security_metric where security_id = '00000000-0000-0000-0000-000000035901') <> 4
     or got is distinct from '2' then
    raise exception 'set aside after one recovered and another failed: %', got;
  end if;
end $$;

-- And in a page where nothing fails.
drop trigger t359_refuse on market.security_metric;
update market.security_statement set derived_at = null where security_id = '00000000-0000-0000-0000-000000035902';
set local role ingest_rw;
select market.derive_security_metrics(100);
reset role;
do $$
begin
  if exists (select 1 from market.derivation_failure) then
    raise exception 'the company set aside did not come back';
  end if;
end $$;

rollback;
