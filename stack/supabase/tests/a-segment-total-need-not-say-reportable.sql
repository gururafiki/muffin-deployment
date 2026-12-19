-- 「セグメント計」 is a total as 「報告セグメント計」 is (migration 20261219200000). THE TEST RUNS THE
-- MIGRATION ITSELF from the state before it: the rule is set back inside this transaction and the
-- file is read with \i.

\set ON_ERROR_STOP on

begin;

delete from market.segment_note_rule where regulator = 'edinet' and rule = 'label' and role = 'total';
insert into market.segment_note_rule (regulator, rule, pattern, role, priority) values
  ('edinet', 'label', '^\(?(連結|連結合計|連結計|合計|合計額|総計|計)\)?$|計上額$|^報告セグメント(合)?計$', 'total', 110);
update market.segment_parser set version = 11 where regulator = 'edinet';

\i stack/supabase/migrations/20261219200000_japan_s_notes_are_read_again_with_footnote_pieces_and_split_halves.sql

do $$
declare
  t text;
begin
  foreach t in array array['セグメント計', 'セグメント合計', '報告セグメント計', '報告セグメント合計',
                           '合計額', '連結', '計', '連結財務諸表計上額'] loop
    if not exists (select 1 from market.segment_note_rule
                    where regulator = 'edinet' and rule = 'label' and role = 'total' and t ~ pattern) then
      raise exception 'no EDINET total rule reads % as a total', t;
    end if;
  end loop;
  -- Labels holding the words that are not totals stay members.
  foreach t in array array['報告セグメント', 'セグメント間取引消去', 'セグメント計の内訳', '海外セグメント計画',
                           '合計額の内訳', '国内損害保険事業'] loop
    if exists (select 1 from market.segment_note_rule
                where regulator = 'edinet' and rule = 'label' and role = 'total' and t ~ pattern) then
      raise exception 'an EDINET total rule reads the label % as a total', t;
    end if;
  end loop;
  if (select count(*) from market.segment_note_rule
       where regulator = 'edinet' and rule = 'label' and role = 'total') <> 1 then
    raise exception 'the old total rule was not replaced, so two patterns compete for one role';
  end if;
  if (select version from market.segment_parser where regulator = 'edinet') < 12 then
    raise exception 'the EDINET parser version was not raised, so version-11 reads stand';
  end if;
end $$;

rollback;
