-- A US GAAP filer's segment note is read, and China's reports are read again (migrations
-- 20261223170000 and 20261223170100). THE TEST RUNS THE MIGRATIONS THEMSELVES from the state before
-- them, with \i, and reads each line the way the reader does: a heading takes `skip` if any skip row
-- matches and otherwise the first row by priority; a label or concept takes the first row.

\set ON_ERROR_STOP on

begin;

delete from market.segment_note_rule
 where regulator = 'edinet'
   and pattern in ('(?<![ぁ-んァ-ヶー一-龥])事業セグメント(情報)?$|オペレーティング・セグメント',
                   '(?<!地域別)(?<!地域)セグメント情報は以下',
                   '製品別|サービスごと|サービス別',
                   '^海外(計|小計)$',
                   '^連結(売上高|売上収益|営業収益|経常収益)(合計)?$|^連結(損益計算書|財務諸表)$',
                   '^外部顧客向け(売上高|売上収益|営業収益)?$',
                   '^(?!.*(売上|収益|利益|損益|資産|負債|費)).+のうち');
update market.segment_parser set version = 13 where regulator = 'edinet';
update market.segment_parser set version = 26 where regulator = 'cninfo';

\i stack/supabase/migrations/20261223170000_a_us_gaap_filer_s_segment_note_is_read_out_of_its_notes_block.sql
\i stack/supabase/migrations/20261223170100_china_s_reports_are_read_again_for_brokers_whole_yuan_and_the_older_forms.sql

create temporary table expected (rule text, line text, role text);
insert into expected values
  -- Headings, each from the held report that needed it.
  ('heading', '(1) 事業セグメント', 'business'),
  ('heading', '５ 事業セグメント', 'business'),
  ('heading', '(3) 自動車事業セグメントと販売金融事業セグメントを区分した要約連結キャッシュ・フロー計算書', null),
  ('heading', '【オペレーティング・セグメント情報】', 'business'),
  ('heading', '当社グループにおけるセグメント情報は以下のとおりであります。', 'business'),
  ('heading', '当社グループにおける地域別セグメント情報は以下のとおりであります。', 'geography'),
  ('heading', '・製品別売上高情報', 'product'),
  ('heading', '1.サービスごとの情報', 'product'),
  ('heading', '報告セグメントの利益又は損失の金額の合計額と連結損益計算書計上額との差異', 'skip'),
  ('heading', '主要な顧客ごとの情報', 'skip'),
  -- Labels.
  ('label', '海外計', 'subtotal'),
  ('label', '連結売上高', 'total'),
  ('label', '連結損益計算書', 'total'),
  ('label', '外部顧客向け', 'revenue'),
  ('label', '外部顧客への売上高', 'revenue'),
  ('label', 'セグメント計', 'total'),
  ('label', '海外', null),              -- a region, never a subtotal
  ('label', '海外合計', null),          -- E02322's whole overseas line, a member
  ('label', '連結子会社', null),        -- a line naming subsidiaries, never the total
  ('label', '北米のうち、米国', 'subset'),
  ('label', 'アジアのうち、中国', 'subset'),
  ('label', '売上高のうち外部顧客への売上高', 'revenue'),
  -- Concepts.
  ('concept', 'NetSales', 'revenue'),
  ('concept', 'OrdinaryIncome', null);  -- an industrial's ordinary PROFIT

do $$
declare
  e record;
  got text;
begin
  for e in select * from expected loop
    if e.rule = 'heading' then
      select case when bool_or(role = 'skip') then 'skip'
                  else (array_agg(role order by priority desc, pattern))[1] end
        into got
        from market.segment_note_rule
       where regulator = 'edinet' and rule = 'heading' and e.line ~ pattern;
    else
      select role into got
        from market.segment_note_rule
       where regulator = 'edinet' and rule = e.rule and e.line ~ pattern
       order by priority desc, pattern
       limit 1;
    end if;
    if got is distinct from e.role then
      raise exception 'EDINET reads the % 「%」 as %, not %', e.rule, e.line,
        coalesce(got, 'nothing'), coalesce(e.role, 'nothing');
    end if;
  end loop;
  if (select version from market.segment_parser where regulator = 'edinet') < 14 then
    raise exception 'the EDINET parser version was not raised, so version-13 reads stand';
  end if;
  if (select version from market.segment_parser where regulator = 'cninfo') < 27 then
    raise exception 'the CNINFO parser version was not raised, so version-26 reads stand';
  end if;
end $$;

rollback;
