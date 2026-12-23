-- A US GAAP FILER'S SEGMENT NOTE IS READ OUT OF ITS NOTES BLOCK, AND JAPAN'S REPORTS ARE READ AGAIN,
-- by muffin-ingest#282 (Phase 6c's reader gaps; the user's rule of 2026-12-20: fix a
-- measured gap now).
--
-- WHY. On 2026-12-20, 35 large Japanese equities (over $2 bn) were read into no rows. Most of the
-- largest file under US GAAP (オムロン, キヤノン, 富士フイルム, コマツ, 日本電産, IIJ) or print a shape the
-- rules did not know (国際電気's 「海外計」).
--
-- THE READER (code, no row here): a US GAAP filer (Omron, Canon, Fujifilm, Nidec, IIJ, Kokusai)
-- tags no segment block of its own; its segment note is a numbered or lettered section of
-- `NotesToConsolidatedFinancialStatementsUSGAAPTextBlock`. A line labelled as revenue may add up
-- to the filing's revenue less the table's adjustment column (Omron, Canon), and only such a line.
--
-- THE ROWS. Each is one a held report reads differently without (ablated in the gate):
-- - headings: 「(1) 事業セグメント」 as a whole heading (Fujifilm; inside Nissan's 「自動車事業
--   セグメントと販売金融事業セグメントを区分した…」 it names no segment table), 「【オペレーティ
--   ング・セグメント情報】」 (Omron),
--   「…におけるセグメント情報は以下のとおりであります。」 (Canon; its regions'
--   「地域別セグメント情報は以下の…」 stay geography), and 製品別 / サービスごと / サービス別 as
--   product (Nidec's 「・製品別売上高情報」, a bank's 「1.サービスごとの情報」);
-- - labels: 「海外計」 is a subtotal (Kokusai Electric; 「海外合計」 alone is the whole of overseas,
--   E02322), 「連結売上高」 and 「連結損益計算書」 are the
--   consolidated total (Nidec, IIJ), 「外部顧客向け」 is external revenue (Canon);
-- - 「北米のうち、米国」 is part of 北米, never a region beside it (E01739's FY2025 regions counted
--   both and reconciled within the 0.5% tolerance with アジア left out). A label naming a metric
--   (「売上高のうち外部顧客への売上高」) stays a line.
--
-- MEASURED in the gate over every held report (30,670), against the running reader: 117 reports gain
-- a revenue split and none loses one; ESEF's 3,697 reports do not change. What leaves is production
-- misreading: the consolidated column stored as a segment (E04015, E31954, E34053, E34720, E38728),
-- product tables filed on the business axis (Ricoh and four more), 京セラ's regions filed as its
-- business. `OrdinaryIncomeBNK` as a revenue concept was tried and withdrawn: six banks' segment lines
-- came within their slack of another year's consolidated 経常収益.
--
-- APPLIED AFTER THE ROLL, never before it: a bump the running reader saw would re-read every report
-- with the old rules and stamp it at the new version.

insert into market.segment_note_rule (regulator, rule, pattern, role, priority, note) values
  ('edinet', 'heading', '(?<![ぁ-んァ-ヶー一-龥])事業セグメント(情報)?$|オペレーティング・セグメント',
   'business', 30, 'A US GAAP filer names its segments so: Fujifilm, Omron. A whole heading only'),
  ('edinet', 'heading', '(?<!地域別)(?<!地域)セグメント情報は以下', 'business', 30,
   'Canon introduces its segment table in prose; its regions'' sentence stays geography'),
  ('edinet', 'heading', '製品別|サービスごと|サービス別', 'product', 20,
   'Nidec''s products, a bank''s services'),
  ('edinet', 'label', '^海外(計|小計)$', 'subtotal', 115,
   'Kokusai Electric sets 海外計 between its overseas regions and 合計; 海外合計 alone is overseas'),
  ('edinet', 'label', '^連結(売上高|売上収益|営業収益|経常収益)(合計)?$|^連結(損益計算書|財務諸表)$',
   'total', 110, 'Nidec closes its tables with 連結売上高; IIJ heads its total column 連結損益計算書'),
  ('edinet', 'label', '^外部顧客向け(売上高|売上収益|営業収益)?$', 'revenue', 100,
   'Canon labels its external sales 外部顧客向け'),
  ('edinet', 'label', '^(?!.*(売上|収益|利益|損益|資産|負債|費)).+のうち', 'subset', 130,
   'A country within a region (北米のうち、米国) is part of it, never a member beside it')
on conflict (regulator, rule, pattern) do nothing;

update market.segment_parser set version = 14 where regulator = 'edinet' and version < 14;
