-- A bank's 経常収益 is its revenue, and 富士フイルム's undotted heading names its segments (migration
-- 20261223200000). THE TEST RUNS THE MIGRATION ITSELF from the state before it, with \i, and reads
-- each line the way the reader does: a heading takes `skip` if any skip row matches and otherwise
-- the first row by priority; a concept takes the first row.

\set ON_ERROR_STOP on

begin;

delete from market.segment_note_rule
 where regulator = 'edinet' and rule = 'concept' and pattern = '^OrdinaryIncomeBNK$';
update market.segment_note_rule
   set pattern = '(?<![ぁ-んァ-ヶー一-龥])事業セグメント(情報)?$|オペレーティング・セグメント'
 where regulator = 'edinet' and rule = 'heading'
   and pattern = '(?<![ぁ-んァ-ヶー一-龥])事業セグメント(情報)?$|オペレーティング・?セグメント';
update market.segment_parser set version = 14 where regulator = 'edinet';

\i stack/supabase/migrations/20261223200000_japan_s_banks_and_stacked_and_grouped_segment_tables_are_read.sql

create temporary table expected (rule text, line text, role text);
insert into expected values
  ('concept', 'OrdinaryIncomeBNK', 'revenue'),       -- a bank's 経常収益
  ('concept', 'NetSales', 'revenue'),                -- unchanged
  ('concept', 'OrdinaryIncome', null),               -- an industrial's ordinary PROFIT
  ('concept', 'OrdinaryIncomeBNKAbstract', null),    -- a heading in the taxonomy, never a figure
  ('concept', 'OrdinaryExpensesBNK', null),          -- a bank's expenses
  ('heading', '(1) オペレーティングセグメント', 'business'),     -- 富士フイルム to FY2022
  ('heading', '【オペレーティング・セグメント情報】', 'business'), -- オムロン
  ('heading', '(3) 自動車事業セグメントと販売金融事業セグメントを区分した要約連結キャッシュ・フロー計算書', null);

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
  if (select version from market.segment_parser where regulator = 'edinet') < 15 then
    raise exception 'the EDINET parser version was not raised, so version-14 reads stand';
  end if;
end $$;

rollback;
