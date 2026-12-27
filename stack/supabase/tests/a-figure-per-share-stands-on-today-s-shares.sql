-- A FIGURE PER SHARE STANDS ON TODAY'S SHARES (migration 20261227200000).
--
-- NVIDIA's own history: 6.63 a share for fiscal 2019, stated in a report of 2021-02-26, before splits
-- of 4 and 10; 3.85 for fiscal 2022, stated in 2024-02, before the second alone; 2.94 for fiscal 2025,
-- stated after both. Each needs a different factor, so a rule that applies every split, none, or the
-- splits since the PERIOD rather than since the report gives another answer. Between them stands a
-- spin-off's price adjustment (1.281), which changes no share count.

\set ON_ERROR_STOP on

begin;

insert into market.security_type (code, name) values ('equity','Equity') on conflict do nothing;
insert into market.security (security_id, name, security_type_code) values
  ('00000000-0000-0000-0000-000000020001', 'T200 Split Twice', 'equity'),
  ('00000000-0000-0000-0000-000000020002', 'T200 Never Split', 'equity');
insert into market.security_corporate_action (security_id, ex_date, kind, value, source_code, observed_symbol) values
  ('00000000-0000-0000-0000-000000020001', '2021-07-20', 'split', 4, 'yfinance', 'T200'),
  ('00000000-0000-0000-0000-000000020001', '2023-01-04', 'split', 1.281, 'yfinance', 'T200'),
  ('00000000-0000-0000-0000-000000020001', '2024-06-10', 'split', 10, 'yfinance', 'T200'),
  ('00000000-0000-0000-0000-000000020001', '2024-06-11', 'dividend', 0.01, 'yfinance', 'T200');

insert into market.security_statement
  (security_id, statement, period_ending, period_type, source_code, currency, data, as_of, share_basis) values
  ('00000000-0000-0000-0000-000000020001', 'income', '2019-01-27', 'annual', 'sec-xbrl', null,
   '{"eps_diluted": 6.63, "shares_diluted": 625000000, "net_income": 4141000000}', now(), '2021-02-26'),
  ('00000000-0000-0000-0000-000000020001', 'income', '2022-01-30', 'annual', 'sec-xbrl', null,
   '{"eps_diluted": 3.85, "shares_diluted": 2535000000, "net_income": 9752000000}', now(), '2024-02-21'),
  ('00000000-0000-0000-0000-000000020001', 'income', '2025-01-26', 'annual', 'sec-xbrl', null,
   '{"eps_diluted": 2.94, "shares_diluted": 24804000000, "net_income": 72880000000}', now(), '2025-02-26'),
  -- No day stated, as Yahoo's rows are: the day it was fetched, before the second split.
  ('00000000-0000-0000-0000-000000020001', 'income', '2021-01-31', 'annual', 'yfinance', null,
   '{"diluted_earnings_per_share": 1.73}', '2024-01-05', null),
  ('00000000-0000-0000-0000-000000020002', 'income', '2019-01-27', 'annual', 'sec-xbrl', null,
   '{"eps_diluted": 6.63}', now(), '2021-02-26');

do $$
declare
  got text;
  n integer;
begin
  select string_agg(v || '=' || market.is_share_split(v), ' ' order by o) into got
    from (values (1, 4::numeric), (2, 1.5), (3, 1.05), (4, 1.01), (5, 0.0333333333333333), (6, 0.6667), (7, 1.3333333),
                 (8, 2.793), (9, 1.281), (10, 1.061), (11, 1.0360134), (12, 0.9535)) x (o, v);
  if got is distinct from '4=true 1.5=true 1.05=true 1.01=true 0.0333333333333333=true 0.6667=true 1.3333333=true '
                          || '2.793=true 1.281=false 1.061=false 1.0360134=false 0.9535=false' then
    raise exception 'which adjustments change the share count: %', got;
  end if;

  perform market.derive_security_metrics();
  select string_agg(to_char(as_of, 'YYYY') || ' ' || metric_code || ' ' || value, ', ' order by as_of, metric_code)
    into got from market.security_metric
   where security_id = '00000000-0000-0000-0000-000000020001' and period_type = 'annual';
  if got is distinct from '2019 eps_diluted 0.165750, 2019 net_income 4141000000, 2019 shares_diluted 25000000000, '
      || '2021 eps_diluted 0.173000, 2022 eps_diluted 0.385000, 2022 net_income 9752000000, 2022 shares_diluted 25350000000, '
      || '2025 eps_diluted 2.940000, 2025 net_income 72880000000, 2025 shares_diluted 24804000000' then
    raise exception 'each year on today''s shares: %', got;
  end if;

  -- A DIVIDEND RE-QUEUES NOTHING, a split every statement older than it, and no other company's.
  insert into market.security_corporate_action (security_id, ex_date, kind, value, source_code, observed_symbol) values
    ('00000000-0000-0000-0000-000000020001', current_date - 1, 'dividend', 0.02, 'yfinance', 'T200');
  select count(*) into n from market.security_statement
   where security_id::text like '00000000-0000-0000-0000-00000002000%' and derived_at is null;
  if n <> 0 then raise exception 'a dividend re-queued % statements', n; end if;
  insert into market.security_corporate_action (security_id, ex_date, kind, value, source_code, observed_symbol) values
    ('00000000-0000-0000-0000-000000020001', current_date, 'split', 2, 'yfinance', 'T200');
  select string_agg(right(security_id::text, 1) || ' ' || extract(year from period_ending), ', ' order by period_ending)
    into got from market.security_statement
   where security_id::text like '00000000-0000-0000-0000-00000002000%' and derived_at is null;
  if got is distinct from '1 2019, 1 2021, 1 2022, 1 2025' then
    raise exception 'a new split re-queues the statements stated before it, not: %', got;
  end if;
  perform market.derive_security_metrics();
  select value::text into got from market.security_metric
   where security_id = '00000000-0000-0000-0000-000000020001' and metric_code = 'eps_diluted' and as_of = '2025-01-26';
  if got is distinct from '1.470000' then raise exception 'halved by the new split: %', got; end if;

  -- Withdrawn, it is taken off again.
  delete from market.security_corporate_action
   where security_id = '00000000-0000-0000-0000-000000020001' and ex_date = current_date and kind = 'split';
  perform market.derive_security_metrics();
  select value::text into got from market.security_metric
   where security_id = '00000000-0000-0000-0000-000000020001' and metric_code = 'eps_diluted' and as_of = '2025-01-26';
  if got is distinct from '2.940000' then raise exception 'and restored once withdrawn: %', got; end if;

  -- THE DAY ALONE RE-QUEUES: the figures are the ones held, stated in a later report.
  update market.security_statement set share_basis = '2025-02-26'
   where security_id = '00000000-0000-0000-0000-000000020001' and period_ending = '2022-01-30';
  perform market.derive_security_metrics();
  select value::text into got from market.security_metric
   where security_id = '00000000-0000-0000-0000-000000020001' and metric_code = 'eps_diluted' and as_of = '2022-01-30';
  if got is distinct from '3.850000' then raise exception 'a later day of statement counts the split already: %', got; end if;
  raise notice 'ok  a figure per share stands on today''s shares';
end $$;

rollback;
