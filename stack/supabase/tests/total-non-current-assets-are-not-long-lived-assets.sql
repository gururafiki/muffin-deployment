-- THE OLD SEC ROWS' TOTAL OF NON-CURRENT ASSETS IS SERVED UNDER ITS OWN NAME. Disney's page read
-- "Long-lived assets $173.2B" of $197.5B of assets in all, for 6,945 figures of 870 companies.
\set ON_ERROR_STOP on

begin;

insert into market.security (security_id, name, security_type_code) values
  ('00000000-0000-0000-0000-00000000d150', 'Only the old rows', 'equity'),
  ('00000000-0000-0000-0000-00000000d151', 'Yahoo states the line too', 'equity');

-- As they stood before: the old total under the wrong name, beside a filing's own long-lived assets.
update market.metric_source_field set metric_code = 'long_lived_assets'
 where source_code = 'sec' and field = 'total_noncurrent_assets';
insert into market.security_metric (security_id, metric_code, period_type, as_of, value, source_code) values
  ('00000000-0000-0000-0000-00000000d150', 'long_lived_assets', 'annual', '2025-09-27', 173, 'sec'),
  ('00000000-0000-0000-0000-00000000d150', 'long_lived_assets', 'annual', '2024-09-28', 37, 'sec-xbrl'),
  ('00000000-0000-0000-0000-00000000d151', 'long_lived_assets', 'annual', '2025-12-31', 67, 'sec'),
  ('00000000-0000-0000-0000-00000000d151', 'noncurrent_assets', 'annual', '2025-12-31', 68, 'yfinance');

\i stack/supabase/migrations/20261229173000_total_non_current_assets_are_not_long_lived_assets.sql

do $$
declare got text;
begin
  if (select metric_code from market.metric_source_field where source_code = 'sec' and field = 'total_noncurrent_assets')
     is distinct from 'noncurrent_assets' then
    raise exception 'the old rows'' total of non-current assets is still read as another line, so the next derivation brings the wrong label back';
  end if;
  select string_agg(right(security_id::text, 1) || ' ' || metric_code || ' ' || source_code || ' ' || value, ', '
                    order by security_id, metric_code, as_of)
    into got from market.security_metric
   where security_id in ('00000000-0000-0000-0000-00000000d150', '00000000-0000-0000-0000-00000000d151');
  if got is distinct from '0 long_lived_assets sec-xbrl 37, 0 noncurrent_assets sec 173, 1 noncurrent_assets yfinance 68' then
    raise exception 'the figures did not move to their own line, or took another source''s place: %', got;
  end if;
end $$;

rollback;
