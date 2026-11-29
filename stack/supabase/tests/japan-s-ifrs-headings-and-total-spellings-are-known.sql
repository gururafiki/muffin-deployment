-- Japan's IFRS headings name a kind, and 合計額 and 報告セグメント合計 are totals (migration
-- 20261129060000). THE TEST RUNS THE MIGRATION ITSELF from the state before it, as
-- a-consolidated-total-column-is-a-total.sql does: the rules are set back inside this transaction
-- and the file is read with \i.

\set ON_ERROR_STOP on

begin;

delete from market.segment_note_rule
 where regulator = 'edinet' and ((rule = 'heading' and role in ('business', 'product'))
                                 or (rule = 'label' and role = 'total'));
insert into market.segment_note_rule (regulator, rule, pattern, role, priority) values
  ('edinet', 'heading', '報告セグメント', 'business', 30),
  ('edinet', 'heading', '製品及びサービス', 'product', 20),
  ('edinet', 'label', '^\(?(連結|連結合計|連結計|合計|総計|計)\)?$|計上額$|^報告セグメント計$', 'total', 110);
update market.segment_parser set version = 2 where regulator = 'edinet';

\i stack/supabase/migrations/20261129060000_japan_s_ifrs_headings_and_total_spellings_are_known.sql

do $$
declare
  t text;
  kind text;
begin
  -- Headings: the kind the reader takes (the highest-priority non-skip pattern that matches).
  foreach t in array array['(1) 事業の種類別セグメント情報', 'ビジネスセグメント情報', 'セグメント別損益',
                           '3.報告セグメントごとの売上高、利益又は損失の金額に関する情報'] loop
    select role into kind from market.segment_note_rule
     where regulator = 'edinet' and rule = 'heading' and role <> 'skip' and t ~ pattern
     order by priority desc limit 1;
    if kind is distinct from 'business' then
      raise exception 'the heading % reads as % rather than business', t, kind;
    end if;
  end loop;
  foreach t in array array['(2) 製品およびサービスに関する情報', '1.製品及びサービスごとの情報',
                           '製品・サービスごとの情報'] loop
    select role into kind from market.segment_note_rule
     where regulator = 'edinet' and rule = 'heading' and role <> 'skip' and t ~ pattern
     order by priority desc limit 1;
    if kind is distinct from 'product' then
      raise exception 'the heading % reads as % rather than product', t, kind;
    end if;
  end loop;
  -- A region heading stays geography: no new business or product pattern may claim it.
  foreach t in array array['(3) 地域に関する情報', '2.地域ごとの情報'] loop
    if exists (select 1 from market.segment_note_rule
                where regulator = 'edinet' and rule = 'heading' and role in ('business', 'product')
                  and t ~ pattern) then
      raise exception 'the region heading % reads as a business or product table', t;
    end if;
  end loop;
  -- Totals, and the segment-like labels that must stay members.
  foreach t in array array['合計額', '報告セグメント合計', '報告セグメント計', '連結', '連結合計', '計',
                           '連結財務諸表計上額'] loop
    if not exists (select 1 from market.segment_note_rule
                    where regulator = 'edinet' and rule = 'label' and role = 'total' and t ~ pattern) then
      raise exception 'no EDINET total rule reads % as a total', t;
    end if;
  end loop;
  foreach t in array array['合計額の内訳', '連結子会社', '報告セグメント合計の内訳', '国内損害保険事業'] loop
    if exists (select 1 from market.segment_note_rule
                where regulator = 'edinet' and rule = 'label' and role = 'total' and t ~ pattern) then
      raise exception 'an EDINET total rule reads the segment-like label % as a total', t;
    end if;
  end loop;
  if (select count(*) from market.segment_note_rule
       where regulator = 'edinet' and rule = 'label' and role = 'total') <> 1
     or (select count(*) from market.segment_note_rule
          where regulator = 'edinet' and rule = 'heading' and role in ('business', 'product')) <> 2 then
    raise exception 'an old rule was not replaced, so two patterns compete for one role';
  end if;
  if (select version from market.segment_parser where regulator = 'edinet') < 3 then
    raise exception 'the EDINET parser version was not raised, so version-2 reads stand';
  end if;
end $$;

rollback;
