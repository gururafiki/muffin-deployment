-- TOTAL NON-CURRENT ASSETS ARE NOT LONG-LIVED ASSETS.
--
-- The retired edge reader's rows (`sec`) state `total_noncurrent_assets`, which is total assets less
-- current ones, and the catalogue called it `long_lived_assets`: property and equipment, the narrower
-- line a filing states beside its geography. Disney's page read "Long-lived assets $173.2B" of
-- $197.5B in all (2025-09-27); Intel's, Johnson & Johnson's and Home Depot's the same. 6,945 figures
-- of 870 companies on 2026-12-27.
--
-- The line it is has had a name of its own since 2026-12-27, `noncurrent_assets`, so the figures move
-- to it. Where another source already states that line for the period, the old figure goes: it stays
-- in its statement row, and a derived figure is never the only copy.
update market.metric_source_field
   set metric_code = 'noncurrent_assets'
 where source_code = 'sec' and statement = 'balance' and field = 'total_noncurrent_assets';

insert into market.security_metric
      (security_id, metric_code, period_type, as_of, value, currency_code, source_code, fetched_at, fiscal_year, fiscal_period)
select m.security_id, 'noncurrent_assets', m.period_type, m.as_of, m.value, m.currency_code, m.source_code, m.fetched_at,
       m.fiscal_year, m.fiscal_period
  from market.security_metric m
 where m.metric_code = 'long_lived_assets' and m.source_code = 'sec'
on conflict (security_id, metric_code, period_type, as_of) do nothing;

delete from market.security_metric where metric_code = 'long_lived_assets' and source_code = 'sec';
