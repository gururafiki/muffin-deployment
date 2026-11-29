-- Japan's IFRS filers name their segment tables their own way, and two total spellings were read
-- as members (Phase 6c step 5, parity and the first production read, 2026-11-29).
--
-- PARITY AGAINST SEC'S 20-F SPLITS (Honda, Sony, MUFG, read in a gate; decision 2 keeps them out of
-- production) found the reader storing only Honda's and Sony's regions. Their business segments and
-- products were skipped as "no kind", because the heading rules knew only the JGAAP wording. Honda
-- heads 「(1) 事業の種類別セグメント情報」 and 「(2) 製品およびサービスに関する情報」 (hiragana). With
-- these headings Honda's FY2025 products match its 20-F to the billion (四輪車 ¥15,819 bn, 二輪
-- ¥3,627 bn, 金融 ¥1,858 bn, パワープロダクツ ¥285 bn, その他 ¥100 bn).
--
-- EACH ALTERNATIVE IS ONE A HELD REPORT READS DIFFERENTLY WITHOUT, measured over every report the
-- changed rules touch (1,134 of 21,286): 事業別 7 (Kubota), 事業の種類別 2 (SUBARU, Ricoh), および
-- 60 (Daicel, Nichiban among them). Sony's 「ビジネスセグメント」 and 「セグメント別」 and a 製品・サービス
-- form changed no report and are left out; Sony's tables place nothing either way.
--
-- THE FIRST PRODUCTION READ (2,687 reports) stored two total columns as members, each a split of
-- its own at partition 2: Nippon Beet's 「合計額」 and Coca-Cola Bottlers Japan's 「報告セグメント
-- 合計」. muffin-ingest strips a footnote marker naming several notes (「計上額 (注)3,4」), the third
-- case of this shape.
--
-- The parser version goes to 3, so every EDINET report is read again (from the archives raw holds;
-- no provider request).

delete from market.segment_note_rule
 where regulator = 'edinet'
   and ((rule = 'heading' and role = 'business' and pattern = '報告セグメント')
     or (rule = 'heading' and role = 'product' and pattern = '製品及びサービス')
     or (rule = 'label' and role = 'total'
         and pattern = '^\(?(連結|連結合計|連結計|合計|総計|計)\)?$|計上額$|^報告セグメント計$'));

insert into market.segment_note_rule (regulator, rule, pattern, role, priority, note) values
  ('edinet', 'heading', '報告セグメント|事業の種類別|事業別', 'business', 30,
   'IFRS filers'' wording: Honda, SUBARU and Ricoh 事業の種類別, Kubota 事業別 (2026-11-29)'),
  ('edinet', 'heading', '製品(及び|および)サービス', 'product', 20,
   'Honda, Daicel and Nichiban write 製品およびサービス in hiragana (2026-11-29)'),
  ('edinet', 'label', '^\(?(連結|連結合計|連結計|合計|合計額|総計|計)\)?$|計上額$|^報告セグメント(合)?計$', 'total', 110,
   '合計額 (Nippon Beet) and 報告セグメント合計 (Coca-Cola Bottlers Japan) are totals (2026-11-29)')
on conflict (regulator, rule, pattern) do nothing;

update market.segment_parser set version = 3 where regulator = 'edinet' and version < 3;
