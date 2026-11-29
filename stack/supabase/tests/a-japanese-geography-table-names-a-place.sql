-- Japan's place vocabulary and the share label (migration 20261129160000). THE TEST RUNS THE
-- MIGRATION ITSELF from the state before it, with \i.

\set ON_ERROR_STOP on

begin;

delete from market.segment_note_rule
 where regulator = 'edinet' and (rule = 'member' or (rule = 'label' and pattern = '構成比'));
update market.segment_parser set version = 3 where regulator = 'edinet';

\i stack/supabase/migrations/20261129160000_a_japanese_geography_table_names_a_place.sql

do $$
declare
  t text;
begin
  -- Every name a real Japanese geography table opened with in the read must be a place.
  foreach t in array array['日本', '国内', '海外', '北米', '米国', 'アジア', '欧州', '中国',
                           'アジア・オセアニア', '北米・中南米', 'その他の地域', 'その他地域',
                           'ブラジル', '欧州・中東・アフリカ'] loop
    if not exists (select 1 from market.segment_note_rule
                    where regulator = 'edinet' and rule = 'member' and role = 'geography'
                      and t ~ pattern) then
      raise exception 'no EDINET place rule reads % as a place', t;
    end if;
  end loop;
  -- The business lines served as regions before version 4 must name no place.
  foreach t in array array['自動車事業', '販売金融事業', '加工材料', '生活関連', '電子・エネルギー',
                           '国内損害保険事業', '海外保険事業', 'その他'] loop
    if exists (select 1 from market.segment_note_rule
                where regulator = 'edinet' and rule = 'member' and role = 'geography'
                  and t ~ pattern) then
      raise exception 'an EDINET place rule reads the business line % as a place', t;
    end if;
  end loop;
  if not exists (select 1 from market.segment_note_rule
                  where regulator = 'edinet' and rule = 'label' and role = 'skip'
                    and '構成比率(%)' ~ pattern) then
    raise exception 'a share column is still a member';
  end if;
  if (select version from market.segment_parser where regulator = 'edinet') < 4 then
    raise exception 'the EDINET parser version was not raised, so version-3 reads stand';
  end if;
end $$;

rollback;
