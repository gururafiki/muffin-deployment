-- EMEA and アセアン are Japanese places (migration 20261213160000). THE TEST RUNS THE MIGRATION
-- ITSELF from the state before it, with \i.

\set ON_ERROR_STOP on

begin;

delete from market.segment_note_rule
 where regulator = 'edinet' and rule = 'member' and pattern = 'EMEA|APAC|アセアン|ASEAN';
update market.segment_parser set version = 10 where regulator = 'edinet';
update market.segment_parser set version = 24 where regulator = 'cninfo';
update market.segment_parser set version = 10 where regulator = 'esef';

\i stack/supabase/migrations/20261213160000_emea_and_asean_are_japanese_places_and_notes_are_read_again.sql

do $$
declare
  t text;
begin
  -- The two names query A listed (market-diagnose §8, 2026-12-13), and their spellings.
  foreach t in array array['EMEA', 'アセアン', 'ASEAN', 'APAC', '欧州・中東・アフリカ'] loop
    if not exists (select 1 from market.segment_note_rule
                    where regulator = 'edinet' and rule = 'member' and role = 'geography'
                      and t ~ pattern) then
      raise exception 'no EDINET place rule reads % as a place', t;
    end if;
  end loop;
  -- Business lines stay business lines.
  foreach t in array array['自動車事業', '販売金融事業', '物流事業', '海運事業', 'アグリ事業',
                           'ビットコイントレジャリー事業', 'ホテル事業', 'その他'] loop
    if exists (select 1 from market.segment_note_rule
                where regulator = 'edinet' and rule = 'member' and role = 'geography'
                  and t ~ pattern) then
      raise exception 'an EDINET place rule reads the business line % as a place', t;
    end if;
  end loop;
  if (select version from market.segment_parser where regulator = 'edinet') < 11 then
    raise exception 'the EDINET parser version was not raised, so version-10 reads stand';
  end if;
  if (select version from market.segment_parser where regulator = 'esef') < 11 then
    raise exception 'the ESEF parser version was not raised, so version-10 reads stand';
  end if;
  if (select version from market.segment_parser where regulator = 'cninfo') < 25 then
    raise exception 'the CNINFO parser version was not raised, so version-24 reads stand';
  end if;
end $$;

rollback;
