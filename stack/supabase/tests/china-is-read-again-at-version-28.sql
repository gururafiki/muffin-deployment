-- CNINFO's parser version is 28 after migration 20261227010000, so every report read before is due.
-- THE TEST RUNS THE MIGRATION ITSELF from the state before it, read with \i.

\set ON_ERROR_STOP on

begin;

update market.segment_parser set version = 27 where regulator = 'cninfo';
create temp table others on commit drop as
  select regulator, version from market.segment_parser where regulator <> 'cninfo';

\i stack/supabase/migrations/20261227010000_china_s_reports_are_read_again_by_their_own_year_and_unit.sql

do $$
begin
  if (select version from market.segment_parser where regulator = 'cninfo') <> 28 then
    raise exception 'the CNINFO parser version was not raised to 28';
  end if;
  if (select count(*) from others) < 8 then
    raise exception 'the other regulators are missing, so nothing shows they were left alone';
  end if;
  if exists (select 1 from others o join market.segment_parser p using (regulator) where p.version <> o.version) then
    raise exception 'another regulator''s version moved: only CNINFO''s reader changed';
  end if;
end $$;

-- A later version is never taken back.
update market.segment_parser set version = 31 where regulator = 'cninfo';

\i stack/supabase/migrations/20261227010000_china_s_reports_are_read_again_by_their_own_year_and_unit.sql

do $$
begin
  if (select version from market.segment_parser where regulator = 'cninfo') <> 31 then
    raise exception 'the migration lowered a later CNINFO version';
  end if;
end $$;

rollback;
