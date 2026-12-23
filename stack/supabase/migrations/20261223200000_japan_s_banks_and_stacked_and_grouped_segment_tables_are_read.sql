-- A BANK'S ORDINARY INCOME (経常収益) IS ITS REVENUE, IN THE YEAR ITS TABLE STATES, and Japan's
-- reports are read again, by muffin-ingest#283 (Phase 6c's reader gaps; the user's rule of
-- 2026-12-20: fix a measured gap now).
--
-- WHY. A Japanese bank tags no `NetSales`: its revenue is 経常収益, `jppfs_cor:OrdinaryIncomeBNK`,
-- and a split of it (ゆうちょ銀行's services, a regional bank's lines) adds up to that figure or to
-- nothing. The concept was tried in #282 and withdrawn: any figure the filing tags was an anchor, so
-- six banks' FY2022 segment lines came within their slack of the FY2021 consolidated 経常収益
-- (E03555: 71,422 against 71,418 百万円) and each year's split was dated a year early.
--
-- THE READER (code, no row here):
-- - a table under its own period line, 「当連結会計年度（自 2021年4月1日 至 2022年3月31日）」, states that
--   year, so a figure tagged with a metric's own concept anchors it only in that year. A
--   coincidence of value still places a line, as before. 平成, 令和 and 昭和 years are read, and a day
--   mistyped by up to three is the one the filing tags;
-- - 富士フイルム stacks its metrics in one table from FY2023 and before that groups its rows under
--   figure-less segment rows; both are read, as are three reports of コナミ.
--
-- MEASURED over every held report (30,670), against the running reader: 173 reports gain a revenue
-- split and none loses one; Fujifilm's ten and Konami's three gain their business split beside the
-- regions they already had.
--
-- APPLIED AFTER THE ROLL, never before it: a bump the running reader saw would re-read every report
-- with the old rules and stamp it at the new version.

insert into market.segment_note_rule (regulator, rule, pattern, role, priority, note) values
  ('edinet', 'concept', '^OrdinaryIncomeBNK$', 'revenue', 10,
   'A bank''s revenue is its 経常収益; OrdinaryIncome alone is an industrial''s ordinary PROFIT')
on conflict (regulator, rule, pattern) do nothing;

-- 富士フイルム heads its reports to FY2022 「(1) オペレーティングセグメント」, with no middle dot.
delete from market.segment_note_rule
 where regulator = 'edinet' and rule = 'heading'
   and pattern = '(?<![ぁ-んァ-ヶー一-龥])事業セグメント(情報)?$|オペレーティング・セグメント';
insert into market.segment_note_rule (regulator, rule, pattern, role, priority, note) values
  ('edinet', 'heading', '(?<![ぁ-んァ-ヶー一-龥])事業セグメント(情報)?$|オペレーティング・?セグメント',
   'business', 30,
   'A US GAAP filer names its segments so: Fujifilm (with or without the dot), Omron. A whole heading only')
on conflict (regulator, rule, pattern) do nothing;

update market.segment_parser set version = 15 where regulator = 'edinet' and version < 15;
