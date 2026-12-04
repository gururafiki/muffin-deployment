-- EDINET parser version 5 (migration 20261129180000). THE TEST RUNS THE MIGRATION ITSELF from the
-- state before it, with \i. The reader change is in muffin-ingest; this asserts the re-read is
-- queued, and that the bank label is not enabled before its serving views exist.

\set ON_ERROR_STOP on

begin;

-- The state before the migration: version 4, and no total-income label (a later migration adds it).
delete from market.segment_note_rule where regulator = 'edinet' and role = 'total_income';
update market.segment_parser set version = 4 where regulator = 'edinet';
create temp table others_before as
  select regulator, version from market.segment_parser where regulator <> 'edinet';

\i stack/supabase/migrations/20261129180000_a_japanese_split_anchors_on_the_segment_total_it_tags.sql

do $$
begin
  if (select version from market.segment_parser where regulator = 'edinet') < 5 then
    raise exception 'the EDINET parser version was not raised, so version-4 reads stand';
  end if;
  if exists (select 1 from market.segment_note_rule
              where regulator = 'edinet' and rule = 'label' and role = 'total_income') then
    raise exception 'a total-income label is enabled before any view can serve total income';
  end if;
  if exists (select regulator, version from market.segment_parser where regulator <> 'edinet'
             except select regulator, version from others_before) then
    raise exception 'another regulator''s version moved, which re-queues its whole history';
  end if;
end $$;

rollback;
