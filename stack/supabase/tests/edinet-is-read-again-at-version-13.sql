-- EDINET's parser version is 13 after migration 20261219230000, so every report read at 12 is due.
-- THE TEST RUNS THE MIGRATION ITSELF from the state before it, read with \i.

\set ON_ERROR_STOP on

begin;

update market.segment_parser set version = 12 where regulator = 'edinet';
update market.segment_parser set version = 25 where regulator = 'cninfo';

\i stack/supabase/migrations/20261219230000_japan_s_notes_are_read_again_with_labelled_readings_and_stacked_tables.sql

do $$
begin
  if (select version from market.segment_parser where regulator = 'edinet') <> 13 then
    raise exception 'the EDINET parser version was not raised to 13';
  end if;
  if (select version from market.segment_parser where regulator = 'cninfo') <> 25 then
    raise exception 'another regulator''s version moved: only EDINET''s reader changed';
  end if;
end $$;

rollback;
