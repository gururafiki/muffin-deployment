-- Japan's segment notes are read again: footnote pieces, introducing sentences, year pairs, a split
-- table's halves told apart by their groups, a subtotal under a section label, and 「セグメント計」
-- as a total (2026-12-19).
--
-- WHY. The tagged-split check (muffin-ingest#234) compares each filer's newest report against the
-- split it tags. Re-measured over every filer's newest report on 2026-12-19: 27 of 1,993 disputed
-- (1.35%). muffin-ingest#264 and #265 fix the reader for most of them:
--   - a footnote's pieces read as headings, which skipped the current year's business table;
--   - a sentence introducing the table (「…は、以下のとおりであります。」) names its kind;
--   - a year pair keeps its kind across the prior table's footnotes;
--   - the その他 column beside the segments is no disagreement;
--   - a split table's halves, repeating a region under each business, are joined by their groups;
--   - a 「小計」 row under the section label 「外部顧客に対する売上高」 is that section's line.
-- Five filers' tables anchored on nothing. Four were halves never joined; the fifth (E02946) heads
-- its total column 「セグメント計」, which the total rule did not know.
--
-- MEASURED in three gates over every held EDINET report (28,712), each against the one before:
--   - #264 against the running reader: revenue splits gained 10, lost 0; no fact gone;
--   - the split halves and this rule: gained 6, lost 0; reports with a key holding two values
--     11 -> 6; 849 facts gone in 42 reports, every value still read (743 under a group-qualified
--     name, 54 flows the old reader dated at an instant now read over their year, 17 「セグメント計」
--     cells no longer stored as a member, 13 under another member or date);
--   - the subtotal rule: gained 4, lost 0, no fact gone; 288 facts added in 10 reports (E02213, a
--     ¥2.9 T automaker, and E01545 among them).
--
-- APPLIED AFTER THE ROLL of muffin-ingest#264 and #265 (rolled 2026-12-19 18:14), so the re-read
-- uses their reader.
-- Every EDINET report is read again from the archives raw holds; no provider request.

delete from market.segment_note_rule
 where regulator = 'edinet' and rule = 'label' and role = 'total'
   and pattern = '^\(?(連結|連結合計|連結計|合計|合計額|総計|計)\)?$|計上額$|^報告セグメント(合)?計$';

insert into market.segment_note_rule (regulator, rule, pattern, role, priority, note) values
  ('edinet', 'label', '^\(?(連結|連結合計|連結計|合計|合計額|総計|計)\)?$|計上額$|^(報告)?セグメント(合)?計$', 'total', 110,
   '合計額 (Nippon Beet), 報告セグメント合計 (Coca-Cola Bottlers Japan), and セグメント計 (E02946, 2026-12-19) are totals')
on conflict (regulator, rule, pattern) do nothing;

update market.segment_parser set version = 12 where regulator = 'edinet' and version < 12;
