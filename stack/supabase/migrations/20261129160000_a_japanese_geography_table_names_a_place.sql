-- A Japanese geography table names a place, and a share column is no member (EDINET parser
-- version 4, Phase 6c step 5).
--
-- THE SIGNATURE QUERIES AFTER THE VERSION-3 READ (2026-11-29, 21,267 reports) found three served
-- splits putting business lines on the geography axis: Nissan's 自動車事業 and 販売金融事業,
-- Dainichiseika's product groups, and Nagase's segments. A table under no heading of its own takes
-- the kind of the table before it, so a business table after a region table was read as geography.
-- Europe's reader already refuses a geography table with not one place in any reading
-- (2026-11-28); Japan had no place vocabulary to apply it with. These rows are that vocabulary:
-- broad, not complete, since one known place is enough. They refuse; they never move a table, so
-- a company whose reportable segments are regions keeps them on 報告セグメント (muffin-ingest).
--
-- Nagase also heads a column 「構成比率(%)」, which was read as a member.
--
-- The parser version goes to 4, so every EDINET report is read again (no provider request).

insert into market.segment_note_rule (regulator, rule, pattern, role, priority, note) values
  ('edinet', 'member', '^(日本|国内|海外|本邦|外国)$|^その他(の)?(地域|海外|国)', 'geography', 20,
   'Japan''s places: one is enough for a geography table to be one (2026-11-29)'),
  ('edinet', 'member',
   '米国|アメリカ|北米|南米|中南米|北中米|中米|米州|米大陸|欧州|ヨーロッパ|欧米|アジア|中国|'
   'オセアニア|豪州|オーストラリア|中東|中近東|アフリカ|ロシア|インド|韓国|台湾|香港|タイ|'
   'ベトナム|インドネシア|シンガポール|マレーシア|フィリピン|ブラジル|メキシコ|カナダ|ドイツ|'
   '英国|イギリス|フランス|イタリア|スペイン|オランダ|スイス|北欧|西欧|東欧',
   'geography', 10, 'Japan''s regions and countries (2026-11-29)'),
  ('edinet', 'label', '構成比', 'skip', 119, 'A share of the total is no member: Nagase''s 構成比率(%) (2026-11-29)')
on conflict (regulator, rule, pattern) do nothing;

update market.segment_parser set version = 4 where regulator = 'edinet' and version < 4;
