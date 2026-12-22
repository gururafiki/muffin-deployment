-- `security_earnings_history` chooses EACH QUARTER'S row by the earnings precedence, and computes
-- the surprise from the figures it serves (migration 20261222180000, replacing the one-source-per-
-- company rule of 20261122100000).
--
-- The fixture makes the candidate rules disagree:
--   e6b1  nasdaq 6 quarters, yfinance 5 (4 overlapping, 10x off, plus a newer one): per quarter,
--         the two oldest are nasdaq's and the rest yfinance's. The old per-company rule served all
--         6 nasdaq rows (most current quarters) and dropped yfinance's newest;
--   e6b5  alpha-vantage and nasdaq both state 2015-12-31: nasdaq, by the earnings precedence.
--         `data_source.priority` (90 against 60) would serve alpha-vantage;
--   e6b6  yfinance-history alone for 2010-2012, nasdaq from 2012-12 (an overlap): the frozen rows
--         serve the quarters nothing else states, and nasdaq the overlap. The old rule never served
--         a stale source at all;
--   e6b1  2025-09-30: yfinance's row carries no report date, yfinance-history's says 10-20 and
--         nasdaq's 10-28: the served row is yfinance's, dated 10-28 (nasdaq ranks before the
--         frozen history), so the fallback follows the precedence rather than any order;
--   e6b7  yfinance states 2026-09-30 with an estimate and no actual, nasdaq with an actual: nasdaq's
--         row, because a quarter is a reported figure;
--   e6b8  a source with no precedence row: served where nothing else states the quarter, never over
--         a ranked one;
--   e6b4  a loss smaller than expected (actual -0.05, estimate -0.10): a +50% beat; an estimate of
--         0: no percent.

\set ON_ERROR_STOP on

begin;

insert into market.security_type (code, name) values ('equity','Equity') on conflict do nothing;
insert into market.data_source (code, name, priority) values
  ('nasdaq','Nasdaq',60), ('yfinance','yfinance',100), ('alpha-vantage','Alpha Vantage',90),
  ('yfinance-history','Yahoo history',55), ('zz-new','A new provider',200)
on conflict (code) do nothing;

insert into market.security (security_id, name, security_type_code) values
  ('00000000-0000-0000-0000-00000000e6b1', 'E6B1 US', 'equity'),
  ('00000000-0000-0000-0000-00000000e6b4', 'E6B4 Loss', 'equity'),
  ('00000000-0000-0000-0000-00000000e6b5', 'E6B5 Two deep sources', 'equity'),
  ('00000000-0000-0000-0000-00000000e6b6', 'E6B6 Frozen history', 'equity'),
  ('00000000-0000-0000-0000-00000000e6b7', 'E6B7 Estimate only', 'equity'),
  ('00000000-0000-0000-0000-00000000e6b8', 'E6B8 Unranked', 'equity')
on conflict (security_id) do nothing;

insert into market.security_eps_history
  (security_id, period_ending, eps_actual, eps_estimated, reported_date, source_code, as_of)
select s::uuid, p::date, a, e, r::date, src, now()
  from (values
    ('00000000-0000-0000-0000-00000000e6b1', '2025-03-31', 1.00, 0.90, '2025-04-28', 'nasdaq'),
    ('00000000-0000-0000-0000-00000000e6b1', '2025-06-30', 1.10, 1.00, '2025-07-28', 'nasdaq'),
    ('00000000-0000-0000-0000-00000000e6b1', '2025-09-30', 1.20, 1.10, '2025-10-28', 'nasdaq'),
    ('00000000-0000-0000-0000-00000000e6b1', '2025-12-31', 1.30, 1.20, '2026-01-28', 'nasdaq'),
    ('00000000-0000-0000-0000-00000000e6b1', '2026-03-31', 1.40, 1.30, '2026-04-28', 'nasdaq'),
    ('00000000-0000-0000-0000-00000000e6b1', '2026-06-30', 1.50, 1.40, '2026-07-28', 'nasdaq'),
    ('00000000-0000-0000-0000-00000000e6b1', '2025-09-30', 12.00, 11.00, null, 'yfinance'),
    ('00000000-0000-0000-0000-00000000e6b1', '2025-12-31', 13.00, 12.00, null, 'yfinance'),
    ('00000000-0000-0000-0000-00000000e6b1', '2026-03-31', 14.00, 13.00, null, 'yfinance'),
    ('00000000-0000-0000-0000-00000000e6b1', '2026-06-30', 15.00, 14.00, null, 'yfinance'),
    ('00000000-0000-0000-0000-00000000e6b1', '2026-09-30', 16.00, 15.00, null, 'yfinance'),
    ('00000000-0000-0000-0000-00000000e6b1', '2025-09-30', 1.19, 1.10, '2025-10-20', 'yfinance-history'),
    ('00000000-0000-0000-0000-00000000e6b4', '2026-06-30', -0.05, -0.10, null, 'nasdaq'),
    ('00000000-0000-0000-0000-00000000e6b4', '2026-09-30', 0.10, 0.00, null, 'nasdaq'),
    ('00000000-0000-0000-0000-00000000e6b5', '2015-09-30', 0.46, 0.44, null, 'alpha-vantage'),
    ('00000000-0000-0000-0000-00000000e6b5', '2015-12-31', 0.47, 0.45, null, 'alpha-vantage'),
    ('00000000-0000-0000-0000-00000000e6b5', '2015-12-31', 1.88, 1.80, null, 'nasdaq'),
    ('00000000-0000-0000-0000-00000000e6b5', '2016-03-31', 1.90, 1.85, null, 'nasdaq'),
    ('00000000-0000-0000-0000-00000000e6b6', '2010-03-31', 0.20, 0.18, '2010-04-20', 'yfinance-history'),
    ('00000000-0000-0000-0000-00000000e6b6', '2012-09-30', 0.30, 0.28, '2012-10-20', 'yfinance-history'),
    ('00000000-0000-0000-0000-00000000e6b6', '2012-12-31', 0.31, 0.29, '2013-01-22', 'yfinance-history'),
    ('00000000-0000-0000-0000-00000000e6b6', '2012-12-31', 0.62, 0.58, '2013-01-22', 'nasdaq'),
    ('00000000-0000-0000-0000-00000000e6b6', '2013-03-31', 0.64, 0.60, '2013-04-22', 'nasdaq'),
    ('00000000-0000-0000-0000-00000000e6b7', '2026-09-30', null, 0.50, null, 'yfinance'),
    ('00000000-0000-0000-0000-00000000e6b7', '2026-09-30', 0.55, 0.50, '2026-10-30', 'nasdaq'),
    ('00000000-0000-0000-0000-00000000e6b8', '2026-03-31', 2.00, 1.90, null, 'zz-new'),
    ('00000000-0000-0000-0000-00000000e6b8', '2026-06-30', 2.10, 2.00, null, 'zz-new'),
    ('00000000-0000-0000-0000-00000000e6b8', '2026-06-30', 2.20, 2.10, null, 'nasdaq')
  ) v(s, p, a, e, r, src);

do $$
declare got text;
begin
  select string_agg(concat(right(security_id::text, 4), ' ', period_ending, ' ', source_code), ' | '
                    order by security_id, period_ending)
    into got
    from market.security_earnings_history
   where security_id::text like '00000000-0000-0000-0000-00000000e6b_';
  if got is distinct from
     'e6b1 2025-03-31 nasdaq | e6b1 2025-06-30 nasdaq | e6b1 2025-09-30 yfinance | '
     'e6b1 2025-12-31 yfinance | e6b1 2026-03-31 yfinance | e6b1 2026-06-30 yfinance | '
     'e6b1 2026-09-30 yfinance | e6b4 2026-06-30 nasdaq | e6b4 2026-09-30 nasdaq | '
     'e6b5 2015-09-30 alpha-vantage | e6b5 2015-12-31 nasdaq | e6b5 2016-03-31 nasdaq | '
     'e6b6 2010-03-31 yfinance-history | e6b6 2012-09-30 yfinance-history | '
     'e6b6 2012-12-31 nasdaq | e6b6 2013-03-31 nasdaq | e6b7 2026-09-30 nasdaq | '
     'e6b8 2026-03-31 zz-new | e6b8 2026-06-30 nasdaq'
  then
    raise exception 'each quarter must come from the first-ranked source holding an actual; got: %', got;
  end if;
  raise notice 'ok  per quarter, by the earnings precedence; an unranked source only fills gaps';
end $$;

do $$
declare d date; a numeric;
begin
  select reported_date, actual into d, a from market.security_earnings_history
   where security_id = '00000000-0000-0000-0000-00000000e6b1' and period_ending = '2025-09-30';
  if d is distinct from '2025-10-28' or a is distinct from 12.00 then
    raise exception 'yfinance''s figures, dated by nasdaq (ranked before the frozen history): got % on %', a, d;
  end if;
  raise notice 'ok  a quarter''s report date follows the precedence';
end $$;

do $$
declare b numeric; z numeric; beat boolean;
begin
  select surprise_pct, h.beat into b, beat from market.security_earnings_history h
   where security_id = '00000000-0000-0000-0000-00000000e6b4' and period_ending = '2026-06-30';
  select surprise_pct into z from market.security_earnings_history
   where security_id = '00000000-0000-0000-0000-00000000e6b4' and period_ending = '2026-09-30';
  if b is distinct from 50.00 or beat is not true then
    raise exception 'a loss smaller than expected is a +50%% beat, got % (beat %)', b, beat;
  end if;
  if z is not null then
    raise exception 'an estimate of 0 has no surprise percent, got %', z;
  end if;
  if (select surprise_pct from market.security_earnings_history
       where security_id = '00000000-0000-0000-0000-00000000e6b1' and period_ending = '2026-09-30') is distinct from 6.67 then
    raise exception 'the surprise is computed from the served figures (16 against 15 is 6.67%%)';
  end if;
  raise notice 'ok  the surprise is computed, divided by the estimate''s magnitude';
end $$;

rollback;
